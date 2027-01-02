use std::{path::PathBuf, rc::Rc};

use adw::prelude::*;
use gtk::{gio, glib};
use vnidrop_gnome::{
    presentation::{InvitationStatus, InvitationTransfer},
    progress, receiving,
    session::Snapshot,
};

use super::{
    i18n::{format, text},
    widgets::{pill, pills, status, status_icon, StatusProgress},
    App,
};

fn receive_status(status: InvitationStatus) -> &'static str {
    match status {
        InvitationStatus::Done => "status_received",
        InvitationStatus::Failed => "notifications_receive_failed_title",
        InvitationStatus::Cancelled => "status_cancelled",
        InvitationStatus::Stopped => "status_stopped",
        InvitationStatus::Importing
        | InvitationStatus::Sharing
        | InvitationStatus::Receiving
        | InvitationStatus::Unknown => "status_receiving",
    }
}

impl App {
    /// The folder a receive saves into: the draft chosen in this session, else where files landed.
    pub(super) fn receive_folder(
        &self,
        transfer: &InvitationTransfer,
        snapshot: &Snapshot,
    ) -> Option<PathBuf> {
        self.receive_drafts
            .borrow()
            .get(&transfer.transfer_id)
            .map(|draft| draft.folder.clone())
            .or_else(|| {
                snapshot
                    .artifacts
                    .iter()
                    .find(|a| a.transfer_local_id == transfer.local_id)
                    .and_then(|a| receiving::destination(&a.locator, &a.relative_path))
            })
    }

    pub(super) fn open_folder(self: &Rc<Self>, folder: PathBuf) {
        let app = self.clone();
        glib::spawn_future_local(async move {
            if gtk::FileLauncher::new(Some(&gio::File::for_path(folder)))
                .launch_future(Some(&app.window))
                .await
                .is_err()
            {
                app.error("linux_open_failed");
            }
        });
    }

    pub(super) fn announce_received(self: &Rc<Self>, finished: &[u64]) {
        let snapshot = self.snapshot.borrow();
        let Some(snapshot) = snapshot.as_ref() else {
            return;
        };
        for transfer in snapshot.transfers.iter().filter(|t| {
            t.role == vnidrop_gnome::presentation::InvitationDirection::Receive
                && finished.contains(&t.transfer_id)
        }) {
            let name = transfer
                .transfer_name
                .clone()
                .unwrap_or_else(|| text("receive_unknown_transfer"));
            let toast = super::widgets::plain_toast(&format(
                "linux_received_toast",
                &[("transferName", &name)],
            ));
            if let Some(folder) = self.receive_folder(transfer, snapshot) {
                toast.set_button_label(Some(&text("linux_open_folder")));
                let weak = Rc::downgrade(self);
                toast.connect_button_clicked(move |_| {
                    if let Some(app) = weak.upgrade() {
                        app.open_folder(folder.clone());
                    }
                });
            }
            self.toasts.add_toast(toast);
        }
    }

    pub(super) fn render_receive_details(
        self: &Rc<Self>,
        transfer: &InvitationTransfer,
        snapshot: &Snapshot,
    ) {
        let sender = self
            .receive_drafts
            .borrow()
            .get(&transfer.transfer_id)
            .map(|draft| draft.sender.clone())
            .unwrap_or_else(|| text("linux_the_sender"));
        let live = progress::for_transfer(&snapshot.events, transfer);
        let id = transfer.transfer_id;
        let page = match transfer.lifecycle {
            InvitationStatus::Done => {
                let folder = self.receive_folder(transfer, snapshot);
                let icon = status_icon("emblem-ok-symbolic");
                icon.add_css_class("success");
                icon.add_css_class("finish-pop");
                let show = pill("button_show_in_files", true);
                let weak = Rc::downgrade(self);
                let target = folder.clone();
                show.connect_clicked(move |_| {
                    if let (Some(app), Some(folder)) = (weak.upgrade(), target.clone()) {
                        app.open_folder(folder);
                    }
                });
                show.set_visible(folder.is_some());
                status(
                    &icon,
                    &text("linux_files_received"),
                    &folder
                        .map(|folder| {
                            format(
                                "receive_saved_to",
                                &[(
                                    "location",
                                    &receiving::display_folder(&folder, &glib::home_dir()),
                                )],
                            )
                        })
                        .unwrap_or_default(),
                    Some(&pills(&[&show])),
                )
            }
            InvitationStatus::Failed | InvitationStatus::Cancelled | InvitationStatus::Stopped => {
                let failure = match transfer.lifecycle {
                    InvitationStatus::Failed => {
                        progress::failure_key(&snapshot.events, transfer).unwrap_or("error_generic")
                    }
                    _ => "status_cancelled",
                };
                let (title, body) = if failure == "error_network" {
                    (
                        text("linux_not_reachable"),
                        format("linux_not_reachable_body", &[("device", &sender)]),
                    )
                } else if transfer.lifecycle == InvitationStatus::Failed {
                    (text(receive_status(transfer.lifecycle)), text(failure))
                } else {
                    (text(receive_status(transfer.lifecycle)), String::new())
                };
                let retry = pill("linux_try_again", true);
                let weak = Rc::downgrade(self);
                retry.connect_clicked(move |_| {
                    if let Some(app) = weak.upgrade() {
                        app.retry_receive(id);
                    }
                });
                if let Some(ticket) = transfer.ticket.clone() {
                    self.banner_ticket.replace(Some(ticket));
                }
                status(
                    &status_icon("dialog-warning-symbolic"),
                    &title,
                    &body,
                    Some(&pills(&[&retry])),
                )
            }
            _ if live
                .as_ref()
                .is_none_or(|p| p.label == "progress_requesting_access") =>
            {
                let spinner = adw::Spinner::builder()
                    .width_request(48)
                    .height_request(48)
                    .build();
                self.show_detail_cancel(id, transfer.role);
                status(
                    &spinner,
                    &text("linux_waiting_approval"),
                    &format("linux_waiting_approval_body", &[("device", &sender)]),
                    None,
                )
            }
            _ => {
                let bar = StatusProgress::new();
                bar.update(live.as_ref());
                let page = status(
                    &status_icon("folder-download-symbolic"),
                    &text("linux_receiving_files"),
                    &format(
                        "linux_contents_from",
                        &[
                            (
                                "contents",
                                &super::receive_page::offered(
                                    transfer.file_count,
                                    transfer.total_size,
                                ),
                            ),
                            ("device", &sender),
                        ],
                    ),
                    Some(bar.root.upcast_ref()),
                );
                self.status_progress.replace(Some(bar));
                self.show_detail_cancel(id, transfer.role);
                self.object::<adw::NavigationPage>("detail_page")
                    .set_can_pop(false);
                page
            }
        };
        self.details.set_valign(gtk::Align::Center);
        self.details.append(&page);
    }
}
