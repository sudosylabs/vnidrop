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
    widgets::{Idle, ProgressView},
    App,
};

pub(super) fn boxed_list() -> gtk::ListBox {
    let list = gtk::ListBox::builder()
        .selection_mode(gtk::SelectionMode::None)
        .build();
    list.add_css_class("boxed-list");
    list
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

/// The share's own progress while importing, else every sending receiver summed under "Sending to N".
pub(super) fn send_progress(
    snapshot: &Snapshot,
    transfer: &InvitationTransfer,
) -> (Option<progress::Progress>, Option<String>) {
    if let Some(own) = progress::for_transfer(&snapshot.events, transfer) {
        return (Some(own), None);
    }
    if transfer.role != InvitationDirection::Send || transfer.lifecycle != InvitationStatus::Sharing
    {
        return (None, None);
    }
    match progress::for_receivers(&snapshot.events, &snapshot.requests, transfer) {
        Some((count, sum)) => (
            Some(sum),
            Some(format(
                "linux_sending_to_devices",
                &[("count", &count.to_string())],
            )),
        ),
        None => (None, None),
    }
}

impl App {
    pub(super) fn render_send_details(
        self: &Rc<Self>,
        transfer: &InvitationTransfer,
        snapshot: &Snapshot,
    ) {
        let summary = vnidrop_gnome::receiving::contents(
            transfer.file_count,
            &glib::format_size(transfer.total_size),
        );
        let (heading, count) = presentation::share_heading(transfer, &snapshot.requests);
        let waiting = heading == "linux_waiting_for_receivers";
        let live = ProgressView::headline(Idle {
            heading: match count {
                Some(count) => format(heading, &[("count", &count.to_string())]),
                None => text(heading),
            },
            detail: summary,
            hint: if waiting {
                text("linux_share_hint")
            } else {
                String::new()
            },
        });
        let (progress, heading) = send_progress(snapshot, transfer);
        live.update_titled(progress.as_ref(), heading);
        self.details.append(&live.root);
        self.detail_progress.replace(Some(live));

        if let Some(ticket) = presentation::invitation(transfer) {
            self.append_invitation(transfer, ticket);
        }
        self.append_files(transfer);
        self.append_receivers(transfer, snapshot);
        self.append_access(transfer);
        self.append_transfer_action(transfer);
    }

    fn append_invitation(self: &Rc<Self>, transfer: &InvitationTransfer, ticket: &str) {
        let content = gtk::Box::builder()
            .spacing(18)
            .margin_top(12)
            .margin_bottom(12)
            .margin_start(12)
            .margin_end(12)
            .build();
        let code = super::qr::inline(self, transfer.transfer_id, ticket);
        content.append(&code);
        let column = gtk::Box::builder()
            .orientation(gtk::Orientation::Vertical)
            .spacing(12)
            .valign(gtk::Align::Center)
            .hexpand(true)
            .build();
        let hint = gtk::Label::builder()
            .label(text("linux_invitation_hint"))
            .wrap(true)
            .xalign(0.0)
            .build();
        hint.add_css_class("dim-label");
        column.append(&hint);
        let buttons = gtk::Box::new(gtk::Orientation::Horizontal, 6);
        let copy = gtk::Button::with_label(&text("linux_copy_invitation"));
        let copied = ticket.to_owned();
        let weak = Rc::downgrade(self);
        copy.connect_clicked(move |button| {
            button.clipboard().set_text(&copied);
            if let Some(app) = weak.upgrade() {
                app.toasts
                    .add_toast(adw::Toast::new(&text("linux_invitation_copied")));
            }
        });
        buttons.append(&copy);
        let save = gtk::Button::with_label(&text("linux_save_as"));
        let (ticket, name) = (
            ticket.to_owned(),
            invitation::file_name(transfer.transfer_name.as_deref().unwrap_or("VniDrop")),
        );
        let weak = Rc::downgrade(self);
        save.connect_clicked(move |_| {
            if let Some(app) = weak.upgrade() {
                app.save_invitation(ticket.clone(), name.clone());
            }
        });
        buttons.append(&save);
        column.append(&buttons);
        content.append(&column);
        let list = boxed_list();
        list.append(
            &gtk::ListBoxRow::builder()
                .activatable(false)
                .child(&content)
                .build(),
        );
        self.details.append(&group(Some("linux_invitation"), &list));
    }

    /// The shared files, read once per share: the list never changes after import.
    fn append_files(self: &Rc<Self>, transfer: &InvitationTransfer) {
        let id = transfer.transfer_id;
        let Some(files) = self.transfer_files.borrow().get(&id).cloned() else {
            self.dispatch(
                move |session| session.call(|core| core.list_transfer_files(id)),
                move |app, result| {
                    if let Ok(files) = result {
                        app.transfer_files.borrow_mut().insert(id, files);
                        app.detail_fingerprint.borrow_mut().clear();
                        app.render_details();
                    }
                },
            );
            return;
        };
        if files.is_empty() {
            return;
        }
        const SHOWN: usize = 5;
        let list = boxed_list();
        for file in files.iter().take(SHOWN) {
            let row = adw::ActionRow::builder()
                .title(glib::markup_escape_text(&file.relative_path))
                .build();
            let (content_type, _) = gio::content_type_guess(Some(&file.relative_path), None);
            row.add_prefix(&gtk::Image::from_gicon(
                &gio::content_type_get_symbolic_icon(&content_type),
            ));
            let size = gtk::Label::new(Some(&glib::format_size(file.size)));
            size.add_css_class("dim-label");
            row.add_suffix(&size);
            list.append(&row);
        }
        if files.len() > SHOWN {
            let more = adw::ActionRow::builder()
                .title(format(
                    "send_more_count",
                    &[("count", &(files.len() - SHOWN).to_string())],
                ))
                .build();
            more.add_css_class("dim-label");
            list.append(&more);
        }
        self.details.append(&group(Some("metadata_files"), &list));
    }

    fn append_access(self: &Rc<Self>, transfer: &InvitationTransfer) {
        let row = adw::ComboRow::builder()
            .title(text("linux_who_can_receive"))
            .model(&gtk::StringList::new(&[
                &text("linux_access_ask"),
                &text("linux_access_anyone"),
            ]))
            .selected(u32::from(
                transfer.access_mode == TransferAccessMode::Public,
            ))
            .sensitive(transfer.lifecycle == InvitationStatus::Sharing)
            .build();
        let describe = |row: &adw::ComboRow| {
            row.set_subtitle(&text(if row.selected() == 1 {
                "linux_access_anyone_description"
            } else {
                "linux_access_ask_description"
            }));
        };
        describe(&row);
        let (weak, id) = (Rc::downgrade(self), transfer.transfer_id);
        row.connect_selected_notify(move |row| {
            describe(row);
            let Some(app) = weak.upgrade() else {
                return;
            };
            let mode = if row.selected() == 1 {
                TransferAccessMode::Public
            } else {
                TransferAccessMode::ApprovalRequired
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
        let list = boxed_list();
        list.append(&row);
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
            let row = adw::ActionRow::builder()
                .title(text("linux_no_receivers"))
                .build();
            row.add_css_class("dim-label");
            list.append(&row);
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
                    ..Idle::default()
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
                let refuse = gtk::Button::with_label(&text("button_refuse"));
                refuse.set_tooltip_text(Some(&text("button_refuse")));
                let approve = gtk::Button::with_label(&text("button_approve"));
                approve.set_tooltip_text(Some(&text("button_approve")));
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
