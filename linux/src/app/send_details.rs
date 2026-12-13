use std::rc::Rc;

use adw::prelude::*;
use gtk::{gio, glib};
use vnidrop::TransferAccessMode;
use vnidrop_gnome::{
    invitation,
    presentation::{self, InvitationStatus, InvitationTransfer, ReceiverStatus},
    progress,
    session::Snapshot,
};

use super::{
    i18n::{format, text},
    widgets::{status, status_icon, Idle, ProgressView, StatusProgress},
    App,
};

pub(super) fn boxed_list() -> gtk::ListBox {
    let list = gtk::ListBox::builder()
        .selection_mode(gtk::SelectionMode::None)
        .build();
    list.add_css_class("boxed-list");
    list
}

/// A boxed-list row that explains an empty list: a bold title over one sentence.
pub(super) fn placeholder(title: &str, body: &str) -> gtk::ListBoxRow {
    let column = gtk::Box::builder()
        .orientation(gtk::Orientation::Vertical)
        .spacing(2)
        .margin_top(18)
        .margin_bottom(18)
        .margin_start(24)
        .margin_end(24)
        .build();
    let heading = gtk::Label::builder()
        .label(text(title))
        .wrap(true)
        .justify(gtk::Justification::Center)
        .build();
    heading.add_css_class("heading");
    let detail = gtk::Label::builder()
        .label(text(body))
        .wrap(true)
        .justify(gtk::Justification::Center)
        .build();
    detail.add_css_class("dim-label");
    detail.add_css_class("caption-text");
    column.append(&heading);
    column.append(&detail);
    gtk::ListBoxRow::builder()
        .activatable(false)
        .child(&column)
        .build()
}

pub(super) fn group(title: Option<&str>, child: &impl IsA<gtk::Widget>) -> gtk::Box {
    let group = gtk::Box::new(gtk::Orientation::Vertical, 12);
    if let Some(title) = title {
        let heading = gtk::Label::builder().label(text(title)).xalign(0.0).build();
        heading.add_css_class("heading");
        group.append(&heading);
    }
    group.append(child);
    group
}

impl App {
    pub(super) fn render_send_details(
        self: &Rc<Self>,
        transfer: &InvitationTransfer,
        snapshot: &Snapshot,
    ) {
        if transfer.lifecycle == InvitationStatus::Importing {
            let bar = StatusProgress::new();
            bar.update(progress::for_transfer(&snapshot.events, transfer).as_ref());
            let page = status(
                &status_icon("document-send-symbolic"),
                &text("linux_preparing_files"),
                &self.contents(transfer),
                Some(bar.root.upcast_ref()),
            );
            self.status_progress.replace(Some(bar));
            self.show_detail_cancel(transfer.transfer_id, transfer.role);
            self.details.set_valign(gtk::Align::Center);
            self.details.append(&page);
            return;
        }
        let sharing = transfer.lifecycle == InvitationStatus::Sharing;
        if sharing && transfer.access_mode == TransferAccessMode::Public {
            let banner = self.object::<adw::Banner>("failure_banner");
            banner.set_title(&text("linux_anyone_banner"));
            banner.set_button_label(None);
            banner.set_revealed(true);
        }
        let has_receivers = snapshot
            .requests
            .iter()
            .any(|request| request.transfer_id == transfer.transfer_id);
        if has_receivers {
            self.append_receivers(transfer, snapshot);
        } else {
            self.append_summary(transfer);
        }
        if let Some(ticket) = presentation::invitation(transfer) {
            self.append_invitation(transfer, ticket);
        }
        if !has_receivers {
            self.append_receivers(transfer, snapshot);
        }
        self.append_transfer_action(transfer);
    }

    fn contents(&self, transfer: &InvitationTransfer) -> String {
        vnidrop_gnome::receiving::contents(
            transfer.file_count,
            &glib::format_size(transfer.total_size),
        )
    }

    /// The share as one row: its name, what it holds and a thumbnail or type icon.
    fn append_summary(self: &Rc<Self>, transfer: &InvitationTransfer) {
        let row = adw::ActionRow::builder()
            .title(glib::markup_escape_text(
                transfer.transfer_name.as_deref().unwrap_or("VniDrop"),
            ))
            .subtitle(self.contents(transfer))
            .build();
        let preview = self.previews.borrow().get(&transfer.transfer_id).cloned();
        let thumbnail = match preview {
            Some(texture) => {
                let picture = gtk::Picture::for_paintable(&texture);
                picture.set_content_fit(gtk::ContentFit::Cover);
                picture.set_size_request(32, 32);
                picture.add_css_class("transfer-thumbnail");
                picture.set_overflow(gtk::Overflow::Hidden);
                picture.upcast::<gtk::Widget>()
            }
            None => gtk::Image::from_icon_name(if transfer.file_count == 1 {
                "text-x-generic-symbolic"
            } else {
                "folder-documents-symbolic"
            })
            .upcast(),
        };
        thumbnail.set_valign(gtk::Align::Center);
        row.add_prefix(&thumbnail);
        let list = boxed_list();
        list.append(&row);
        self.details.append(&list);
    }

