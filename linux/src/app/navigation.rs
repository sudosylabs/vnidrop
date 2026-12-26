use vnidrop_gnome::presentation::ReceiverStatus;

use std::rc::Rc;

use adw::prelude::*;
use gtk::glib;

use super::{
    i18n::{format, text},
    App,
};

impl App {
    pub(super) fn show_transfers(self: &Rc<Self>) {
        self.clear_review_highlight();
        // The content pane may show a device; force the transfer page to rebuild its header.
        if self.showing_devices.replace(false) {
            self.detail_fingerprint.borrow_mut().clear();
        }
        self.render();
    }

    pub(super) fn connect_navigation(self: &Rc<Self>) {
        let weak = Rc::downgrade(self);
        self.content_nav.connect_popped(move |_, page| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            if page.tag().as_deref() == Some("receive") {
                app.review_on_screen.set(false);
                app.pump_invitations();
                return;
            }
            if page.tag().as_deref() != Some("detail") {
                return;
            }
            app.selected.replace(None);
            if let Some(view) = app.devices.borrow().as_ref() {
                view.selected.replace(None);
            }
            app.showing_devices.set(false);
            app.detail_fingerprint.borrow_mut().clear();
            if !app.navigating.get() {
                app.render();
            }
        });
    }

    /// Pushes the detail page while a transfer or device is selected, and pops it otherwise.
    pub(super) fn sync_detail_page(self: &Rc<Self>) {
        let wanted = if self.showing_devices.get() {
            self.devices
                .borrow()
                .as_ref()
                .is_some_and(|view| view.selected.borrow().is_some())
        } else {
            let selected = self.selected.borrow();
            self.snapshot.borrow().as_ref().is_some_and(|snapshot| {
                snapshot
                    .transfers
                    .iter()
                    .any(|t| selected.as_ref() == Some(&(t.transfer_id, t.direction.clone())))
            })
        };
        let shown = self
            .content_nav
            .visible_page()
            .is_some_and(|page| page.tag().as_deref() == Some("detail"));
        if wanted == shown || self.navigating.replace(true) {
            return;
        }
        if wanted {
            self.content_nav.push_by_tag("detail");
        } else {
            // A transfer opened from History closes back to History, as Back would.
            let under = self
                .content_nav
                .previous_page(&self.object::<adw::NavigationPage>("detail_page"))
                .and_then(|page| page.tag());
            let back = if under.as_deref() == Some("history") {
                "history"
            } else {
                "home"
            };
            self.content_nav.pop_to_tag(back);
        }
        self.navigating.set(false);
    }

    pub(super) fn set_dropping(self: &Rc<Self>, dropping: bool) {
        if self.dropping.replace(dropping) != dropping {
            if dropping {
                self.fill_drop_devices();
            }
            self.update_home_stack();
        }
    }

    /// The drop page replaces Home while files hover; the two never render together.
    pub(super) fn update_home_stack(&self) {
        self.object::<gtk::Stack>("home_stack")
            .set_visible_child_name(if self.dropping.get() { "drop" } else { "list" });
    }

    pub(super) fn review_transfer_request(self: &Rc<Self>) {
        if self.window.visible_dialog().is_some() {
            return;
        }
        let target = self.snapshot.borrow().as_ref().and_then(|snapshot| {
            snapshot
                .requests
                .iter()
                .filter(|r| r.delivery == ReceiverStatus::Requested)
                .min_by_key(|r| (r.requested_at, &r.id))
                .map(|r| (r.transfer_id, r.id.clone()))
        });
        let Some((transfer_id, request_id)) = target else {
            return;
        };
        self.selected.replace(Some((transfer_id, "send".into())));
        self.show_transfers();
        self.reviewed_request.replace(Some(request_id.clone()));
        if let Some(button) = self.review_actions.borrow().get(&request_id) {
            self.focus_review(button);
        }
    }

    pub(super) fn review_device_request(self: &Rc<Self>) {
        if self.window.visible_dialog().is_some() {
            return;
        }
        let target = self.snapshot.borrow().as_ref().and_then(|snapshot| {
            snapshot
                .devices
                .list(glib::real_time() / 1000)
                .into_iter()
                .find(|device| {
                    device.needs_attention() && !self.device_busy.borrow().contains(&device.peer)
                })
        });
        let offer = self.snapshot.borrow().as_ref().and_then(|snapshot| {
            snapshot
                .offers
                .iter()
                .min_by_key(|o| o.received_at)
                .cloned()
        });
        let target = target.or_else(|| {
            offer.as_ref().and_then(|offer| {
                self.snapshot.borrow().as_ref().and_then(|snapshot| {
                    snapshot
                        .devices
                        .list(glib::real_time() / 1000)
                        .into_iter()
                        .find(|device| device.peer == offer.sender_endpoint_id)
                })
            })
        });
        if let Some(target) = &target {
            self.open_device(target);
        }
        if let (Some(view), Some(_)) = (self.devices.borrow().clone(), target) {
            if let Some(button) = view
                .editor
                .borrow()
                .as_ref()
                .and_then(|editor| editor.primary.borrow().clone())
                .or_else(|| {
                    offer.as_ref().and_then(|offer| {
                        view.transfers.borrow().as_ref().and_then(|panel| {
                            panel.approvals.borrow().get(&offer.transfer_id).cloned()
                        })
                    })
                })
            {
                if let Some(offer) = offer.filter(|offer| {
                    view.transfers.borrow().as_ref().is_some_and(|panel| {
                        panel.approvals.borrow().get(&offer.transfer_id) == Some(&button)
                    })
                }) {
                    self.reviewed_offer.replace(Some(offer.transfer_id));
                }
                self.focus_review(&button);
            }
        }
    }

    /// Asks about the reviewed request; dismissing leaves it pending and its inline buttons focused.
    pub(super) fn present_approval(self: &Rc<Self>) {
        if self.window.visible_dialog().is_some() {
            return;
        }
        let Some(id) = self.reviewed_request.borrow().clone() else {
            return;
        };
        if !self.review_actions.borrow().contains_key(&id) {
            return;
        }
        let (request, position, count) = {
            let snapshot = self.snapshot.borrow();
            let Some(snapshot) = snapshot.as_ref() else {
                return;
            };
            let mut pending: Vec<_> = snapshot
                .requests
                .iter()
                .filter(|r| r.delivery == ReceiverStatus::Requested)
                .collect();
            pending.sort_by_key(|r| (r.requested_at, &r.id));
            let Some(position) = pending.iter().position(|r| r.id == id) else {
                return;
            };
            ((*pending[position]).clone(), position + 1, pending.len())
        };
        let device = vnidrop_gnome::impact::receiver_name(&request);
        let alert = adw::AlertDialog::builder()
            .heading(text("linux_receive_request"))
            .body(format(
                "linux_receive_request_body",
                &[
                    ("device", &device),
                    ("transferName", &request.transfer_name),
                ],
            ))
            .build();
        let extra = gtk::Box::new(gtk::Orientation::Vertical, 8);
        let identity = gtk::Label::builder()
            .label(&request.remote_endpoint_id)
            .wrap(true)
            .wrap_mode(gtk::pango::WrapMode::WordChar)
            .justify(gtk::Justification::Center)
            .build();
        identity.add_css_class("monospace");
        identity.add_css_class("dim-label");
        extra.append(&identity);
        if count > 1 {
            let caption = gtk::Label::builder()
                .label(format(
                    "approval_request_position",
                    &[
                        ("position", &position.to_string()),
                        ("count", &count.to_string()),
                    ],
                ))
                .wrap(true)
                .build();
            caption.add_css_class("caption");
            caption.add_css_class("dim-label");
            extra.append(&caption);
        }
        alert.set_extra_child(Some(&extra));
        alert.add_responses(&[
            ("refuse", &text("button_refuse")),
            ("approve", &text("button_approve")),
        ]);
        alert.set_response_appearance("approve", adw::ResponseAppearance::Suggested);
        alert.set_default_response(Some("approve"));
        alert.set_close_response("close");
        let (weak, request_id) = (Rc::downgrade(self), request.id.clone());
        alert.connect_response(None, move |_, response| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            match response {
                "approve" | "refuse" => app.respond_to_receiver(
                    request_id.clone(),
                    device.clone(),
                    response == "approve",
                ),
                _ => {
                    let current = app.review_actions.borrow().get(&request_id).cloned();
                    if let Some(button) = current {
                        app.focus_review(&button);
                    }
                }
            }
        });
        // Presented synchronously so the Review action leaves the alert visible on return.
        super::dialogs::present(&alert, &self.window);
    }

    pub(super) fn clear_review_highlight(&self) {
        self.reviewed_request.borrow_mut().take();
        self.reviewed_offer.borrow_mut().take();
        if let Some(widget) = self.review_highlight.borrow_mut().take() {
            widget.remove_css_class("review-highlight");
        }
    }

    pub(super) fn focus_review(&self, button: &gtk::Button) {
        if let Some(widget) = self.review_highlight.borrow_mut().take() {
            widget.remove_css_class("review-highlight");
        }
        let mut parent = button.parent();
        while let Some(widget) = parent {
            if widget.has_css_class("review-target") {
                widget.add_css_class("review-highlight");
                self.review_highlight.replace(Some(widget));
                break;
            }
            parent = widget.parent();
        }
        let card = self
            .review_highlight
            .borrow()
            .as_ref()
            .map(|widget| widget.downgrade());
        let button = button.downgrade();
        let frames = std::cell::Cell::new(0);
        // Let the narrow-page transition allocate its scroll view before revealing the action.
        self.window.add_tick_callback(move |_, _| {
            frames.set(frames.get() + 1);
            if frames.get() < 2 {
                return glib::ControlFlow::Continue;
            }
            if let Some(button) = button.upgrade().filter(|b| b.is_mapped()) {
                if frames.get() == 2 {
                    button.grab_focus();
                    return glib::ControlFlow::Continue;
                }
                if let (Some(card), Some(scroll)) = (
                    card.as_ref().and_then(|card| card.upgrade()),
                    button
                        .ancestor(gtk::ScrolledWindow::static_type())
                        .and_downcast::<gtk::ScrolledWindow>(),
                ) {
                    if let Some(bounds) = card.compute_bounds(&scroll) {
                        let height = scroll.height() as f32;
                        if bounds.height() + 24.0 <= height {
                            let delta = if bounds.y() < 12.0 {
                                bounds.y() - 12.0
                            } else {
                                (bounds.y() + bounds.height() + 12.0 - height).max(0.0)
                            };
                            let adjustment = scroll.vadjustment();
                            adjustment.set_value(adjustment.value() + f64::from(delta));
                        }
                    }
                }
            }
            glib::ControlFlow::Break
        });
        self.window.queue_draw();
    }
}
