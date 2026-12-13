use super::{
    dialogs,
    i18n::{format, text},
    widgets::icon_button,
    App,
};
use adw::prelude::*;
use gtk::glib;
use std::{
    cell::{Cell, RefCell},
    collections::{BTreeSet, HashMap},
    rc::Rc,
    time::Duration,
};
use vnidrop_gnome::devices::{Device, DeviceAction, DeviceState};

pub(super) struct DevicesView {
    pub root: gtk::ScrolledWindow,
    pub details: gtk::Box,
    pub device_root: gtk::ScrolledWindow,
    pub device_details: gtk::Box,
    pub blocked: Cell<bool>,
    management: RefCell<Option<(adw::Dialog, Rc<DeviceEditor>)>>,
    rendered: RefCell<String>,
    pub selected: RefCell<Option<String>>,
    pub editor: RefCell<Option<Rc<DeviceEditor>>>,
    pub transfers: RefCell<Option<Rc<super::device_transfers::DeviceTransfers>>>,
    drafts: RefCell<HashMap<String, String>>,
    remote_names: RefCell<HashMap<String, String>>,
}

pub(super) struct DeviceEditor {
    pub target: Device,
    pub primary: RefCell<Option<gtk::Button>>,
    error: gtk::Label,
    controls: gtk::Box,
}

impl App {
    pub(super) fn schedule_device_expiry(self: &Rc<Self>, deadline: Option<i64>) {
        if self.device_expiry.borrow().as_ref().map(|(time, _)| *time) == deadline {
            return;
        }
        if let Some((_, timer)) = self.device_expiry.borrow_mut().take() {
            timer.remove();
        }
        if let Some(deadline) = deadline {
            let weak = Rc::downgrade(self);
            let timer = glib::timeout_add_local_once(
                Duration::from_millis((deadline - glib::real_time() / 1000).max(1) as u64),
                move || {
                    if let Some(app) = weak.upgrade() {
                        app.device_expiry.borrow_mut().take();
                        if !app.closing.get() {
                            app.refresh();
                        }
                    }
                },
            );
            self.device_expiry.replace(Some((deadline, timer)));
        }
    }

    pub(super) fn show_devices(self: &Rc<Self>) {
        if self.window.visible_dialog().is_some() {
            return;
        }
        if self.devices.borrow().is_none() {
            let view = DevicesView::new(self);
            self.object::<gtk::Stack>("home_stack")
                .add_named(&view.root, Some("devices"));
            self.object::<gtk::Stack>("content_stack")
                .add_named(&view.device_root, Some("device"));
            self.devices.replace(Some(view));
        }
        self.clear_review_highlight();
        self.showing_devices.set(true);
        self.render();
    }

