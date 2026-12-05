use vnidrop_gnome::presentation::{InvitationDirection, InvitationStatus, ReceiverStatus};

use std::rc::Rc;

use adw::prelude::*;
use gtk::{gio, glib};
use vnidrop_gnome::{presentation, progress};

use super::{
    dialogs::{self, fact},
    i18n::text,
    widgets::ProgressView,
    App,
};

impl App {
    pub(super) fn render(self: &Rc<Self>) {
        if self.reconfiguring.get() {
            return;
        }
        let snapshot = self.snapshot.borrow();
        let Some(snapshot) = snapshot.as_ref() else {
            return;
        };
        if self.reviewed_request.borrow().as_ref().is_some_and(|id| {
            !snapshot
                .requests
                .iter()
                .any(|request| &request.id == id && request.delivery == ReceiverStatus::Requested)
        }) {
            self.clear_review_highlight();
        }
        if self
            .reviewed_offer
            .borrow()
            .as_ref()
            .is_some_and(|id| !snapshot.offers.iter().any(|offer| &offer.transfer_id == id))
        {
            self.clear_review_highlight();
        }
        self.schedule_device_expiry(
            snapshot
                .devices
                .eligible
                .iter()
                .map(|e| e.expires_at)
                .filter(|expiry| *expiry > glib::real_time() / 1000)
                .min(),
        );
        if let Some(history) = self.targeted_history.borrow().as_ref() {
            history.render(self);
        }
        let devices = self.devices.borrow().clone();
        if let Some(devices) = devices {
            devices.render(self);
        }
        self.object::<gtk::Stack>("root")
            .set_visible_child_name(if self.showing_devices.get() {
                "devices"
            } else {
                "main"
            });
        self.render_sidebar(snapshot);
        self.render_details();
        let qr = self.qr.borrow().clone();
        if let Some(qr) = qr {
            qr.refresh(snapshot);
        }
        if let Some(view) = self.detail_progress.borrow().as_ref() {
            let selected = self.selected.borrow();
            let live = snapshot
                .transfers
                .iter()
                .find(|transfer| {
                    selected.as_ref() == Some(&(transfer.transfer_id, transfer.direction.clone()))
                })
                .and_then(|transfer| progress::for_transfer(&snapshot.events, transfer));
            view.update(live.as_ref());
        }
        for (id, view) in self.receiver_progress.borrow().iter() {
            let live = snapshot
                .requests
                .iter()
                .find(|request| request.id == *id)
                .and_then(|request| {
                    snapshot
                        .transfers
                        .iter()
                        .find(|transfer| {
                            transfer.transfer_id == request.transfer_id
                                && transfer.role == InvitationDirection::Send
                                && transfer.lifecycle == InvitationStatus::Sharing
                        })
                        .and_then(|transfer| {
                            progress::for_receiver(&snapshot.events, request, transfer.total_size)
                        })
                });
            view.update(live.as_ref());
        }
        if let Some(history) = self.receiver_history.borrow().as_ref() {
            history.render(&snapshot.requests);
        }
        if let Some(activity) = self.activity.borrow().as_ref() {
            activity.render(&snapshot.events);
        }
    }

