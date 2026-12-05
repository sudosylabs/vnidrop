use std::rc::Rc;

use adw::prelude::*;
use gtk::{gio, glib};
use vnidrop::TransferAccessMode;
use vnidrop_gnome::{
    invitation,
    presentation::{
        self, InvitationDirection, InvitationStatus, InvitationTransfer, ReceiverStatus,
    },
    progress,
    session::Snapshot,
};

use super::{
    i18n::{format, text},
    widgets::ProgressView,
    App,
};

/// Glyph, word and style for a send lifecycle, so status never relies on colour alone.
pub(super) fn send_status(status: InvitationStatus) -> (&'static str, &'static str, &'static str) {
    match status {
        InvitationStatus::Importing => ("…", "status_preparing", "accent"),
        InvitationStatus::Sharing => ("●", "status_sharing", "success"),
        InvitationStatus::Done => ("✓", "status_shared", "dim-label"),
        InvitationStatus::Cancelled => ("■", "status_cancelled", "dim-label"),
        InvitationStatus::Stopped => ("■", "status_stopped", "dim-label"),
        InvitationStatus::Failed => ("✕", "status_failed", "error"),
        InvitationStatus::Receiving => ("↓", "status_receiving", "accent"),
        InvitationStatus::Unknown => ("…", "progress_working", "dim-label"),
    }
}

pub(super) fn status_tag(glyph: &str, key: &str, style: &str) -> gtk::Label {
    let tag = gtk::Label::builder()
        .label(std::format!("{glyph} {}", text(key)))
        .valign(gtk::Align::Center)
        .build();
    tag.add_css_class("status-tag");
    tag.add_css_class(style);
    tag
}

impl App {
    /// Icon tile (or send preview), name, summary and glyph status tag shared by both directions.
    pub(super) fn append_header(
        &self,
        transfer: &InvitationTransfer,
        icon: &str,
        summary: &str,
        (glyph, key, style): (&str, &str, &str),
    ) {
        let header = gtk::Box::new(gtk::Orientation::Horizontal, 16);
        let tile = gtk::Box::builder()
            .width_request(56)
            .height_request(56)
            .valign(gtk::Align::Center)
            .build();
        tile.add_css_class("transfer-tile");
        tile.add_css_class(style);
        let preview = (transfer.role == InvitationDirection::Send)
            .then(|| self.previews.borrow().get(&transfer.transfer_id).cloned())
            .flatten();
        if let Some(texture) = preview {
            let picture = gtk::Picture::for_paintable(&texture);
            picture.set_content_fit(gtk::ContentFit::Cover);
            picture.set_hexpand(true);
            tile.add_css_class("preview");
            tile.set_overflow(gtk::Overflow::Hidden);
            tile.append(&picture);
        } else {
            let image = gtk::Image::from_icon_name(icon);
            image.set_pixel_size(26);
            image.set_hexpand(true);
            tile.append(&image);
        }
        header.append(&tile);
        let heading = gtk::Box::builder()
            .orientation(gtk::Orientation::Vertical)
            .valign(gtk::Align::Center)
            .hexpand(true)
            .build();
        let title = gtk::Label::builder()
            .label(
                transfer
                    .transfer_name
                    .as_deref()
                    .unwrap_or(&text("receive_unknown_transfer")),
            )
            .wrap(true)
            .xalign(0.0)
            .selectable(true)
            .build();
        super::widgets::protect_selection(&title);
        title.add_css_class("title-2");
        heading.append(&title);
        let summary = gtk::Label::builder()
            .label(summary)
            .wrap(true)
            .xalign(0.0)
            .build();
        summary.add_css_class("dim-label");
        heading.append(&summary);
        header.append(&heading);
        header.append(&status_tag(glyph, key, style));
        self.details.append(&header);
    }