    pub(super) fn device_action(self: &Rc<Self>, target: Device, action: DeviceAction) {
        self.clear_review_highlight();
        if !self.device_busy.borrow_mut().insert(target.peer.clone()) {
            return;
        }
        let peer = target.peer.clone();
        let view = self.devices.borrow().clone();
        if let Some(view) = view {
            view.render(self);
        }
        self.dispatch(
            move |session| {
                session.call(|core| {
                    Ok(vnidrop_gnome::devices::execute(
                        core,
                        &target,
                        action,
                        glib::real_time() / 1000,
                    ))
                })?
            },
            move |app, result| {
                app.device_busy.borrow_mut().remove(&peer);
                let view = app.devices.borrow().clone();
                if let Some(view) = view {
                    let editor = view
                        .management
                        .borrow()
                        .as_ref()
                        .map(|(_, editor)| editor.clone())
                        .or_else(|| view.editor.borrow().clone());
                    if let Some(editor) = editor.filter(|editor| editor.target.peer == peer) {
                        match result {
                            Ok(()) => {
                                view.drafts.borrow_mut().remove(&peer);
                                let dialog = view
                                    .management
                                    .borrow()
                                    .as_ref()
                                    .map(|(dialog, _)| dialog.clone());
                                if let Some(dialog) = dialog {
                                    dialog.close();
                                }
                                view.editor.borrow_mut().take();
                            }
                            Err(key) => {
                                editor.error.set_label(&text(key));
                                editor.error.set_visible(true);
                            }
                        }
                    } else if let Err(key) = result {
                        app.error(key);
                    }
                    view.render(&app);
                } else if let Err(key) = result {
                    app.error(key);
                }
                app.refresh();
            },
        );
    }
}
impl DevicesView {
    fn new(app: &Rc<App>) -> Rc<Self> {
        let page = |spacing| {
            let details = gtk::Box::builder()
                .orientation(gtk::Orientation::Vertical)
                .spacing(spacing)
                .margin_top(24)
                .margin_bottom(32)
                .margin_start(12)
                .margin_end(12)
                .build();
            let clamp = adw::Clamp::builder()
                .maximum_size(640)
                .child(&details)
                .build();
            let root = gtk::ScrolledWindow::builder()
                .hscrollbar_policy(gtk::PolicyType::Never)
                .child(&clamp)
                .build();
            (root, details)
        };
        let ((root, details), (device_root, device_details)) = (page(12), page(24));
        let view = Rc::new(Self {
            root,
            details,
            device_root,
            device_details,
            blocked: Cell::new(false),
            management: RefCell::new(None),
            rendered: RefCell::new(String::new()),
            selected: RefCell::new(None),
            editor: RefCell::new(None),
            transfers: RefCell::new(None),
            drafts: RefCell::new(HashMap::new()),
            remote_names: RefCell::new(HashMap::new()),
        });
        let (weak, weak_app) = (Rc::downgrade(&view), Rc::downgrade(app));
        app.object::<gtk::Button>("manage_device")
            .connect_clicked(move |_| {
                if let (Some(view), Some(app)) = (weak.upgrade(), weak_app.upgrade()) {
                    view.show_management(&app);
                }
            });
        view
    }

    /// Devices to review, saved devices and the Blocked devices entry.
    pub(super) fn show_overview(self: &Rc<Self>, app: &Rc<App>, blocked: bool) {
        app.clear_review_highlight();
        self.selected.replace(None);
        self.blocked.set(blocked);
        app.render();
    }

    pub(super) fn show_management(self: &Rc<Self>, app: &Rc<App>) {
        if app.window.visible_dialog().is_some() {
            return;
        }
        let Some(target) = self
            .editor
            .borrow()
            .as_ref()
            .map(|editor| editor.target.clone())
        else {
            return;
        };
        if !matches!(
            target.state,
            DeviceState::Saved { .. } | DeviceState::Blocked
        ) {
            return;
        }
        let (dialog, rows, _) = dialogs::content("linux_manage_device");
        let editor = self.build_editor(app, target, &rows, true);
        let weak = Rc::downgrade(self);
        dialog.connect_closed(move |_| {
            if let Some(view) = weak.upgrade() {
                view.management.borrow_mut().take();
            }
        });
        self.management.replace(Some((dialog.clone(), editor)));
        dialog.present(Some(&app.window));
    }

