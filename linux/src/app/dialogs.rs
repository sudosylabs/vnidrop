use std::{cell::RefCell, path::PathBuf, rc::Rc, time::Duration};

use adw::prelude::*;
use gtk::{gio, glib};
use vnidrop_gnome::{error::Result, invitation, preferences::Preferences};

use super::{
    i18n::{format, text},
    App,
};

#[derive(Clone)]
pub(super) struct ReceiveDraft {
    pub ticket: String,
    pub folder: PathBuf,
    pub name: String,
}

pub(super) fn downloads_folder() -> PathBuf {
    glib::user_special_dir(glib::UserDirectory::Downloads)
        .unwrap_or_else(|| glib::home_dir().join("Downloads"))
}

pub(super) struct PreferenceWrite {
    update: Box<dyn FnOnce(&mut Preferences)>,
    result: async_channel::Sender<Result<()>>,
}

pub async fn confirm(
    parent: &impl IsA<gtk::Widget>,
    heading: &str,
    body: &str,
    action: &str,
) -> bool {
    confirm_text(parent, &text(heading), &text(body), action).await
}

/// A destructive confirmation whose heading and body are already localized.
pub async fn confirm_text(
    parent: &impl IsA<gtk::Widget>,
    heading: &str,
    body: &str,
    action: &str,
) -> bool {
    let dialog = adw::AlertDialog::builder()
        .heading(heading)
        .body(body)
        .build();
    dialog.add_responses(&[
        ("cancel", &text("button_cancel")),
        ("confirm", &text(action)),
    ]);
    dialog.set_close_response("cancel");
    dialog.set_default_response(Some("cancel"));
    dialog.set_response_appearance("confirm", adw::ResponseAppearance::Destructive);
    dialog.choose_future(Some(parent)).await == "confirm"
}

pub(super) fn content(title: &str) -> (adw::Dialog, gtk::Box, adw::HeaderBar) {
    let header = adw::HeaderBar::new();
    let rows = gtk::Box::builder()
        .orientation(gtk::Orientation::Vertical)
        .spacing(24)
        .margin_top(24)
        .margin_bottom(24)
        .margin_start(24)
        .margin_end(24)
        .build();
    let scroll = gtk::ScrolledWindow::builder()
        .hscrollbar_policy(gtk::PolicyType::Never)
        .propagate_natural_height(true)
        .child(&rows)
        .build();
    let toolbar = adw::ToolbarView::builder().content(&scroll).build();
    toolbar.add_top_bar(&header);
    let dialog = adw::Dialog::builder()
        .title(text(title))
        .content_width(480)
        .content_height(520)
        .child(&toolbar)
        .build();
    (dialog, rows, header)
}

pub(super) fn scrollable_content(title: &str) -> (adw::Dialog, gtk::Box) {
    let (dialog, rows, _) = content(title);
    rows.ancestor(gtk::ScrolledWindow::static_type())
        .and_downcast::<gtk::ScrolledWindow>()
        .unwrap()
        .set_propagate_natural_height(false);
    (dialog, rows)
}

pub(super) fn close(dialog: &impl IsA<adw::Dialog>) {
    let dialog = dialog.as_ref();
    if dialog.parent().is_none() || !dialog.close() || dialog.parent().is_none() {
        return;
    }
    // libadwaita 1.5 opens on its second frame, overriding an earlier close.
    let frames = std::cell::Cell::new(0);
    dialog.add_tick_callback(move |dialog, _| {
        frames.set(frames.get() + 1);
        if dialog.parent().is_none() {
            return glib::ControlFlow::Break;
        }
        if frames.get() < 3 {
            return glib::ControlFlow::Continue;
        }
        dialog.close();
        glib::ControlFlow::Break
    });
}

pub fn fact(title: &str, value: &str) -> adw::ActionRow {
    let row = adw::ActionRow::builder()
        .title(text(title))
        .subtitle(glib::markup_escape_text(value))
        .subtitle_selectable(true)
        .build();
    super::widgets::protect_selection(&row);
    row
}

impl App {
    pub(super) fn pick_invitation(self: &Rc<Self>) {
        let app = self.clone();
        glib::spawn_future_local(async move {
            let filter = gtk::FileFilter::new();
            filter.set_name(Some(&text("linux_invitation")));
            filter.add_suffix("vnd");
            let filters = gio::ListStore::new::<gtk::FileFilter>();
            filters.append(&filter);
            let picker = gtk::FileDialog::builder()
                .title(text("linux_open_invitation"))
                .filters(&filters)
                .default_filter(&filter)
                .build();
            match picker.open_future(Some(&app.window)).await {
                Ok(file) => app.enqueue_invitation(file),
                Err(error) if error.matches(gtk::DialogError::Dismissed) => (),
                Err(_) => app.error("error_selection_failed"),
            }
        });
    }

