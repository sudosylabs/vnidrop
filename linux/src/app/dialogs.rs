use std::{path::PathBuf, rc::Rc, time::Duration};

use adw::prelude::*;
use gtk::{gio, glib};
use vnidrop_gnome::{error::Result, invitation, preferences::Preferences};

use super::{i18n::text, App};

#[derive(Clone)]
pub(super) struct ReceiveDraft {
    pub ticket: String,
    pub folder: PathBuf,
    /// Who offered the files, for the waiting and error pages.
    pub sender: String,
}

pub(super) fn downloads_folder() -> PathBuf {
    vnidrop_gnome::settings::default_receive_folder(
        glib::user_special_dir(glib::UserDirectory::Downloads)
            .unwrap_or_else(|| glib::home_dir().join("Downloads")),
        std::path::Path::new("/.flatpak-info").exists(),
    )
}

pub(super) struct PreferenceWrite {
    update: Box<dyn FnOnce(&mut Preferences)>,
    result: async_channel::Sender<Result<()>>,
}

// libadwaita 1.9 skips the embedded dialog host for a fixed-size root.
// Let it select the host during presentation only. Restore the size policy
// synchronously before GTK handles input. The queue relies on visible_dialog().
fn with_dialog_host(parent: &impl IsA<gtk::Widget>, show: impl FnOnce()) {
    let window = parent
        .root()
        .and_downcast::<gtk::Window>()
        .filter(|w| !w.is_resizable());
    if let Some(window) = &window {
        window.set_resizable(true);
    }
    show();
    if let Some(window) = window {
        window.set_resizable(false);
    }
}

pub(super) fn present(dialog: &impl IsA<adw::Dialog>, parent: &impl IsA<gtk::Widget>) {
    with_dialog_host(parent, || dialog.present(Some(parent)));
}

pub(super) async fn choose(
    dialog: adw::AlertDialog,
    parent: &impl IsA<gtk::Widget>,
) -> glib::GString {
    let parent = parent.as_ref().clone();
    gio::GioFuture::new(&dialog, move |alert, cancel, send| {
        with_dialog_host(&parent, || {
            alert
                .clone()
                .choose(Some(&parent), Some(cancel), move |response| {
                    send.resolve(response)
                });
        });
    })
    .await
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
    choose(dialog, parent).await == "confirm"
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
            || self.review_on_screen.get()
            || self.reconfiguring.get()
            || self.session.borrow().is_none()
            || self.closing.get()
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