    pub fn render(self: &Rc<Self>, app: &Rc<App>) {
        let mut devices = app
            .snapshot
            .borrow()
            .as_ref()
            .map(|s| s.devices.list(glib::real_time() / 1000))
            .unwrap_or_default();
        // Eligibility is consumed during pairing; keep the authenticated name while consent is pending.
        for device in &mut devices {
            if let Some(name) = &device.remote_name {
                self.remote_names
                    .borrow_mut()
                    .insert(device.peer.clone(), name.clone());
            }
            if matches!(
                device.state,
                DeviceState::Incoming { .. } | DeviceState::Outgoing { .. }
            ) && device.name.is_none()
            {
                device.remote_name = self.remote_names.borrow().get(&device.peer).cloned();
                device.name.clone_from(&device.remote_name);
            }
        }
        self.drafts.borrow_mut().retain(|peer, _| {
            devices.iter().any(|device| {
                device.peer == *peer && matches!(device.state, DeviceState::Saved { .. })
            })
        });
        self.remote_names
            .borrow_mut()
            .retain(|peer, _| devices.iter().any(|device| device.peer == *peer));
        let busy = app.device_busy.borrow().clone();
        let management = self.management.borrow().clone();
        if let Some((dialog, editor)) = management {
            if devices.iter().any(|device| device == &editor.target) {
                editor
                    .controls
                    .set_sensitive(!busy.contains(&editor.target.peer));
            } else {
                dialog.close();
            }
        }
        if self
            .selected
            .borrow()
            .as_ref()
            .is_some_and(|peer| !devices.iter().any(|d| d.peer == *peer))
        {
            self.selected.replace(None);
        }
        let selected = self.selected.borrow().clone();
        let target = devices
            .iter()
            .find(|d| Some(&d.peer) == selected.as_ref())
            .cloned();
        if let Some(target) = &target {
            let manage = app.object::<gtk::Button>("manage_device");
            let title = app.object::<adw::WindowTitle>("detail_title");
            title.set_subtitle("");
            title.set_title(&device_name(target));
            manage.set_visible(matches!(target.state, DeviceState::Blocked));
        }
        self.render_device(app, target.as_ref(), &busy);
        let offers = app
            .snapshot
            .borrow()
            .as_ref()
            .map(|s| s.offers.clone())
            .unwrap_or_default();
        let fingerprint = std::format!("{:?}", (self.blocked.get(), &devices, &busy, &offers));
        if *self.rendered.borrow() == fingerprint {
            return;
        }
        self.rendered.replace(fingerprint);
        clear(app, &self.details);
        if devices.is_empty() && offers.is_empty() {
            let empty = adw::StatusPage::builder()
                .title(text("linux_no_saved_devices"))
                .description(text("saved_devices_empty"))
                .icon_name("computer-symbolic")
                .vexpand(true)
                .build();
            empty.add_css_class("compact");
            self.details.append(&empty);
        } else if self.blocked.get() {
            let group = adw::PreferencesGroup::builder()
                .title(text("linux_blocked_devices"))
                .build();
            for device in devices
                .iter()
                .filter(|d| matches!(d.state, DeviceState::Blocked))
            {
                group.add(&self.device_row(app, device, &busy));
            }
            self.details.append(&group);
        } else {
            self.render_overview(app, &devices, &offers, &busy);
        }
    }

    fn render_device(
        self: &Rc<Self>,
        app: &Rc<App>,
        target: Option<&Device>,
        busy: &BTreeSet<String>,
    ) {
        let existing = self.editor.borrow().clone();
        if existing.is_some() && existing.as_ref().map(|editor| &editor.target) == target {
            if let Some(transfers) = self.transfers.borrow().as_ref() {
                transfers.render(app);
            }
            if let Some(editor) = existing {
                editor
                    .controls
                    .set_sensitive(!busy.contains(&editor.target.peer));
            }
            return;
        }
        if existing.is_none() && target.is_none() {
            return;
        }
        clear(app, &self.device_details);
        self.editor.borrow_mut().take();
        self.transfers.borrow_mut().take();
        let Some(target) = target else {
            return;
        };
        self.editor.replace(Some(self.build_editor(
            app,
            target.clone(),
            &self.device_details,
            false,
        )));
        let transfers = super::device_transfers::DeviceTransfers::new(target.peer.clone());
        self.device_details.append(&transfers.root);
        transfers.render(app);
        self.transfers.replace(Some(transfers));
        if !matches!(target.state, DeviceState::Saved { .. }) {
            self.device_details.append(&identity(target));
        }
    }