    pub(super) fn enqueue_invitation(self: &Rc<Self>, file: gio::File) {
        if self.pending.borrow().len() >= 16 {
            self.error("error_invalid_input");
            return;
        }
        self.pending.borrow_mut().push_back(file);
        self.pump_invitations();
    }

    pub(super) fn pump_invitations(self: &Rc<Self>) {
        if self.reviewing.get()
            || self.reconfiguring.get()
            || self.session.borrow().is_none()
            || self.closing.get()
            || self.composer.borrow().is_some()
            || self.window.visible_dialog().is_some()
        {
            return;
        }
        let Some(file) = self.pending.borrow_mut().pop_front() else {
            return;
        };
        self.reviewing.set(true);
        let path = file.path();
        self.dispatch(
            move |session| {
                let path = path.ok_or("linux_local_files_only")?;
                let ticket = invitation::read(&path)?;
                let inspection = session.call(|core| core.inspect_ticket(ticket.clone()))?;
                Ok((ticket, inspection))
            },
            |app, result| {
                let (ticket, inspection) = match result {
                    Ok(value) => value,
                    Err(key) => {
                        // Stays reviewing until the alert closes, so the queue waits for it.
                        app.present_unreadable_invitation(key);
                        return;
                    }
                };
                app.present_receive_review(ticket, inspection);
            },
        );
    }

    pub(super) fn review_saved_invitation(self: &Rc<Self>, ticket: String) {
        if self.window.visible_dialog().is_some() || self.reviewing.replace(true) {
            return;
        }
        self.dispatch(
            move |session| {
                let inspection = session.call(|core| core.inspect_ticket(ticket.clone()))?;
                Ok((ticket, inspection))
            },
            |app, result| match result {
                Ok((ticket, inspection)) => app.present_receive_review(ticket, inspection),
                Err(key) => {
                    app.reviewing.set(false);
                    app.error(key);
                }
            },
        );
    }