    pub(super) fn render_details(self: &Rc<Self>) {
        let snapshot = self.snapshot.borrow();
        let selected = self.selected.borrow();
        let transfer = snapshot.as_ref().and_then(|snapshot| {
            snapshot
                .transfers
                .iter()
                .find(|t| selected.as_ref() == Some(&(t.transfer_id, t.direction.clone())))
        });
        let fingerprint = if let Some(transfer) = transfer {
            let snapshot = snapshot.as_ref().unwrap();
            serde_json::to_string(&(
                transfer,
                snapshot
                    .requests
                    .iter()
                    .filter(|r| r.transfer_id == transfer.transfer_id)
                    .collect::<Vec<_>>(),
                snapshot
                    .artifacts
                    .iter()
                    .filter(|a| a.transfer_local_id == transfer.local_id)
                    .collect::<Vec<_>>(),
            ))
            .unwrap()
        } else if snapshot.as_ref().is_some_and(|s| !s.transfers.is_empty()) {
            "empty".into()
        } else {
            "drop".into()
        };
        if *self.detail_fingerprint.borrow() == fingerprint {
            return;
        }
        self.detail_fingerprint.replace(fingerprint);
        self.review_actions.borrow_mut().clear();
        self.detail_progress.borrow_mut().take();
        self.receiver_progress.borrow_mut().clear();
        // Hand off focus before replacing selectable labels and action controls.
        // GTK can otherwise retain a removed descendant during the next layout.
        let had_focus = gtk::prelude::GtkWindowExt::focus(&self.window)
            .is_some_and(|focus| focus.is_ancestor(&self.details));
        if had_focus {
            gtk::prelude::GtkWindowExt::set_focus(&self.window, None::<&gtk::Widget>);
        }
        while let Some(child) = self.details.first_child() {
            self.details.remove(&child);
        }
        let Some(transfer) = transfer else {
            let (title, body) = if *self.detail_fingerprint.borrow() == "drop" {
                ("linux_drop_title", "linux_drop_hint")
            } else {
                ("linux_select_transfer", "linux_select_transfer_body")
            };
            self.details.append(
                &adw::StatusPage::builder()
                    .title(text(title))
                    .description(text(body))
                    .icon_name("folder-download-symbolic")
                    .vexpand(true)
                    .build(),
            );
            return;
        };
        let id = transfer.transfer_id;
        if transfer.role == InvitationDirection::Send {
            self.render_send_details(transfer, snapshot.as_ref().unwrap());
            if had_focus {
                self.details.child_focus(gtk::DirectionType::TabForward);
            }
            return;
        }
        if transfer.role == InvitationDirection::Receive
            && matches!(
                transfer.lifecycle,
                InvitationStatus::Failed | InvitationStatus::Cancelled
            )
        {
            if let Some(ticket) = transfer.ticket.clone().or_else(|| {
                self.receive_drafts
                    .borrow()
                    .get(&id)
                    .map(|d| d.ticket.clone())
            }) {
                let retry = super::widgets::icon_button("button_retry", "view-refresh-symbolic");
                let weak = Rc::downgrade(self);
                retry.connect_clicked(move |_| {
                    if let Some(app) = weak.upgrade() {
                        app.review_saved_invitation(ticket.clone());
                    }
                });
                self.details.append(&retry);
            }
        }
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
        title.add_css_class("title-1");
        self.details.append(&title);
        let state = gtk::Label::builder()
            .label(text(presentation::status_key(transfer.lifecycle)))
            .xalign(0.0)
            .build();
        state.add_css_class("dim-label");
        self.details.append(&state);
        let live = ProgressView::new();
        live.update(progress::for_transfer(&snapshot.as_ref().unwrap().events, transfer).as_ref());
        self.details.append(&live.root);
        self.detail_progress.replace(Some(live));
        let summary = adw::PreferencesGroup::new();
        summary.add(&fact(
            "linux_direction",
            &text(if transfer.role == InvitationDirection::Send {
                "linux_outgoing"
            } else {
                "linux_incoming"
            }),
        ));
        summary.add(&fact("metadata_files", &transfer.file_count.to_string()));
        summary.add(&fact(
            "metadata_size",
            &glib::format_size(transfer.total_size),
        ));
        self.details.append(&summary);
        self.append_activity(transfer);
        let artifacts = snapshot
            .as_ref()
            .unwrap()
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
        self.append_transfer_action(transfer);
        if had_focus {
            self.details.child_focus(gtk::DirectionType::TabForward);
        }
    }

    pub(super) fn append_activity(self: &Rc<Self>, transfer: &presentation::InvitationTransfer) {
        let id = transfer.transfer_id;
        let activity = adw::ActionRow::builder()
            .title(text("transfer_activity_title"))
            .subtitle(text("transfer_activity_description"))
            .activatable(true)
            .build();
        activity.add_prefix(&gtk::Image::from_icon_name("document-open-recent-symbolic"));
        activity.add_suffix(&gtk::Image::from_icon_name("go-next-symbolic"));
        let weak = Rc::downgrade(self);
        let direction = transfer.direction.clone();
        activity.connect_activated(move |_| {
            if let Some(app) = weak.upgrade() {
                app.show_activity(id, direction.clone());
            }
        });
        let activity_group = adw::PreferencesGroup::new();
        activity_group.add(&activity);
        self.details.append(&activity_group);
    }

    pub(super) fn append_transfer_action(
        self: &Rc<Self>,
        transfer: &presentation::InvitationTransfer,
    ) {
        let id = transfer.transfer_id;
        let active = presentation::is_active(transfer);
        let action = gtk::Button::with_label(&text(if active {
            if transfer.role == InvitationDirection::Send {
                "linux_stop_sharing"
            } else {
                "linux_stop_transfer"
            }
        } else {
            "linux_remove_history"
        }));
        action.add_css_class("destructive-action");
        action.set_halign(gtk::Align::Start);
        let weak = Rc::downgrade(self);
        action.connect_clicked(move |_| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            glib::spawn_future_local(async move {
                let (title, body, action) = if active {
                    (
                        "linux_cancel_title",
                        "linux_cancel_body",
                        "linux_stop_transfer",
                    )
                } else {
                    (
                        "linux_remove_title",
                        "linux_remove_body",
                        "linux_remove_history",
                    )
                };
                if !dialogs::confirm(&app.window, title, body, action).await {
                    return;
                }
                app.dispatch(
                    move |session| {
                        session.call(|core| {
                            if active {
                                core.cancel_transfer(id)
                            } else {
                                core.delete_transfer(id)
                            }
                        })
                    },
                    |app, result| {
                        if let Err(key) = result {
                            app.error(key);
                        }
                        app.refresh();
                    },
                );
            });
        });
        self.details.append(&action);
    }
}