    fn render_overview(
        self: &Rc<Self>,
        app: &Rc<App>,
        devices: &[Device],
        offers: &[vnidrop::PendingTargetedOffer],
        busy: &BTreeSet<String>,
    ) {
        // Requests involve this device in either direction; a device from a recent transfer
        // that could be remembered is an offer, not a request.
        let review: Vec<_> = devices
            .iter()
            .filter(|d| {
                matches!(
                    d.state,
                    DeviceState::Incoming { .. } | DeviceState::Outgoing { .. }
                )
            })
            .collect();
        let recent: Vec<_> = devices
            .iter()
            .filter(|d| matches!(d.state, DeviceState::Eligible { .. }))
            .collect();
        for (title, group_devices, with_offers) in [
            ("linux_device_requests", review, true),
            ("linux_recent_devices", recent, false),
        ] {
            if group_devices.is_empty() && (!with_offers || offers.is_empty()) {
                continue;
            }
            let group = adw::PreferencesGroup::builder().title(text(title)).build();
            for device in group_devices {
                let row = self.device_row(app, device, busy);
                if matches!(device.state, DeviceState::Incoming { .. }) {
                    row.set_subtitle(&text("linux_device_wants_remember"));
                }
                for (key, action, suggested) in decisions(&device.state) {
                    let button = gtk::Button::builder()
                        .label(text(key))
                        .valign(gtk::Align::Center)
                        .build();
                    if suggested {
                        button.add_css_class("suggested-action");
                    }
                    let (weak, target) = (Rc::downgrade(app), device.clone());
                    button.connect_clicked(move |_| {
                        if let Some(app) = weak.upgrade() {
                            app.device_action(target.clone(), action.clone());
                        }
                    });
                    row.add_suffix(&button);
                }
                group.add(&row);
            }
            for offer in offers.iter().filter(|_| with_offers) {
                let sender = devices.iter().find(|d| d.peer == offer.sender_endpoint_id);
                let row = adw::ActionRow::builder()
                    .title(glib::markup_escape_text(&offer.transfer_name))
                    .subtitle(glib::markup_escape_text(&format(
                        "saved_devices_transfer_direction_incoming",
                        &[(
                            "device",
                            &sender
                                .map(device_name)
                                .unwrap_or_else(|| text("transfer_nearby_device")),
                        )],
                    )))
                    .activatable(sender.is_some())
                    .build();
                row.add_prefix(&gtk::Image::from_icon_name("go-down-symbolic"));
                row.add_suffix(&gtk::Image::from_icon_name("go-next-symbolic"));
                if let Some(sender) = sender.cloned() {
                    let (weak, weak_app) = (Rc::downgrade(self), Rc::downgrade(app));
                    row.connect_activated(move |_| {
                        if let (Some(view), Some(app)) = (weak.upgrade(), weak_app.upgrade()) {
                            view.show_device(&app, sender.clone());
                        }
                    });
                }
                group.add(&row);
            }
            self.details.append(&group);
        }
        let saved: Vec<_> = devices
            .iter()
            .filter(|d| {
                matches!(
                    d.state,
                    DeviceState::Saved { .. } | DeviceState::Unavailable
                )
            })
            .collect();
        if !saved.is_empty() {
            let group = adw::PreferencesGroup::builder()
                .title(text("linux_saved_devices"))
                .build();
            for device in saved {
                let row = self.device_row(app, device, busy);
                if matches!(device.state, DeviceState::Saved { .. }) {
                    let send = gtk::Button::builder()
                        .icon_name("document-send-symbolic")
                        .tooltip_text(text("saved_devices_send_action"))
                        .valign(gtk::Align::Center)
                        .build();
                    send.add_css_class("flat");
                    let (weak, target) = (Rc::downgrade(app), device.clone());
                    send.connect_clicked(move |_| {
                        if let Some(app) = weak.upgrade() {
                            app.compose_for_device(target.clone());
                        }
                    });
                    row.add_suffix(&send);
                    let forget = gtk::Button::builder()
                        .icon_name("user-trash-symbolic")
                        .tooltip_text(text("saved_devices_forget_action"))
                        .valign(gtk::Align::Center)
                        .build();
                    forget.add_css_class("flat");
                    let (weak, target) = (Rc::downgrade(app), device.clone());
                    forget.connect_clicked(move |_| {
                        if let Some(app) = weak.upgrade() {
                            confirm_device_action(
                                app,
                                target.clone(),
                                DeviceAction::Forget,
                                "saved_devices_forget_action",
                            );
                        }
                    });
                    row.add_suffix(&forget);
                }
                group.add(&row);
            }
            self.details.append(&group);
            let footer = gtk::Label::builder()
                .label(text("linux_saved_devices_footer"))
                .wrap(true)
                .xalign(0.0)
                .build();
            footer.add_css_class("dim-label");
            footer.add_css_class("caption-text");
            self.details.append(&footer);
        }
        let blocked = devices
            .iter()
            .filter(|d| matches!(d.state, DeviceState::Blocked))
            .count();
        if blocked != 0 {
            let row = adw::ActionRow::builder()
                .title(text("linux_blocked_devices"))
                .subtitle(format(
                    "blocked_devices_count",
                    &[("count", &blocked.to_string())],
                ))
                .activatable(true)
                .build();
            row.add_suffix(&gtk::Image::from_icon_name("go-next-symbolic"));
            let (weak, weak_app) = (Rc::downgrade(self), Rc::downgrade(app));
            row.connect_activated(move |_| {
                if let (Some(view), Some(app)) = (weak.upgrade(), weak_app.upgrade()) {
                    view.show_overview(&app, true);
                }
            });
            let group = adw::PreferencesGroup::new();
            group.add(&row);
            self.details.append(&group);
        }
    }

