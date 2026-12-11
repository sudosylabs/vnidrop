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
    widgets::{Idle, ProgressView},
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
            let toast =
                adw::Toast::new(&format("linux_received_toast", &[("transferName", &name)]));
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
        let ticket = transfer.ticket.clone().or_else(|| {
            self.receive_drafts
                .borrow()
                .get(&transfer.transfer_id)
                .map(|d| d.ticket.clone())
        });
        // The heading already says it failed; the banner says why and offers a retry.
        let failure = match transfer.lifecycle {
            InvitationStatus::Failed => {
                Some(progress::failure_key(&snapshot.events, transfer).unwrap_or("error_generic"))
            }
            InvitationStatus::Cancelled => Some("status_cancelled"),
            _ => None,
        };
        if let (Some(title), Some(ticket)) = (failure, ticket) {
            let banner = self.object::<adw::Banner>("failure_banner");
            banner.set_title(&text(title));
            banner.set_revealed(true);
            self.banner_ticket.replace(Some(ticket));
        }
        let summary =
            receiving::contents(transfer.file_count, &glib::format_size(transfer.total_size));
        let artifacts = snapshot
            .artifacts
            .iter()
            .filter(|artifact| artifact.transfer_local_id == transfer.local_id)
            .collect::<Vec<_>>();
        let live = progress::for_transfer(&snapshot.events, transfer);
        let fraction = live.as_ref().and_then(progress::Progress::fraction);
        let hint = match transfer.lifecycle {
            InvitationStatus::Done => format(
                "transfer_finished_in",
                &[(
                    "duration",
                    &receiving::duration(
                        transfer.updated_at - progress::attempt_started(&snapshot.events, transfer),
                    ),
                )],
            ),
            InvitationStatus::Failed | InvitationStatus::Cancelled => {
                let stopped = fraction.filter(|f| *f > 0.0).map(|f| {
                    format(
                        "transfer_stopped_at",
                        &[("percent", &((f * 100.0).floor() as u32).to_string())],
                    )
                });
                // Only claim files are kept when some actually arrived.
                let kept = (!artifacts.is_empty()).then(|| text("linux_files_kept"));
                match (stopped, kept) {
                    (Some(first), Some(second)) => format(
                        "format_separated_pair",
                        &[("first", &first), ("second", &second)],
                    ),
                    (Some(only), None) | (None, Some(only)) => only,
                    (None, None) => String::new(),
                }
            }
            _ => String::new(),
        };
        let view = ProgressView::headline(Idle {
            heading: text(receive_status(transfer.lifecycle)),
            detail: summary,
            hint,
        });
        view.update(live.as_ref());
        let folder = self.receive_folder(transfer, snapshot);
        if let (Some(line), Some(folder), InvitationStatus::Done) =
            (view.line(), folder.clone(), transfer.lifecycle)
        {
            let open = gtk::Button::builder()
                .label(text("linux_open_folder"))
                .valign(gtk::Align::Center)
                .build();
            open.add_css_class("suggested-action");
            let weak = Rc::downgrade(self);
            open.connect_clicked(move |_| {
                if let Some(app) = weak.upgrade() {
                    app.open_folder(folder.clone());
                }
            });
            line.append(&open);
        }
        self.details.append(&view.root);
        self.detail_progress.replace(Some(view));
        if !artifacts.is_empty() {
            let files = super::send_details::boxed_list();
            for artifact in artifacts {
                let row = adw::ActionRow::builder()
                    .title(glib::markup_escape_text(&artifact.relative_path))
                    .activatable(true)
                    .build();
                let (content_type, _) =
                    gio::content_type_guess(Some(&artifact.relative_path), None);
                row.add_prefix(&gtk::Image::from_gicon(
                    &gio::content_type_get_symbolic_icon(&content_type),
                ));
                let file = gio::File::for_path(&artifact.locator);
                let reveal = gtk::Button::from_icon_name("folder-open-symbolic");
                reveal.set_tooltip_text(Some(&text("button_show_in_files")));
                reveal.set_valign(gtk::Align::Center);
                let reveal_file = file.clone();
                let weak = Rc::downgrade(self);
                reveal.connect_clicked(move |_| {
                    let Some(app) = weak.upgrade() else {
                        return;
                    };
                    let file = reveal_file.clone();
                    glib::spawn_future_local(async move {
                        if gtk::FileLauncher::new(Some(&file))
                            .open_containing_folder_future(Some(&app.window))
                            .await
                            .is_err()
                        {
                            app.error("linux_open_failed");
                        }
                    });
                });
                row.add_suffix(&reveal);

                let weak = Rc::downgrade(self);
                row.connect_activated(move |_| {
                    let Some(app) = weak.upgrade() else {
                        return;
                    };
                    let file = file.clone();
                    glib::spawn_future_local(async move {
                        if gtk::FileLauncher::new(Some(&file))
                            .launch_future(Some(&app.window))
                            .await
                            .is_err()
                        {
                            app.error("linux_open_failed");
                        }
                    });
                });
                files.append(&row);
            }
            self.details
                .append(&super::send_details::group(Some("metadata_files"), &files));
        }
        if let Some(folder) = folder {
            let row = adw::ActionRow::builder()
                .title(text("linux_save_to"))
                .subtitle(glib::markup_escape_text(&receiving::display_folder(
                    &folder,
                    &glib::home_dir(),
                )))
                .build();
            let list = super::send_details::boxed_list();
            list.append(&row);
            self.details.append(&list);
            // A finished receive already offers Open Folder beside its heading.
            if transfer.lifecycle == InvitationStatus::Done {
                self.append_transfer_action(transfer);
                return;
            }
            let open = gtk::Button::builder()
                .icon_name("folder-open-symbolic")
                .tooltip_text(text("linux_open_folder"))
                .valign(gtk::Align::Center)
                .build();
            open.add_css_class("flat");
            let weak = Rc::downgrade(self);
            open.connect_clicked(move |_| {
                if let Some(app) = weak.upgrade() {
                    app.open_folder(folder.clone());
                }
            });
            row.add_suffix(&open);
        }
        self.append_transfer_action(transfer);
    }
}
