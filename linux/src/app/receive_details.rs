use std::{path::PathBuf, rc::Rc};

use adw::prelude::*;
use gtk::{gio, glib};
use vnidrop_gnome::{
    presentation::{InvitationStatus, InvitationTransfer},
    progress,
    receiving::{self, Step},
    session::Snapshot,
};

use super::{
    i18n::{format, text},
    widgets::ProgressView,
    App,
};

fn receive_status(status: InvitationStatus) -> (&'static str, &'static str, &'static str) {
    match status {
        InvitationStatus::Done => ("✓", "status_received", "success"),
        InvitationStatus::Failed => ("✕", "status_failed", "error"),
        InvitationStatus::Cancelled => ("■", "status_cancelled", "dim-label"),
        InvitationStatus::Stopped => ("■", "status_stopped", "dim-label"),
        InvitationStatus::Importing
        | InvitationStatus::Sharing
        | InvitationStatus::Receiving
        | InvitationStatus::Unknown => ("↓", "status_receiving", "accent"),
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
        let failure = match transfer.lifecycle {
            InvitationStatus::Failed => Some("notifications_receive_failed_title"),
            InvitationStatus::Cancelled => Some("status_cancelled"),
            _ => None,
        };
        if let (Some(title), Some(ticket)) = (failure, ticket) {
            let banner = self.object::<adw::Banner>("failure_banner");
            banner.set_title(&text(title));
            banner.set_revealed(true);
            self.banner_ticket.replace(Some(ticket));
        }
        let summary = format(
            "format_separated_pair",
            &[
                (
                    "first",
                    &format(
                        "transfer_file_count",
                        &[("count", &transfer.file_count.to_string())],
                    ),
                ),
                ("second", &glib::format_size(transfer.total_size)),
            ],
        );
        let status = receive_status(transfer.lifecycle);
        let icon = match transfer.lifecycle {
            InvitationStatus::Done => "emblem-ok-symbolic",
            InvitationStatus::Failed => "dialog-error-symbolic",
            InvitationStatus::Cancelled | InvitationStatus::Stopped => {
                "media-playback-stop-symbolic"
            }
            _ => "go-down-symbolic",
        };
        self.append_header(transfer, icon, &summary, status);

        let live = progress::for_transfer(&snapshot.events, transfer);
        let card = gtk::Box::new(gtk::Orientation::Vertical, 0);
        card.add_css_class("card");
        card.add_css_class("progress-card");
        let view = ProgressView::new();
        view.update(live.as_ref());
        card.append(&view.root);
        if transfer.lifecycle == InvitationStatus::Done {
            let finished = gtk::Label::builder()
                .label(format(
                    "transfer_finished_in",
                    &[(
                        "duration",
                        &receiving::duration(transfer.updated_at - transfer.created_at),
                    )],
                ))
                .xalign(0.0)
                .build();
            finished.add_css_class("dim-label");
            card.append(&finished);
        }
        if transfer.lifecycle != InvitationStatus::Done {
            view.root
                .bind_property("visible", &card, "visible")
                .sync_create()
                .build();
        }
        self.details.append(&card);
        self.detail_progress.replace(Some(view));

        let steps = adw::PreferencesGroup::builder()
            .title(text("linux_progress"))
            .build();
        let fraction = live.as_ref().and_then(progress::Progress::fraction);
        let label = live.as_ref().map(|p| p.label);
        for (key, step) in receiving::STEPS
            .iter()
            .zip(receiving::steps(transfer.lifecycle, label))
        {
            let percent = fraction.map(|f| ((f * 100.0).floor() as u32).to_string());
            let (icon, style, value) = match step {
                Step::Done => ("emblem-ok-symbolic", "success", text("common_done")),
                Step::Current => (
                    "media-record-symbolic",
                    "accent",
                    percent
                        .filter(|_| *key == "progress_downloading")
                        .map(|percent| format("format_percent", &[("percent", &percent)]))
                        .unwrap_or_default(),
                ),
                Step::Failed => (
                    "dialog-error-symbolic",
                    "error",
                    percent
                        .map(|percent| format("transfer_stopped_at", &[("percent", &percent)]))
                        .unwrap_or_else(|| text(receive_status(transfer.lifecycle).1)),
                ),
                Step::Pending => ("radio-symbolic", "dim-label", String::new()),
            };
            let row = adw::ActionRow::builder().title(text(key)).build();
            let image = gtk::Image::from_icon_name(icon);
            image.add_css_class(style);
            row.add_prefix(&image);
            if !value.is_empty() {
                let value = gtk::Label::new(Some(&value));
                value.add_css_class("dim-label");
                if step == Step::Failed {
                    value.add_css_class("error");
                }
                row.add_suffix(&value);
            }
            steps.add(&row);
        }
        self.details.append(&steps);

        if let Some(folder) = self.receive_folder(transfer, snapshot) {
            let destination = adw::PreferencesGroup::builder()
                .title(text("linux_destination"))
                .build();
            let open = gtk::Button::builder()
                .label(text("linux_open_folder"))
                .valign(gtk::Align::Center)
                .sensitive(transfer.lifecycle == InvitationStatus::Done)
                .build();
            let row = adw::ActionRow::builder()
                .title(glib::markup_escape_text(&folder.display().to_string()))
                .subtitle(text("linux_destination_hint"))
                .build();
            row.add_prefix(&gtk::Image::from_icon_name("folder-symbolic"));
            row.add_suffix(&open);
            let weak = Rc::downgrade(self);
            open.connect_clicked(move |_| {
                if let Some(app) = weak.upgrade() {
                    app.open_folder(folder.clone());
                }
            });
            destination.add(&row);
            self.details.append(&destination);
        }
        let artifacts = snapshot
            .artifacts
            .iter()
            .filter(|artifact| artifact.transfer_local_id == transfer.local_id)
            .collect::<Vec<_>>();
        if !artifacts.is_empty() {
            let files = adw::PreferencesGroup::builder()
                .title(text("storage_received_files"))
                .build();
            for artifact in artifacts {
                let row = adw::ActionRow::builder()
                    .title(glib::markup_escape_text(&artifact.relative_path))
                    .activatable(true)
                    .build();
                row.add_suffix(&gtk::Image::from_icon_name("document-open-symbolic"));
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
                files.add(&row);
            }
            self.details.append(&files);
        }
        self.append_activity(transfer);
        self.append_transfer_action(transfer);
    }
}