    fn device_row(
        self: &Rc<Self>,
        app: &Rc<App>,
        device: &Device,
        busy: &BTreeSet<String>,
    ) -> adw::ActionRow {
        let row = adw::ActionRow::builder()
            .title(glib::markup_escape_text(&device_name(device)))
            .subtitle(text(device.status_key()))
            .activatable(true)
            .build();
        row.add_prefix(&gtk::Image::from_icon_name(device.icon_name()));
        row.set_sensitive(!busy.contains(&device.peer));
        let (weak, weak_app, target) = (Rc::downgrade(self), Rc::downgrade(app), device.clone());
        row.connect_activated(move |_| {
            if let (Some(view), Some(app)) = (weak.upgrade(), weak_app.upgrade()) {
                view.show_device(&app, target.clone());
            }
        });
        row
    }

    pub(super) fn show_device(self: &Rc<Self>, app: &Rc<App>, target: Device) {
        app.clear_review_highlight();
        self.selected.replace(Some(target.peer.clone()));
        self.blocked.set(false);
        app.render();
    }

    fn build_editor(
        self: &Rc<Self>,
        app: &Rc<App>,
        target: Device,
        rows: &gtk::Box,
        management: bool,
    ) -> Rc<DeviceEditor> {
        if !management {
            let header = gtk::Box::builder()
                .orientation(gtk::Orientation::Vertical)
                .spacing(6)
                .halign(gtk::Align::Center)
                .build();
            let picture = gtk::Image::from_icon_name(target.icon_name());
            picture.set_pixel_size(40);
            picture.set_margin_top(18);
            picture.set_margin_bottom(6);
            header.append(&picture);
            let title = gtk::Label::builder()
                .label(device_name(&target))
                .wrap(true)
                .justify(gtk::Justification::Center)
                .build();
            title.add_css_class("title-2");
            header.append(&title);
            let status = gtk::Label::new(Some(&match target.state {
                DeviceState::Saved { .. } => saved_status(app, &target),
                _ => text(target.status_key()),
            }));
            status.add_css_class("dim-label");
            header.append(&status);
            rows.append(&header);
        }
        let description = match target.state {
            DeviceState::Eligible { .. } => Some(format(
                "pairing_request_body",
                &[("device", &device_name(&target))],
            )),
            DeviceState::Incoming { .. } => Some(text("pairing_allow_body")),
            DeviceState::Blocked => Some(text("linux_unblock_description")),
            _ if management => Some(text(target.status_key())),
            _ => None,
        };
        if let Some(description) = description {
            let label = gtk::Label::builder().label(description).wrap(true).build();
            if management {
                label.set_xalign(0.0);
            } else {
                label.set_justify(gtk::Justification::Center);
            }
            rows.append(&label);
        }
        if management {
            rows.append(&identity(&target));
        }
        let error = gtk::Label::builder()
            .wrap(true)
            .xalign(0.0)
            .visible(false)
            .build();
        error.add_css_class("error");
        rows.append(&error);
        let controls = gtk::Box::new(gtk::Orientation::Vertical, 12);
        controls.add_css_class("review-target");
        controls.add_css_class("device-decision");
        rows.append(&controls);
        let buttons = gtk::Box::builder()
            .orientation(if management {
                gtk::Orientation::Vertical
            } else {
                gtk::Orientation::Horizontal
            })
            .spacing(12)
            .halign(if management {
                gtk::Align::Fill
            } else {
                gtk::Align::Center
            })
            .build();
        let editor = Rc::new(DeviceEditor {
            primary: RefCell::new(None),
            target: target.clone(),
            error,
            controls,
        });
        let mut actions: Vec<(&str, Option<&str>, DeviceAction)> = Vec::new();
        match target.state {
            DeviceState::Eligible { .. } | DeviceState::Incoming { .. } => {
                for (key, action, _) in decisions(&target.state) {
                    actions.push((key, None, action));
                }
            }
            DeviceState::Outgoing { .. } => {}
            DeviceState::Blocked if management => actions.push((
                "linux_unblock_device",
                Some("changes-allow-symbolic"),
                DeviceAction::Unblock,
            )),
            DeviceState::Saved { .. } if management => {
                let label = adw::EntryRow::builder()
                    .title(text("saved_devices_label_title"))
                    .text(
                        self.drafts
                            .borrow()
                            .get(&target.peer)
                            .cloned()
                            .or_else(|| target.label.clone())
                            .as_deref()
                            .unwrap_or(""),
                    )
                    .build();
                let weak = Rc::downgrade(self);
                let peer = target.peer.clone();
                label.connect_changed(move |entry| {
                    if let Some(view) = weak.upgrade() {
                        view.drafts
                            .borrow_mut()
                            .insert(peer.clone(), entry.text().to_string());
                    }
                });
                let group = adw::PreferencesGroup::new();
                group.add(&label);
                editor.controls.append(&group);
                let save = icon_button("saved_devices_label_save", "document-save-symbolic");
                let (weak_app, target) = (Rc::downgrade(app), target.clone());
                save.connect_clicked(move |_| {
                    if let Some(app) = weak_app.upgrade() {
                        app.device_action(
                            target.clone(),
                            DeviceAction::Label(label.text().to_string()),
                        );
                    }
                });
                save.add_css_class("suggested-action");
                editor.controls.append(&save);
                actions.push((
                    "saved_devices_label_clear",
                    Some("edit-clear-symbolic"),
                    DeviceAction::Label(String::new()),
                ));
                actions.push((
                    "saved_devices_forget_action",
                    Some("edit-delete-symbolic"),
                    DeviceAction::Forget,
                ));
                actions.push((
                    "saved_devices_block_action",
                    Some("action-unavailable-symbolic"),
                    DeviceAction::Block,
                ));
            }
            DeviceState::Saved { .. } => {
                let send = gtk::Button::with_label(&text("linux_send_files_ellipsis"));
                send.add_css_class("suggested-action");
                send.add_css_class("pill");
                let (weak, target) = (Rc::downgrade(app), target.clone());
                send.connect_clicked(move |_| {
                    if let Some(app) = weak.upgrade() {
                        app.compose_for_device(target.clone());
                    }
                });
                buttons.append(&send);
            }
            DeviceState::Blocked | DeviceState::Unavailable => {}
        }
        for (key, icon, action) in actions {
            let button = match icon {
                Some(icon) => icon_button(key, icon),
                None => gtk::Button::with_label(&text(key)),
            };
            if !management {
                button.add_css_class("pill");
            }
            let destructive = matches!(action, DeviceAction::Forget | DeviceAction::Block);
            if matches!(action, DeviceAction::Remember | DeviceAction::Accept) {
                button.add_css_class("suggested-action");
                editor.primary.replace(Some(button.clone()));
            }
            if matches!(&action, DeviceAction::Label(label) if label.is_empty())
                && target.label.is_none()
            {
                button.set_sensitive(false);
            }
            if destructive {
                button.add_css_class("destructive-action");
            }
            let (weak_app, weak_editor, target) =
                (Rc::downgrade(app), Rc::downgrade(&editor), target.clone());
            button.connect_clicked(move |_| {
                let (Some(app), Some(_editor)) = (weak_app.upgrade(), weak_editor.upgrade()) else {
                    return;
                };
                let (target, action) = (target.clone(), action.clone());
                if destructive {
                    confirm_device_action(app, target, action, key);
                } else {
                    app.device_action(target, action);
                }
            });
            buttons.append(&button);
        }
        editor.controls.append(&buttons);
        editor
            .controls
            .set_sensitive(!app.device_busy.borrow().contains(&target.peer));
        if !management && matches!(target.state, DeviceState::Saved { .. }) {
            saved_groups(app, &target, rows);
        }
        editor
    }
}