    /// The QR code on its white card, then Save Invitation File… and the approval switch.
    fn append_invitation(self: &Rc<Self>, transfer: &InvitationTransfer, ticket: &str) {
        let code = super::qr::inline(self, transfer.transfer_id, ticket);
        code.set_halign(gtk::Align::Center);
        self.details.append(&code);

        let list = boxed_list();
        let save = adw::ActionRow::builder()
            .title(text("mac_save_invitation_file"))
            .activatable(true)
            .build();
        save.add_prefix(&gtk::Image::from_icon_name("document-save-symbolic"));
        let (ticket, name) = (
            ticket.to_owned(),
            invitation::file_name(transfer.transfer_name.as_deref().unwrap_or("VniDrop")),
        );
        let weak = Rc::downgrade(self);
        save.connect_activated(move |_| {
            if let Some(app) = weak.upgrade() {
                app.save_invitation(ticket.clone(), name.clone());
            }
        });
        list.append(&save);

        let ask = adw::SwitchRow::builder()
            .title(text("linux_ask_each_receiver"))
            .subtitle(text("linux_ask_each_receiver_body"))
            .active(transfer.access_mode != TransferAccessMode::Public)
            .build();
        let (weak, id) = (Rc::downgrade(self), transfer.transfer_id);
        ask.connect_active_notify(move |row| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            let mode = if row.is_active() {
                TransferAccessMode::ApprovalRequired
            } else {
                TransferAccessMode::Public
            };
            app.dispatch(
                move |session| session.call(|core| core.set_transfer_access_mode(id, mode)),
                |app, result| {
                    if let Err(key) = result {
                        app.error(key);
                    }
                    app.refresh();
                },
            );
        });
        list.append(&ask);
        self.details.append(&list);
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
                        Ok(_) => app.error("linux_invitation_saved"),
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
        let list = boxed_list();
        let requests: Vec<_> = snapshot
            .requests
            .iter()
            .filter(|request| request.transfer_id == id)
            .collect();
        if requests.is_empty() {
            list.append(&placeholder(
                "linux_no_one_asked",
                "linux_no_one_asked_body",
            ));
        }
        // Finished receivers stay in view so the page shows who got the files;
        // only an overflow of older ones moves to the history dialog.
        const FINISHED_SHOWN: usize = 5;
        let finished = requests
            .iter()
            .filter(|request| super::receivers::is_finished(request.delivery))
            .count();
        let hidden = finished.saturating_sub(FINISHED_SHOWN);
        // Requests arrive newest first, so the oldest finished ones are the ones left out.
        let mut shown = 0;
        for request in requests.iter().filter(|request| {
            if !super::receivers::is_finished(request.delivery) {
                return true;
            }
            shown += 1;
            shown <= FINISHED_SHOWN
        }) {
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
            row.add_css_class("review-target");
            row.add_prefix(&gtk::Image::from_icon_name(
                vnidrop_gnome::devices::platform_icon(request.receiver_platform),
            ));
            let live = ProgressView::row(
                &row,
                Idle {
                    heading: text(status),
                },
            );
            live.update(
                progress::for_receiver(&snapshot.events, request, transfer.total_size).as_ref(),
            );
            row.add_suffix(&live.root);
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
                let refuse = gtk::Button::with_label(&text("linux_deny"));
                let approve = gtk::Button::with_label(&text("linux_allow"));
                approve.add_css_class("suggested-action");
                for (button, accepted) in [(&approve, true), (&refuse, false)] {
                    let weak = Rc::downgrade(self);
                    let request_id = request.id.clone();
                    let (row, receiver) = (row.downgrade(), receiver.clone());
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
                        let (row, receiver) = (row.clone(), receiver.clone());
                        app.dispatch(
                            move |session| {
                                session.call(|core| {
                                    core.respond_receiver_request(request, accepted, None)
                                })
                            },
                            move |app, result| {
                                match result {
                                    Err(key) => {
                                        row.set_sensitive(true);
                                        app.error(key);
                                    }
                                    Ok(_) if accepted => {
                                        app.toasts.add_toast(adw::Toast::new(&format(
                                            "linux_receiver_approved",
                                            &[("device", &receiver)],
                                        )))
                                    }
                                    Ok(_) => {}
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
                if self.reviewed_request.borrow().as_ref() == Some(&request.id) {
                    row.add_css_class("review-highlight");
                    self.review_highlight.replace(Some(row.clone().upcast()));
                }
            }
            list.append(&row);
            self.receiver_progress
                .borrow_mut()
                .push((request.id.clone(), live));
        }
        if hidden > 0 {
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
            list.append(&history);
        }
        self.details
            .append(&group(Some("transfer_receivers_title"), &list));
    }
}
