use vnidrop_gnome::presentation::{InvitationDirection, InvitationStatus, ReceiverStatus};

use std::rc::Rc;

use adw::prelude::*;
use gtk::glib;
use vnidrop_gnome::{presentation, progress};

use super::{dialogs, i18n::text, App};

impl App {
    pub(super) fn render(self: &Rc<Self>) {
        if self.reconfiguring.get() {
            return;
        }
        let guard = self.snapshot.borrow();
        let Some(snapshot) = guard.as_ref() else {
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
        self.object::<gtk::Stack>("root")
            .set_visible_child_name("main");
        self.render_home(snapshot);
        drop(guard);
        self.render_prefs_devices();
        let guard = self.snapshot.borrow();
        let Some(snapshot) = guard.as_ref() else {
            return;
        };
        self.update_home_stack();
        let devices = self
            .devices
            .borrow()
            .clone()
            .filter(|_| self.showing_devices.get());
        let device = devices
            .as_ref()
            .is_some_and(|view| view.selected.borrow().is_some());
        self.object::<gtk::Stack>("content_stack")
            .set_visible_child_name(if device { "device" } else { "transfer" });
        if let Some(devices) = devices {
            devices.render(self);
        }
        if device {
            self.object::<adw::Banner>("failure_banner")
                .set_revealed(false);
            self.object::<gtk::MenuButton>("detail_menu")
                .set_visible(false);
        } else {
            self.object::<gtk::Button>("manage_device")
                .set_visible(false);
            self.render_details();
        }
        let qr = self.qr.borrow().clone();
        if let Some(qr) = qr {
            qr.refresh(snapshot);
        }
        if let Some(bar) = self.status_progress.borrow().as_ref() {
            let selected = self.selected.borrow();
            bar.update(
                snapshot
                    .transfers
                    .iter()
                    .find(|t| selected.as_ref() == Some(&(t.transfer_id, t.direction.clone())))
                    .and_then(|t| progress::for_transfer(&snapshot.events, t))
                    .as_ref(),
            );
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
        drop(guard);
        self.sync_detail_page();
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
            let phase = progress::for_transfer(&snapshot.events, transfer).map(|p| p.label);
            serde_json::to_string(&(
                transfer,
                phase,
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
        } else {
            String::new()
        };
        if *self.detail_fingerprint.borrow() == fingerprint {
            return;
        }
        self.detail_fingerprint.replace(fingerprint);
        self.review_actions.borrow_mut().clear();
        self.status_progress.borrow_mut().take();
        self.receiver_progress.borrow_mut().clear();
        self.details.set_valign(gtk::Align::Start);
        let bottom = self.object::<gtk::Box>("detail_bottom");
        while let Some(child) = bottom.first_child() {
            bottom.remove(&child);
        }
        bottom.set_visible(false);
        self.object::<adw::NavigationPage>("detail_page")
            .set_can_pop(true);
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
        self.object::<adw::Banner>("failure_banner")
            .set_revealed(false);
        self.banner_ticket.take();
        let title = self.object::<adw::WindowTitle>("detail_title");
        title.set_title(&text(match transfer {
            Some(transfer) if transfer.role == InvitationDirection::Send => "nav_send",
            Some(_) => "nav_receive",
            None => "transfer_details_title",
        }));
        title.set_subtitle("");
        self.object::<gtk::MenuButton>("detail_menu")
            .set_visible(transfer.is_some_and(|t| !presentation::is_active(t)));
        let Some(transfer) = transfer else {
            return;
        };
        if transfer.role == InvitationDirection::Send {
            self.render_send_details(transfer, snapshot.as_ref().unwrap());
            if had_focus {
                self.details.child_focus(gtk::DirectionType::TabForward);
            }
            return;
        }
        self.render_receive_details(transfer, snapshot.as_ref().unwrap());
        if had_focus {
            self.details.child_focus(gtk::DirectionType::TabForward);
        }
    }

    /// Stop Sharing… while sharing; Remove from History once a share has ended.
    pub(super) fn append_transfer_action(
        self: &Rc<Self>,
        transfer: &presentation::InvitationTransfer,
    ) {
        let active = presentation::is_active(transfer);
        let action = adw::ButtonRow::builder()
            .title(text(if active {
                "linux_stop_sharing_ellipsis"
            } else {
                "linux_remove_history"
            }))
            .build();
        action.add_css_class("destructive-action");
        let (weak, id) = (Rc::downgrade(self), transfer.transfer_id);
        action.connect_activated(move |_| {
            if let Some(app) = weak.upgrade() {
                app.confirm_transfer_action(id);
            }
        });
        let list = super::send_details::boxed_list();
        list.append(&action);
        self.details.append(&list);
    }

    /// Cancel at the bottom of a page that is still preparing or receiving.
    pub(super) fn show_detail_cancel(self: &Rc<Self>, id: u64, role: InvitationDirection) {
        let bottom = self.object::<gtk::Box>("detail_bottom");
        let cancel = super::widgets::pill("button_cancel", false);
        let weak = Rc::downgrade(self);
        cancel.connect_clicked(move |button| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            button.set_sensitive(false);
            if role == InvitationDirection::Send && app.cancel_preparation(id) {
                return;
            }
            app.dispatch(
                move |session| session.call(|core| core.cancel_transfer(id)),
                |app, result| {
                    if let Err(key) = result {
                        app.error(key);
                    }
                    app.refresh();
                },
            );
        });
        bottom.append(&cancel);
        bottom.set_visible(true);
    }

    /// Asks before stopping a share or removing a finished transfer from history.
    pub(super) fn confirm_transfer_action(self: &Rc<Self>, id: u64) {
        let Some(transfer) = self.snapshot.borrow().as_ref().and_then(|snapshot| {
            snapshot
                .transfers
                .iter()
                .find(|t| {
                    t.transfer_id == id
                        && self
                            .selected
                            .borrow()
                            .as_ref()
                            .is_some_and(|s| s.1 == t.direction)
                })
                .cloned()
        }) else {
            return;
        };
        let (total, role) = (transfer.total_size, transfer.role);
        let active = presentation::is_active(&transfer);
        let sharing = active && role == InvitationDirection::Send;
        let impact = if sharing {
            self.snapshot
                .borrow()
                .as_ref()
                .map(|snapshot| vnidrop_gnome::impact::stop_sharing(snapshot, id, total))
                .unwrap_or_default()
        } else {
            Vec::new()
        };
        let app = self.clone();
        glib::spawn_future_local(async move {
            let (title, body, action) = if sharing {
                (
                    "linux_stop_sharing_title",
                    "linux_cancel_body",
                    "linux_stop_sharing",
                )
            } else if active {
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
            let body = if impact.is_empty() {
                text(body)
            } else {
                impact.join(" ")
            };
            if !dialogs::confirm_text(&app.window, &text(title), &body, action).await {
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
    }
}