/// Decline first, then the suggested decision, as both the overview and device page show them.
fn decisions(state: &DeviceState) -> Vec<(&'static str, DeviceAction, bool)> {
    match state {
        DeviceState::Eligible { .. } => vec![
            ("linux_not_now", DeviceAction::Decline, false),
            ("pairing_accept", DeviceAction::Remember, true),
        ],
        DeviceState::Incoming { .. } => vec![
            ("saved_devices_decline_action", DeviceAction::Decline, false),
            ("pairing_accept", DeviceAction::Accept, true),
        ],
        DeviceState::Outgoing { .. }
        | DeviceState::Saved { .. }
        | DeviceState::Blocked
        | DeviceState::Unavailable => Vec::new(),
    }
}

fn platform_name(platform: vnidrop::DevicePlatform) -> Option<&'static str> {
    match platform {
        vnidrop::DevicePlatform::Android => Some("Android"),
        vnidrop::DevicePlatform::Ios => Some("iOS"),
        vnidrop::DevicePlatform::Macos => Some("macOS"),
        vnidrop::DevicePlatform::Linux => Some("Linux"),
        vnidrop::DevicePlatform::Windows => Some("Windows"),
        vnidrop::DevicePlatform::Unknown => None,
    }
}

/// “Android · Last seen today” under a saved device's name.
fn saved_status(app: &App, target: &Device) -> String {
    let seen = app.snapshot.borrow().as_ref().and_then(|snapshot| {
        snapshot
            .devices
            .saved
            .iter()
            .find(|s| s.endpoint_id == target.peer)
            .and_then(|s| s.last_authenticated_at)
    });
    let seen = seen.map(|seen| {
        format(
            "saved_devices_last_seen",
            &[("time", &super::sidebar::last_seen_day(seen))],
        )
    });
    match (platform_name(target.platform), seen) {
        (Some(platform), Some(seen)) => format(
            "format_separated_pair",
            &[("first", platform), ("second", &seen)],
        ),
        (Some(only), None) => only.to_owned(),
        (None, Some(only)) => only,
        (None, None) => text(target.status_key()),
    }
}

