use std::{path::PathBuf, rc::Rc};

use adw::prelude::*;
use gtk::{gio, glib};

use super::{
    dialogs::ReceiveDraft,
    i18n::{format, text},
    widgets::{pill, pills, status, status_icon},
    App,
};

/// “2 files (96.6 MB)”: the count and size a sender offers.
pub(super) fn offered(file_count: u64, size: u64) -> String {
    std::format!(
        "{} ({})",
        format("transfer_file_count", &[("count", &file_count.to_string())]),
        glib::format_size(size)
    )
}

impl App {
    fn receive_content(&self) -> gtk::Box {
        self.object::<gtk::Box>("invitation_content")
    }

    fn set_receive_content(&self, child: &impl IsA<gtk::Widget>) {
        let content = self.receive_content();
        while let Some(old) = content.first_child() {
            content.remove(&old);
        }
        content.append(child);
    }

    /// Opens the Receive page on its first step unless it is already showing.
    pub(super) fn show_receive(self: &Rc<Self>) {
        if self.session.borrow().is_none() || self.closing.get() {
            return;
        }
        let page = self.object::<adw::NavigationPage>("open_page");
        if self.content_nav.visible_page().as_ref() != Some(&page) {
            self.content_nav.pop_to_tag("home");
            self.content_nav.push(&page);
        }
        self.show_receive_start();
    }

    fn show_receive_start(self: &Rc<Self>) {
        self.review_on_screen.set(false);
        let select = pill("linux_select_file", true);
        let weak = Rc::downgrade(self);
        select.connect_clicked(move |_| {
            if let Some(app) = weak.upgrade() {
                app.pick_invitation();
            }
        });
        self.set_receive_content(&status(
            &status_icon("document-open-symbolic"),
            &text("linux_open_invitation_title"),
            &text("linux_open_invitation_body"),
            Some(&pills(&[&select])),
        ));
    }

    fn ensure_receive_page(self: &Rc<Self>) {
        let page = self.object::<adw::NavigationPage>("open_page");
        if self.content_nav.visible_page().as_ref() != Some(&page) {
            self.content_nav.pop_to_tag("home");
            self.content_nav.push(&page);
        }
    }

    /// Accept Files?: the offer as a question, with Accept and Save As….
    pub(super) fn present_receive_review(
        self: &Rc<Self>,
        ticket: String,
        inspection: vnidrop::TicketInspection,
    ) {
        self.ensure_receive_page();
        self.review_on_screen.set(true);
        let metadata = inspection.metadata;
        let sender = metadata
            .sender_name
            .clone()
            .filter(|name| !name.trim().is_empty())
            .unwrap_or_else(|| text("linux_the_sender"));
        let accept = pill("linux_accept", true);
        let save_as = pill("linux_save_as", false);
        let review = Rc::new((ticket, metadata.transfer_id, sender.clone()));
        let weak = Rc::downgrade(self);
        let offer = review.clone();
        accept.connect_clicked(move |button| {
            if let Some(app) = weak.upgrade() {
                button.set_sensitive(false);
                let folder = app.preferences.borrow().receive_directory.clone();
                app.start_receive(&offer, folder);
            }
        });
        let weak = Rc::downgrade(self);
        save_as.connect_clicked(move |_| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            let offer = review.clone();
            glib::spawn_future_local(async move {
                if let Some(folder) = app.choose_folder().await {
                    app.start_receive(&offer, folder);
                }
            });
        });
        self.set_receive_content(&status(
            &status_icon(vnidrop_gnome::devices::platform_icon(
                metadata.sender_platform,
            )),
            &text("linux_accept_files"),
            &format(
                "linux_wants_to_send",
                &[
                    ("device", &sender),
                    (
                        "contents",
                        &offered(metadata.file_count, metadata.total_size),
                    ),
                ],
            ),
            Some(&pills(&[&accept, &save_as])),
        ));
        self.reviewing.set(false);
    }

    pub(super) fn present_unreadable_invitation(self: &Rc<Self>, key: &str) {
        self.ensure_receive_page();
        self.review_on_screen.set(true);
        let select = pill("linux_select_file", true);
        let weak = Rc::downgrade(self);
        select.connect_clicked(move |_| {
            if let Some(app) = weak.upgrade() {
                app.pick_invitation();
            }
        });
        self.set_receive_content(&status(
            &status_icon("dialog-warning-symbolic"),
            &text("linux_invitation_unreadable_title"),
            &text(key),
            Some(&pills(&[&select])),
        ));
        self.reviewing.set(false);
    }

    /// Starts receiving into `folder` as this device's name, then shows the transfer's page.
    fn start_receive(self: &Rc<Self>, offer: &(String, u64, String), folder: PathBuf) {
        let (ticket, transfer_id, sender) = offer.clone();
        let Some(path) = folder.to_str().map(str::to_owned) else {
            self.error("linux_local_files_only");
            return;
        };
        let receiver = self.preferences.borrow().username.trim().to_owned();
        let app = self.clone();
        glib::spawn_future_local(async move {
            let destination = folder.clone();
            let result =
                gio::spawn_blocking(move || vnidrop_gnome::settings::validate_folder(&destination))
                    .await
                    .unwrap_or(Err("error_filesystem"));
            if let Err(key) = result {
                app.error(key);
                app.show_receive_start();
                return;
            }
            app.receive_drafts.borrow_mut().insert(
                transfer_id,
                ReceiveDraft {
                    ticket: ticket.clone(),
                    folder,
                    sender,
                },
            );
            let name = (!receiver.is_empty()).then_some(receiver);
            app.dispatch_background(
                true,
                move |session| session.call(|core| core.receive(ticket, path, name)),
                |app, result| {
                    if let Err(key) = result {
                        if key != "progress_cancelled" {
                            app.error(key);
                        }
                    }
                    app.refresh();
                },
            );
            app.navigating.set(true);
            app.content_nav.pop_to_tag("home");
            app.navigating.set(false);
            app.selected.replace(Some((transfer_id, "receive".into())));
            app.show_transfers();
            app.refresh();
        });
    }

    /// Try Again after a failed receive: the same invitation into the same folder.
    pub(super) fn retry_receive(self: &Rc<Self>, transfer_id: u64) {
        let Some(draft) = self.receive_drafts.borrow().get(&transfer_id).cloned() else {
            let ticket = self.banner_ticket.borrow().clone();
            if let Some(ticket) = ticket {
                self.review_saved_invitation(ticket);
            }
            return;
        };
        self.start_receive(&(draft.ticket, transfer_id, draft.sender), draft.folder);
    }
}