    fn present_receive_review(
        self: &Rc<Self>,
        ticket: String,
        inspection: vnidrop::TicketInspection,
    ) {
        let app = self;
        let (dialog, rows, header) = content("linux_receive_transfer");
        header.set_show_start_title_buttons(false);
        header.set_show_end_title_buttons(false);
        let metadata = inspection.metadata;
        let previous = app
            .receive_drafts
            .borrow()
            .get(&metadata.transfer_id)
            .cloned();

        let heading = gtk::Box::new(gtk::Orientation::Vertical, 4);
        let title = gtk::Label::builder()
            .label(&metadata.transfer_name)
            .wrap(true)
            .justify(gtk::Justification::Center)
            .build();
        title.add_css_class("title-2");
        heading.append(&title);
        let contents = vnidrop_gnome::receiving::contents(
            metadata.file_count,
            &glib::format_size(metadata.total_size),
        );
        let summary = gtk::Label::builder()
            .label(match &metadata.sender_name {
                Some(sender) => format(
                    "format_separated_pair",
                    &[
                        (
                            "first",
                            &format(
                                "saved_devices_transfer_direction_incoming",
                                &[("device", sender)],
                            ),
                        ),
                        ("second", &contents),
                    ],
                ),
                None => contents,
            })
            .wrap(true)
            .justify(gtk::Justification::Center)
            .build();
        summary.add_css_class("dim-label");
        heading.append(&summary);
        rows.append(&heading);

        let receiver_name = adw::EntryRow::builder()
            .title(text("linux_device_name"))
            .text(
                previous
                    .as_ref()
                    .map(|d| d.name.clone())
                    .unwrap_or_else(|| app.preferences.borrow().username.clone()),
            )
            .build();
        let receiver_group = adw::PreferencesGroup::new();
        receiver_group.add(&receiver_name);
        let name_hint = gtk::Label::builder()
            .label(text("receive_name_hint"))
            .wrap(true)
            .xalign(0.0)
            .margin_top(6)
            .build();
        name_hint.add_css_class("caption");
        name_hint.add_css_class("dim-label");
        let name_column = gtk::Box::new(gtk::Orientation::Vertical, 0);
        name_column.append(&receiver_group);
        name_column.append(&name_hint);
        rows.append(&name_column);

        let folder: Rc<RefCell<PathBuf>> = Rc::new(RefCell::new(
            previous
                .as_ref()
                .map(|d| d.folder.clone())
                .unwrap_or_else(|| app.preferences.borrow().receive_directory.clone()),
        ));
        let destination = adw::PreferencesGroup::new();
        let row = adw::ActionRow::builder()
            .title(text("linux_save_to"))
            .build();
        let choose = gtk::Button::builder()
            .label(text("button_choose_ellipsis"))
            .valign(gtk::Align::Center)
            .build();
        row.add_suffix(&choose);
        destination.add(&row);
        let reset = gtk::Button::builder()
            .label(text("linux_reset"))
            .valign(gtk::Align::Center)
            .build();
        reset.add_css_class("flat");
        reset.add_css_class("accent");
        let reset_row = adw::ActionRow::builder()
            .title(text("linux_reset_receive_folder"))
            .build();
        reset_row.add_suffix(&reset);
        destination.add(&reset_row);
        rows.append(&destination);
        let approval = gtk::Label::builder()
            .label(text("linux_receive_approval_hint"))
            .wrap(true)
            .xalign(0.0)
            .build();
        approval.add_css_class("caption");
        approval.add_css_class("dim-label");
        rows.append(&approval);

        let cancel = gtk::Button::with_label(&text("button_cancel"));
        header.pack_start(&cancel);
        let receive = gtk::Button::builder()
            .label(text("button_receive"))
            .sensitive(false)
            .build();
        receive.add_css_class("suggested-action");
        header.pack_end(&receive);
        let closing = dialog.downgrade();
        cancel.connect_clicked(move |_| {
            if let Some(dialog) = closing.upgrade() {
                dialog.close();
            }
        });

        // Each folder change starts a check; only the latest one may update the dialog.
        let generation = Rc::new(std::cell::Cell::new(0u32));
        let check: Rc<dyn Fn()> = {
            let (folder, row, reset_row, receive, generation) = (
                folder.clone(),
                row.clone(),
                reset_row.clone(),
                receive.clone(),
                generation.clone(),
            );
            Rc::new(move || {
                let path = folder.borrow().clone();
                row.set_subtitle(&glib::markup_escape_text(
                    &vnidrop_gnome::receiving::display_folder(&path, &glib::home_dir()),
                ));
                row.remove_css_class("error");
                reset_row.set_visible(path != downloads_folder());
                receive.set_sensitive(false);
                let current = generation.get().wrapping_add(1);
                generation.set(current);
                let (row, receive, generation) = (row.clone(), receive.clone(), generation.clone());
                glib::spawn_future_local(async move {
                    let result = gio::spawn_blocking(move || {
                        vnidrop_gnome::settings::validate_folder(&path)
                    })
                    .await
                    .unwrap_or(Err("error_filesystem"));
                    if generation.get() != current {
                        return;
                    }
                    match result {
                        Ok(()) => receive.set_sensitive(true),
                        Err(_) => {
                            row.set_subtitle(&std::format!(
                                "✕ {}",
                                text("linux_folder_not_writable")
                            ));
                            row.add_css_class("error");
                        }
                    }
                });
            })
        };
        check();
        let weak = Rc::downgrade(app);
        let (selected_folder, recheck) = (folder.clone(), check.clone());
        choose.connect_clicked(move |_| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            let (folder, recheck) = (selected_folder.clone(), recheck.clone());
            glib::spawn_future_local(async move {
                if let Some(path) = app.choose_folder().await {
                    folder.replace(path);
                    recheck();
                }
            });
        });
        let (reset_folder, recheck) = (folder.clone(), check.clone());
        reset.connect_clicked(move |_| {
            reset_folder.replace(downloads_folder());
            recheck();
        });