/// Name and Device ID, then Block Device and Forget Device, below a saved device's header.
fn saved_groups(app: &Rc<App>, target: &Device, rows: &gtk::Box) {
    let facts = super::send_details::boxed_list();
    facts.set_margin_top(12);
    let name = adw::ActionRow::builder()
        .title(text("linux_name"))
        .subtitle(glib::markup_escape_text(&device_name(target)))
        .build();
    let rename = super::settings::flat_icon("document-edit-symbolic", "linux_rename_device");
    let (weak, renamed) = (Rc::downgrade(app), target.clone());
    rename.connect_clicked(move |_| {
        let Some(app) = weak.upgrade() else {
            return;
        };
        let target = renamed.clone();
        glib::spawn_future_local(async move {
            let current = device_name(&target);
            if let Some(name) =
                super::settings::ask_name(&app.window, "linux_rename_device", &current).await
            {
                app.device_action(target, DeviceAction::Label(name));
            }
        });
    });
    name.add_suffix(&rename);
    facts.append(&name);
    let id = adw::ActionRow::builder()
        .title(text("device_id_label"))
        .subtitle(&target.peer)
        .subtitle_lines(0)
        .build();
    id.add_css_class("device-id");
    let copy = super::settings::flat_icon("edit-copy-symbolic", "linux_copy_device_id");
    let (weak, peer) = (Rc::downgrade(app), target.peer.clone());
    copy.connect_clicked(move |button| {
        button.clipboard().set_text(&peer);
        if let Some(app) = weak.upgrade() {
            app.toasts
                .add_toast(adw::Toast::new(&text("linux_device_id_copied")));
        }
    });
    id.add_suffix(&copy);
    facts.append(&id);
    rows.append(&facts);

    let actions = super::send_details::boxed_list();
    for (key, action, confirm, destructive) in [
        (
            "ios_block_device",
            DeviceAction::Block,
            "saved_devices_block_action",
            false,
        ),
        (
            "ios_forget_device",
            DeviceAction::Forget,
            "saved_devices_forget_action",
            true,
        ),
    ] {
        let row = adw::ButtonRow::builder().title(text(key)).build();
        if destructive {
            row.add_css_class("destructive-action");
        }
        let (weak, target) = (Rc::downgrade(app), target.clone());
        row.connect_activated(move |_| {
            if let Some(app) = weak.upgrade() {
                confirm_device_action(app, target.clone(), action.clone(), confirm);
            }
        });
        actions.append(&row);
    }
    rows.append(&actions);
}