    pub(super) fn render_send_details(
        self: &Rc<Self>,
        transfer: &InvitationTransfer,
        snapshot: &Snapshot,
    ) {
        let summary = std::format!(
            "{} · {} · {}",
            format(
                "transfer_file_count",
                &[("count", &transfer.file_count.to_string())]
            ),
            glib::format_size(transfer.total_size),
            text(if transfer.access_mode == TransferAccessMode::Public {
                "linux_access_anyone_short"
            } else {
                "linux_access_approval_short"
            })
        );
        self.append_header(
            transfer,
            "go-up-symbolic",
            &summary,
            send_status(transfer.lifecycle),
        );

        let live = ProgressView::new();
        live.update(progress::for_transfer(&snapshot.events, transfer).as_ref());
        self.details.append(&live.root);
        self.detail_progress.replace(Some(live));

        if let Some(ticket) = presentation::invitation(transfer) {
            self.append_invitation(transfer, ticket);
        }
        self.append_receivers(transfer, snapshot);
        self.append_activity(transfer);
        self.append_transfer_action(transfer);
    }

    fn append_invitation(self: &Rc<Self>, transfer: &InvitationTransfer, ticket: &str) {
        let group = adw::PreferencesGroup::builder()
            .title(text("linux_invitation"))
            .build();
        let show = gtk::Button::builder()
            .label(text("linux_show"))
            .valign(gtk::Align::Center)
            .build();
        let qr = adw::ActionRow::builder()
            .title(text("linux_show_qr"))
            .subtitle(text("linux_qr_description"))
            .activatable_widget(&show)
            .build();
        qr.add_suffix(&show);
        let transfer_id = transfer.transfer_id;
        let weak = Rc::downgrade(self);
        show.connect_clicked(move |_| {
            if let Some(app) = weak.upgrade() {
                app.show_qr(transfer_id);
            }
        });
        group.add(&qr);
        let save_button = gtk::Button::builder()
            .label(text("linux_save_ellipsis"))
            .valign(gtk::Align::Center)
            .build();
        let save = adw::ActionRow::builder()
            .title(text("linux_save_invitation"))
            .subtitle(text("linux_save_invitation_description"))
            .activatable_widget(&save_button)
            .build();
        save.add_suffix(&save_button);
        let (ticket, name) = (
            ticket.to_owned(),
            invitation::file_name(transfer.transfer_name.as_deref().unwrap_or("VniDrop")),
        );
        let weak = Rc::downgrade(self);
        save_button.connect_clicked(move |_| {
            if let Some(app) = weak.upgrade() {
                app.save_invitation(ticket.clone(), name.clone());
            }
        });
        group.add(&save);
        self.details.append(&group);
    }

    pub(super) fn save_invitation(self: &Rc<Self>, ticket: String, name: String) {
        let app = self.clone();
        glib::spawn_future_local(async move {
            let picker = gtk::FileDialog::builder()
                .title(text("linux_save_invitation"))
                .initial_name(name)
                .build();
            match picker.save_future(Some(&app.window)).await {
                Ok(file) => {
                    let result = file
                        .replace_contents_future(
                            ticket.into_bytes(),
                            None,
                            false,
                            gio::FileCreateFlags::PRIVATE,
                        )
                        .await;
                    match result {
                        Ok(_) => app.error("transfer_invitation_saved"),
                        Err(_) => app.error("error_filesystem"),
                    }
                }
                Err(error) if error.matches(gtk::DialogError::Dismissed) => (),
                Err(_) => app.error("error_selection_failed"),
            }
        });
    }