        let weak = Rc::downgrade(app);
        let dialog_copy = dialog.downgrade();
        receive.connect_clicked(move |button| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            let Some(dialog_copy) = dialog_copy.upgrade() else {
                return;
            };
            let Some(path) = folder.borrow().to_str().map(str::to_owned) else {
                app.error("linux_local_files_only");
                return;
            };
            button.set_sensitive(false);
            let receiver = receiver_name.text().trim().to_string();
            if receiver.is_empty() {
                button.set_sensitive(true);
                app.error("error_invalid_input");
                return;
            }
            let ticket = ticket.clone();
            let button = button.clone();
            dialog_copy.set_can_close(false);
            glib::spawn_future_local(async move {
                let destination = PathBuf::from(&path);
                let result = gio::spawn_blocking(move || {
                    vnidrop_gnome::settings::validate_folder(&destination)
                })
                .await
                .unwrap_or(Err("error_filesystem"));
                button.set_sensitive(result.is_ok());
                dialog_copy.set_can_close(true);
                if let Err(key) = result {
                    app.error(key);
                    return;
                }
                app.receive_drafts.borrow_mut().insert(
                    metadata.transfer_id,
                    ReceiveDraft {
                        ticket: ticket.clone(),
                        folder: PathBuf::from(&path),
                        name: receiver.clone(),
                    },
                );
                app.selected
                    .replace(Some((metadata.transfer_id, "receive".into())));
                app.dispatch_background(
                    true,
                    move |session| session.call(|core| core.receive(ticket, path, Some(receiver))),
                    |app, result| {
                        if let Err(key) = result {
                            if key != "progress_cancelled" {
                                app.error(key);
                            }
                        }
                        app.refresh();
                    },
                );
                close(&dialog_copy);
                app.show_transfers();
                app.split.set_show_content(true);
                app.refresh();
            });
        });
        let weak = Rc::downgrade(app);
        dialog.connect_closed(move |_| {
            if let Some(app) = weak.upgrade() {
                app.reviewing.set(false);
                app.pump_invitations();
            }
        });
        dialog.present(Some(&app.window));
    }

    fn present_unreadable_invitation(self: &Rc<Self>, key: &str) {
        let alert = adw::AlertDialog::builder()
            .heading(text("linux_invitation_unreadable_title"))
            .body(text(key))
            .build();
        alert.add_responses(&[
            ("close", &text("button_close")),
            ("open", &text("linux_open_another")),
        ]);
        alert.set_close_response("close");
        alert.set_default_response(Some("open"));
        alert.set_response_appearance("open", adw::ResponseAppearance::Suggested);
        let app = self.clone();
        glib::spawn_future_local(async move {
            let response = alert.choose_future(Some(&app.window)).await;
            app.reviewing.set(false);
            if response == "open" {
                app.pick_invitation();
            }
            app.pump_invitations();
        });
    }

    pub(super) async fn choose_folder(self: &Rc<Self>) -> Option<PathBuf> {
        let picker = gtk::FileDialog::builder()
            .title(text("linux_choose_destination"))
            .build();
        match picker.select_folder_future(Some(&self.window)).await {
            Ok(file) => match file.path() {
                Some(path) => Some(path),
                None => {
                    self.error("linux_local_files_only");
                    None
                }
            },
            Err(error) if error.matches(gtk::DialogError::Dismissed) => None,
            Err(_) => {
                self.error("error_selection_failed");
                None
            }
        }
    }

    pub(super) fn save_preferences(
        self: &Rc<Self>,
        update: impl FnOnce(&mut Preferences) + 'static,
    ) -> async_channel::Receiver<Result<()>> {
        let (result, completion) = async_channel::bounded(1);
        self.preference_queue
            .borrow_mut()
            .push_back(PreferenceWrite {
                update: Box::new(update),
                result,
            });
        if self.saving_preferences.replace(true) {
            return completion;
        }
        let app = self.clone();
        let hold = self.application.hold();
        glib::spawn_future_local(async move {
            loop {
                let Some(write) = app.preference_queue.borrow_mut().pop_front() else {
                    break;
                };
                // Relay reconfiguration commits its settings together with the new session.
                while app.reconfiguring.get() {
                    glib::timeout_future(Duration::from_millis(20)).await;
                }
                let path = app.profile.clone();
                let mut next = app.preferences.borrow().clone();
                (write.update)(&mut next);
                let preferences = next.clone();
                let result = gio::spawn_blocking(move || preferences.save(&path))
                    .await
                    .unwrap_or(Err("error_generic"));
                match result {
                    Ok(()) => {
                        app.preferences.replace(next);
                        app.apply_appearance();
                        app.update_notifications();
                        let _ = write.result.try_send(Ok(()));
                    }
                    Err(key) => {
                        app.apply_appearance();
                        if write.result.try_send(Err(key)).is_err() {
                            app.error(key);
                        }
                    }
                }
            }
            app.saving_preferences.set(false);
            drop(hold);
        });
        completion
    }
}