fn identity(target: &Device) -> adw::PreferencesGroup {
    let group = adw::PreferencesGroup::builder()
        .title(text("linux_device_identity"))
        .build();
    // The page title already shows the name; repeat it only when a local label hides it.
    if let (Some(name), Some(_)) = (&target.remote_name, &target.label) {
        group.add(&dialogs::fact("linux_original_name", name));
    }
    let row = dialogs::fact("device_id_label", &target.peer);
    row.set_subtitle_lines(0);
    row.add_css_class("device-id");
    let copy = gtk::Button::builder()
        .label(text("button_copy"))
        .valign(gtk::Align::Center)
        .build();
    copy.add_css_class("flat");
    let peer = target.peer.clone();
    copy.connect_clicked(move |button| button.clipboard().set_text(&peer));
    row.add_suffix(&copy);
    group.add(&row);
    group
}

pub(super) fn device_name(device: &Device) -> String {
    device
        .name
        .clone()
        .unwrap_or_else(|| text("saved_devices_unnamed"))
}

fn clear(app: &App, container: &gtk::Box) {
    if gtk::prelude::RootExt::focus(&app.window).is_some_and(|focus| focus.is_ancestor(container)) {
        gtk::prelude::GtkWindowExt::set_focus(&app.window, None::<&gtk::Widget>);
    }
    while let Some(child) = container.first_child() {
        container.remove(&child);
    }
}

/// Forget and Block ask first; the management dialog closes so the alert is not stacked on it.
pub(super) fn confirm_device_action(
    app: Rc<App>,
    target: Device,
    action: DeviceAction,
    key: &'static str,
) {
    glib::spawn_future_local(async move {
        let dialog = app.devices.borrow().as_ref().and_then(|view| {
            view.management
                .borrow()
                .as_ref()
                .map(|(dialog, _)| dialog.clone())
        });
        if let Some(dialog) = dialog {
            dialog.force_close();
        }
        let device = device_name(&target);
        let (heading, body) = match action {
            DeviceAction::Forget => (
                text("saved_devices_forget_confirm_title"),
                format("saved_devices_forget_confirm_body", &[("device", &device)]),
            ),
            DeviceAction::Block => (
                format("linux_block_device_title", &[("device", &device)]),
                text("linux_block_device_body"),
            ),
            _ => unreachable!(),
        };
        let alert = adw::AlertDialog::builder()
            .heading(heading)
            .body(body)
            .build();
        alert.add_responses(&[("cancel", &text("button_cancel")), ("confirm", &text(key))]);
        alert.set_close_response("cancel");
        alert.set_default_response(Some("cancel"));
        alert.set_response_appearance("confirm", adw::ResponseAppearance::Destructive);
        if alert.choose_future(Some(&app.window)).await == "confirm" {
            app.device_action(target, action);
        }
    });
}