    fn append_receivers(self: &Rc<Self>, transfer: &InvitationTransfer, snapshot: &Snapshot) {
        let id = transfer.transfer_id;
        let receivers = adw::PreferencesGroup::builder()
            .title(text("transfer_receivers_title"))
            .build();
        let requests: Vec<_> = snapshot
            .requests
            .iter()
            .filter(|request| request.transfer_id == id)
            .collect();
        if requests.is_empty() {
            receivers.add(
                &adw::ActionRow::builder()
                    .title(text("linux_no_receivers"))
                    .build(),
            );
        }
        let finished = requests
            .iter()
            .filter(|request| super::receivers::is_finished(request.delivery))
            .count();
        if finished > 0 {
            let history = adw::ActionRow::builder()
                .title(text("linux_receiver_history"))
                .subtitle(format(
                    "linux_receiver_history_count",
                    &[("count", &finished.to_string())],
                ))
                .activatable(true)
                .build();
            history.add_prefix(&gtk::Image::from_icon_name("document-open-recent-symbolic"));
            history.add_suffix(&gtk::Image::from_icon_name("go-next-symbolic"));
            let weak = Rc::downgrade(self);
            history.connect_activated(move |_| {
                if let Some(app) = weak.upgrade() {
                    app.show_receiver_history(id);
                }
            });
            receivers.add(&history);
        }
        let receiver_list = gtk::Box::new(gtk::Orientation::Vertical, 12);
        if finished > 0 && finished < requests.len() {
            receiver_list.set_margin_top(12);
        }
        receivers.add(&receiver_list);
        for request in requests
            .into_iter()
            .filter(|request| !super::receivers::is_finished(request.delivery))
        {
            let receiver = request
                .receiver_name
                .as_deref()
                .or(request.receiver_device_name.as_deref())
                .unwrap_or(&text("approval_nearby_device"))
                .to_owned();
            let status = super::receivers::status_key(request.delivery);
            let row = adw::ActionRow::builder()
                .title(glib::markup_escape_text(&receiver))
                .subtitle(text(status))
                .title_lines(2)
                .subtitle_lines(2)
                .build();
            let requested = request.delivery == ReceiverStatus::Requested;
            if requested {
                row.set_tooltip_text(Some(&format(
                    "approval_request_body",
                    &[
                        ("receiver", &receiver),
                        ("transferName", &request.transfer_name),
                    ],
                )));
                let actions = gtk::Box::builder()
                    .spacing(6)
                    .valign(gtk::Align::Center)
                    .build();
                let refuse = gtk::Button::with_label(&text("button_refuse"));
                refuse.set_tooltip_text(Some(&text("button_refuse")));
                let approve = gtk::Button::with_label(&text("button_approve"));
                approve.set_tooltip_text(Some(&text("button_approve")));
                approve.add_css_class("suggested-action");
                for (button, accepted) in [(&approve, true), (&refuse, false)] {
                    let weak = Rc::downgrade(self);
                    let request_id = request.id.clone();
                    let row = row.downgrade();
                    button.connect_clicked(move |_| {
                        let Some(app) = weak.upgrade() else {
                            return;
                        };
                        let Some(row) = row.upgrade() else {
                            return;
                        };
                        row.set_sensitive(false);
                        app.clear_review_highlight();
                        let request = request_id.clone();
                        let row = row.clone();
                        app.dispatch(
                            move |session| {
                                session.call(|core| {
                                    core.respond_receiver_request(request, accepted, None)
                                })
                            },
                            move |app, result| {
                                if let Err(key) = result {
                                    row.set_sensitive(true);
                                    app.error(key);
                                }
                                app.refresh();
                            },
                        );
                    });
                }
                actions.append(&refuse);
                actions.append(&approve);
                row.add_suffix(&actions);
                self.review_actions
                    .borrow_mut()
                    .insert(request.id.clone(), approve);
            }
            let live = ProgressView::new();
            live.root.set_margin_start(12);
            live.root.set_margin_end(12);
            live.root.set_margin_bottom(12);
            live.update(
                progress::for_receiver(&snapshot.events, request, transfer.total_size).as_ref(),
            );
            let card = gtk::Box::new(gtk::Orientation::Vertical, 0);
            card.add_css_class("card");
            card.add_css_class("review-target");
            if requested {
                card.add_css_class("pending-request");
            }
            if requested && self.reviewed_request.borrow().as_ref() == Some(&request.id) {
                card.add_css_class("review-highlight");
                self.review_highlight.replace(Some(card.clone().upcast()));
            }
            card.append(&row);
            card.append(&live.root);
            receiver_list.append(&card);
            self.receiver_progress
                .borrow_mut()
                .push((request.id.clone(), live));
        }
        self.details.append(&receivers);
    }
}
