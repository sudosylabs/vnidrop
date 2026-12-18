use std::rc::Rc;

use adw::prelude::*;
use gtk::glib;
use vnidrop::{CoreRelayMode as Mode, CoreStorageUsage};
use vnidrop_gnome::{
    devices::{Device, DeviceAction, DeviceState},
    reconfiguration::Maintenance,
};

use super::{
    dialogs,
    i18n::{format, text},
    send_details::{boxed_list, placeholder},
    settings::{ask_name, ask_text, flat_icon},
    App,
};

/// Recommended first, local-only second, then the two that use your own servers.
const RELAY_MODES: [(Mode, &str, &str); 4] = [
    (
        Mode::Automatic,
        "linux_network_automatic",
        "linux_mode_automatic_body",
    ),
    (Mode::LocalOnly, "linux_mode_local", "linux_mode_local_body"),
    (
        Mode::CustomWithDirectFallback,
        "linux_mode_first",
        "linux_mode_first_body",
    ),
    (
        Mode::StrictCustom,
        "linux_mode_only",
        "linux_mode_only_body",
    ),
];

const RECEIVED: (f64, f64, f64) = (0.545, 0.184, 0.878);
const TRANSFER: (f64, f64, f64) = (0.788, 0.643, 0.961);
const TEMPORARY: (f64, f64, f64) = (0.725, 0.710, 0.753);

fn swatch(color: (f64, f64, f64)) -> gtk::DrawingArea {
    let dot = gtk::DrawingArea::builder()
        .content_width(10)
        .content_height(10)
        .valign(gtk::Align::Center)
        .build();
    dot.set_draw_func(move |_, cr, w, h| {
        cr.set_source_rgb(color.0, color.1, color.2);
        cr.arc(
            f64::from(w) / 2.0,
            f64::from(h) / 2.0,
            f64::from(w.min(h)) / 2.0,
            0.0,
            std::f64::consts::TAU,
        );
        let _ = cr.fill();
    });
    dot
}

/// One rounded bar split by share of the total, as the usage summary shows it.
fn usage_bar(parts: [(u64, (f64, f64, f64)); 3]) -> gtk::DrawingArea {
    let bar = gtk::DrawingArea::builder()
        .content_height(8)
        .hexpand(true)
        .build();
    bar.set_draw_func(move |area, cr, w, h| {
        let (w, h) = (f64::from(w), f64::from(h));
        let radius = h / 2.0;
        cr.new_sub_path();
        cr.arc(
            radius,
            radius,
            radius,
            0.5 * std::f64::consts::PI,
            1.5 * std::f64::consts::PI,
        );
        cr.arc(
            w - radius,
            radius,
            radius,
            1.5 * std::f64::consts::PI,
            0.5 * std::f64::consts::PI,
        );
        cr.close_path();
        cr.clip();
        let track = area.color();
        cr.set_source_rgba(
            f64::from(track.red()),
            f64::from(track.green()),
            f64::from(track.blue()),
            0.1,
        );
        let _ = cr.paint();
        let total: u64 = parts.iter().map(|(bytes, _)| bytes).sum();
        if total == 0 {
            return;
        }
        let mut x = 0.0;
        for (bytes, color) in parts {
            let width = w * bytes as f64 / total as f64;
            cr.set_source_rgb(color.0, color.1, color.2);
            cr.rectangle(x, 0.0, width, h);
            let _ = cr.fill();
            x += width + if width > 0.0 { 2.0 } else { 0.0 };
        }
    });
    bar
}

impl App {
    pub(super) fn devices_page(self: &Rc<Self>) -> adw::PreferencesPage {
        let page = adw::PreferencesPage::builder()
            .name("devices")
            .title(text("linux_devices"))
            .icon_name("phone-symbolic")
            .build();
        let content = gtk::Box::new(gtk::Orientation::Vertical, 24);
        let group = adw::PreferencesGroup::new();
        group.add(&content);
        page.add(&group);
        self.prefs_devices.replace(Some(content.downgrade()));
        self.prefs_devices_rendered.borrow_mut().clear();
        self.render_prefs_devices();
        page
    }

    /// Saved and blocked devices; rebuilt whenever the device list changes.
    pub(super) fn render_prefs_devices(self: &Rc<Self>) {
        let Some(content) = self
            .prefs_devices
            .borrow()
            .as_ref()
            .and_then(|weak| weak.upgrade())
        else {
            return;
        };
        let (devices, saved) = match self.snapshot.borrow().as_ref() {
            Some(snapshot) => (
                snapshot.devices.list(glib::real_time() / 1000),
                snapshot.devices.saved.clone(),
            ),
            None => return,
        };
        let fingerprint = std::format!("{:?}{:?}", devices, saved);
        if *self.prefs_devices_rendered.borrow() == fingerprint {
            return;
        }
        self.prefs_devices_rendered.replace(fingerprint);
        while let Some(child) = content.first_child() {
            content.remove(&child);
        }
        let saved_list = boxed_list();
        let blocked_list = boxed_list();
        for device in &devices {
            match device.state {
                DeviceState::Saved { .. } => {
                    let seen = saved
                        .iter()
                        .find(|s| s.endpoint_id == device.peer)
                        .and_then(|s| s.last_authenticated_at);
                    saved_list.append(&self.saved_device_row(device, seen));
                }
                DeviceState::Blocked => blocked_list.append(&self.blocked_device_row(device)),
                _ => {}
            }
        }
        if saved_list.first_child().is_none() {
            saved_list.append(&placeholder(
                "linux_no_saved_devices",
                "linux_no_saved_devices_body",
            ));
        }
        let has_blocked = blocked_list.first_child().is_some();
        if !has_blocked {
            blocked_list.append(&placeholder(
                "linux_no_blocked_devices",
                "linux_no_blocked_devices_body",
            ));
        }
        content.append(&titled(
            "linux_saved_devices",
            &saved_list,
            Some("linux_direct_needs_approval"),
        ));
        content.append(&titled("linux_blocked_devices_title", &blocked_list, None));
    }

    fn saved_device_row(self: &Rc<Self>, device: &Device, seen: Option<i64>) -> adw::ActionRow {
        let row = adw::ActionRow::builder()
            .title(glib::markup_escape_text(&super::devices::device_name(
                device,
            )))
            .build();
        if let Some(seen) = seen {
            row.set_subtitle(&format(
                "saved_devices_last_seen",
                &[("time", &super::sidebar::last_seen_day(seen))],
            ));
        }
        row.add_prefix(&gtk::Image::from_icon_name(device.icon_name()));
        let actions = gio_menu(&[
            ("linux_rename_ellipsis", "device.rename"),
            ("linux_forget_ellipsis", "device.forget"),
            ("linux_block_ellipsis", "device.block"),
        ]);
        let menu = gtk::MenuButton::builder()
            .icon_name("view-more-symbolic")
            .tooltip_text(text("linux_device_menu"))
            .valign(gtk::Align::Center)
            .menu_model(&actions)
            .build();
        menu.add_css_class("flat");
        row.add_suffix(&menu);
        let group = gtk::gio::SimpleActionGroup::new();
        for (name, action) in [
            ("rename", None),
            (
                "forget",
                Some((DeviceAction::Forget, "saved_devices_forget_action")),
            ),
            (
                "block",
                Some((DeviceAction::Block, "saved_devices_block_action")),
            ),
        ] {
            let entry = gtk::gio::SimpleAction::new(name, None);
            let (weak, target) = (Rc::downgrade(self), device.clone());
            entry.connect_activate(move |_, _| {
                let Some(app) = weak.upgrade() else {
                    return;
                };
                match action.clone() {
                    Some((action, key)) => {
                        super::devices::confirm_device_action(app, target.clone(), action, key)
                    }
                    None => {
                        let target = target.clone();
                        glib::spawn_future_local(async move {
                            let current = super::devices::device_name(&target);
                            if let Some(name) =
                                ask_name(&app.window, "linux_rename_device", &current).await
                            {
                                app.device_action(target, DeviceAction::Label(name));
                            }
                        });
                    }
                }
            });
            group.add_action(&entry);
        }
        row.insert_action_group("device", Some(&group));
        row
    }

    /// Blocking deletes the relationship, so the core keeps only the device ID: show that,
    /// never a fallback name that would read as a saved device.
    fn blocked_device_row(self: &Rc<Self>, device: &Device) -> adw::ActionRow {
        let row = adw::ActionRow::builder()
            .title(glib::markup_escape_text(&device.peer))
            .title_lines(1)
            .css_classes(["monospace"])
            .build();
        row.add_prefix(&gtk::Image::from_icon_name(device.icon_name()));
        let unblock = gtk::Button::builder()
            .label(text("linux_unblock_device"))
            .valign(gtk::Align::Center)
            .build();
        let (weak, target) = (Rc::downgrade(self), device.clone());
        unblock.connect_clicked(move |_| {
            if let Some(app) = weak.upgrade() {
                app.device_action(target.clone(), DeviceAction::Unblock);
            }
        });
        row.add_suffix(&unblock);
        row
    }

    pub(super) fn network_page(
        self: &Rc<Self>,
        dialog: &adw::PreferencesDialog,
    ) -> adw::PreferencesPage {
        let page = adw::PreferencesPage::builder()
            .name("network")
            .title(text("network_title"))
            .icon_name("network-wireless-symbolic")
            .build();
        let network = self.preferences.borrow().network.clone();
        let modes = adw::PreferencesGroup::builder()
            .title(text("linux_relay_servers"))
            .description(text("linux_relay_privacy"))
            .build();
        let mut first: Option<gtk::CheckButton> = None;
        let mut checks = Vec::new();
        for (mode, key, description) in RELAY_MODES {
            let check = gtk::CheckButton::builder()
                .valign(gtk::Align::Center)
                .active(network.mode == mode)
                .build();
            match &first {
                Some(first) => check.set_group(Some(first)),
                None => first = Some(check.clone()),
            }
            let row = adw::ActionRow::builder()
                .title(text(key))
                .subtitle(text(description))
                .activatable_widget(&check)
                .build();
            row.add_prefix(&check);
            modes.add(&row);
            checks.push((mode, check));
        }
        page.add(&modes);
        self.relay_checks.replace(
            checks
                .iter()
                .map(|(mode, check)| (*mode, check.downgrade()))
                .collect(),
        );
        for (mode, check) in &checks {
            let (weak, dialog, mode) = (Rc::downgrade(self), dialog.clone(), *mode);
            check.connect_toggled(move |check| {
                let Some(app) = weak.upgrade().filter(|_| check.is_active()) else {
                    return;
                };
                let current = app.preferences.borrow().network.clone();
                if current.mode == mode {
                    return;
                }
                let input = current.relay_urls.join("\n");
                match vnidrop_gnome::settings::network(mode, &input, &current.relay_urls) {
                    Ok(config) => {
                        let mut next = app.preferences.borrow().clone();
                        next.network = config;
                        app.reconfigure(next, Maintenance::None, Some(dialog.clone()));
                    }
                    Err(key) => {
                        app.sync_relay_checks();
                        dialog.add_toast(adw::Toast::new(&text(key)));
                    }
                }
            });
        }

        let servers = adw::PreferencesGroup::builder()
            .title(text("linux_your_servers"))
            .build();
        let list = boxed_list();
        for url in &network.relay_urls {
            let row = adw::ActionRow::builder()
                .title(glib::markup_escape_text(url))
                .build();
            let remove = flat_icon("user-trash-symbolic", "linux_remove_relay");
            let (weak, dialog, url) = (Rc::downgrade(self), dialog.clone(), url.clone());
            remove.connect_clicked(move |_| {
                if let Some(app) = weak.upgrade() {
                    let urls: Vec<_> = app
                        .preferences
                        .borrow()
                        .network
                        .relay_urls
                        .iter()
                        .filter(|u| **u != url)
                        .cloned()
                        .collect();
                    app.apply_relays(urls, &dialog);
                }
            });
            row.add_suffix(&remove);
            list.append(&row);
        }
        let add = gtk::ListBoxRow::builder().activatable(true).build();
        let label = gtk::Box::builder()
            .spacing(8)
            .halign(gtk::Align::Center)
            .margin_top(14)
            .margin_bottom(14)
            .build();
        label.append(&gtk::Image::from_icon_name("list-add-symbolic"));
        label.append(&gtk::Label::new(Some(&text("linux_add_relay"))));
        label.add_css_class("accent");
        add.set_child(Some(&label));
        list.append(&add);
        let (weak, dialog_add) = (Rc::downgrade(self), dialog.clone());
        list.connect_row_activated(move |_, row| {
            if row != &add {
                return;
            }
            let Some(app) = weak.upgrade() else {
                return;
            };
            let dialog = dialog_add.clone();
            glib::spawn_future_local(async move {
                if let Some(url) = ask_text(
                    &dialog,
                    "linux_add_relay",
                    "linux_relay_address",
                    "https://",
                    "linux_add",
                )
                .await
                {
                    let mut urls = app.preferences.borrow().network.relay_urls.clone();
                    urls.push(url);
                    app.apply_relays(urls, &dialog);
                }
            });
        });
        servers.add(&list);
        page.add(&servers);
        page
    }

    /// Saves your relay list; a mode that uses it restarts the connection to apply it.
    fn apply_relays(self: &Rc<Self>, urls: Vec<String>, dialog: &adw::PreferencesDialog) {
        let current = self.preferences.borrow().network.clone();
        let custom = matches!(
            current.mode,
            Mode::StrictCustom | Mode::CustomWithDirectFallback
        );
        let probe = if custom {
            current.mode
        } else {
            Mode::CustomWithDirectFallback
        };
        let checked = if urls.is_empty() && !custom {
            Ok(Vec::new())
        } else {
            vnidrop_gnome::settings::network(probe, &urls.join("\n"), &current.relay_urls)
                .map(|config| config.relay_urls)
        };
        match checked {
            Ok(relay_urls) if custom => {
                let mut next = self.preferences.borrow().clone();
                next.network.relay_urls = relay_urls;
                self.reconfigure(next, Maintenance::None, Some(dialog.clone()));
            }
            Ok(relay_urls) => {
                self.save_preferences(move |prefs| prefs.network.relay_urls = relay_urls);
                dialog.close();
            }
            Err(key) => dialog.add_toast(adw::Toast::new(&text(key))),
        }
    }

    pub(super) fn storage_page(
        self: &Rc<Self>,
        dialog: &adw::PreferencesDialog,
    ) -> adw::PreferencesPage {
        let page = adw::PreferencesPage::builder()
            .name("storage")
            .title(text("storage_title"))
            .icon_name("drive-harddisk-symbolic")
            .build();
        let usage = adw::PreferencesGroup::new();
        let rows = gtk::Box::new(gtk::Orientation::Vertical, 12);
        usage.add(&rows);
        page.add(&usage);

        let cleanup = adw::PreferencesGroup::builder()
            .title(text("linux_clean_up"))
            .build();
        let free = gtk::Button::builder()
            .label(text("linux_free_up"))
            .valign(gtk::Align::Center)
            .sensitive(false)
            .build();
        let row = adw::ActionRow::builder()
            .title(text("linux_free_up_space"))
            .subtitle(text("linux_free_up_body"))
            .build();
        row.add_suffix(&free);
        cleanup.add(&row);
        let clear = gtk::Button::builder()
            .label(text("linux_clear"))
            .valign(gtk::Align::Center)
            .sensitive(false)
            .build();
        let row = adw::ActionRow::builder()
            .title(text("linux_clear_cache"))
            .subtitle(text("linux_clear_cache_body"))
            .build();
        row.add_suffix(&clear);
        cleanup.add(&row);
        page.add(&cleanup);

        let danger = adw::PreferencesGroup::new();
        let delete = adw::ButtonRow::builder()
            .title(text("linux_delete_all_ellipsis"))
            .sensitive(false)
            .build();
        delete.add_css_class("destructive-action");
        danger.add(&delete);
        page.add(&danger);

        for (button, maintenance, title, body, verb) in [
            (
                &free,
                Maintenance::Temporary,
                "linux_free_up_space",
                "linux_temporary_cleanup_body",
                "linux_free_up",
            ),
            (
                &clear,
                Maintenance::Cache,
                "linux_clear_cache",
                "storage_clear_transfer_cache_description",
                "linux_clear",
            ),
        ] {
            let (weak, close) = (Rc::downgrade(self), dialog.clone());
            button.connect_clicked(move |_| {
                let Some(app) = weak.upgrade() else {
                    return;
                };
                close.force_close();
                glib::spawn_future_local(async move {
                    if dialogs::confirm(&app.window, title, body, verb).await {
                        let next = app.preferences.borrow().clone();
                        app.reconfigure(next, maintenance, None);
                    }
                });
            });
        }
        let (weak, rows_after) = (Rc::downgrade(self), rows.clone());
        delete.connect_activated(move |_| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            let rows = rows_after.clone();
            glib::spawn_future_local(async move {
                if !dialogs::confirm(
                    &app.window,
                    "linux_delete_all_title",
                    "storage_delete_transfers_description",
                    "linux_delete_all",
                )
                .await
                {
                    return;
                }
                app.dispatch(
                    |session| session.call(|core| core.delete_terminal_transfer_history()),
                    move |app, result| {
                        if let Err(key) = result {
                            app.error(key);
                        }
                        app.refresh();
                        app.storage_usage(&rows);
                    },
                );
            });
        });
        self.storage_controls.replace(Some((
            free.downgrade(),
            clear.downgrade(),
            delete.downgrade(),
        )));
        self.storage_usage(&rows);
        page
    }

    fn storage_usage(self: &Rc<Self>, rows: &gtk::Box) {
        if self.reconfiguring.get() || self.closing.get() || self.session.borrow().is_none() {
            return;
        }
        self.settings_reads.set(self.settings_reads.get() + 1);
        let rows = rows.clone();
        let profile = self.profile.clone();
        self.dispatch(
            move |session| {
                let (usage, artifacts) = session
                    .call(|core| Ok((core.storage_usage()?, core.list_received_artifacts()?)))?;
                let received = artifacts
                    .iter()
                    .filter_map(|artifact| std::fs::symlink_metadata(&artifact.locator).ok())
                    .filter(|metadata| metadata.is_file())
                    .map(|metadata| metadata.len())
                    .sum::<u64>();
                let temporary = vnidrop_gnome::storage::temporary_usage(&profile).unwrap_or(0);
                Ok((usage, received, temporary))
            },
            move |app, result| {
                app.settings_reads.set(app.settings_reads.get() - 1);
                let (usage, received, temporary) = match result {
                    Ok(value) => value,
                    Err(key) => {
                        app.error(key);
                        return;
                    }
                };
                let CoreStorageUsage {
                    blob_store_bytes,
                    database_bytes,
                    logs_bytes,
                    previews_bytes,
                    other_core_bytes,
                } = usage;
                let transfer = blob_store_bytes
                    + database_bytes
                    + logs_bytes
                    + previews_bytes
                    + other_core_bytes;
                while let Some(child) = rows.first_child() {
                    rows.remove(&child);
                }
                let summary = gtk::Box::new(gtk::Orientation::Vertical, 6);
                let total = gtk::Label::builder()
                    .label(glib::format_size(received + transfer + temporary))
                    .xalign(0.0)
                    .build();
                total.add_css_class("title-2");
                total.add_css_class("numeric");
                let caption = gtk::Label::builder()
                    .label(text("linux_on_this_device"))
                    .xalign(0.0)
                    .build();
                caption.add_css_class("dim-label");
                caption.add_css_class("caption-text");
                summary.append(&total);
                summary.append(&caption);
                summary.append(&usage_bar([
                    (received, RECEIVED),
                    (transfer, TRANSFER),
                    (temporary, TEMPORARY),
                ]));
                rows.append(&summary);
                let legend = boxed_list();
                for (key, bytes, color) in [
                    ("linux_received_files", received, RECEIVED),
                    ("linux_transfer_data", transfer, TRANSFER),
                    ("linux_temporary_files", temporary, TEMPORARY),
                ] {
                    let row = adw::ActionRow::builder().title(text(key)).build();
                    row.add_prefix(&swatch(color));
                    let size = gtk::Label::new(Some(&glib::format_size(bytes)));
                    size.add_css_class("dim-label");
                    size.add_css_class("numeric");
                    row.add_suffix(&size);
                    legend.append(&row);
                }
                rows.append(&legend);
                if let Some((free, clear, delete)) = app.storage_controls.borrow().as_ref() {
                    if let Some(free) = free.upgrade() {
                        free.set_sensitive(temporary > 0);
                    }
                    if let Some(clear) = clear.upgrade() {
                        clear.set_sensitive(blob_store_bytes > 0);
                    }
                    if let Some(delete) = delete.upgrade() {
                        delete.set_sensitive(app.snapshot.borrow().as_ref().is_some_and(|s| {
                            s.transfers
                                .iter()
                                .any(|t| !vnidrop_gnome::presentation::is_active(t))
                        }));
                    }
                }
            },
        );
    }
}

fn titled(title: &str, list: &gtk::ListBox, footer: Option<&str>) -> gtk::Box {
    let group = gtk::Box::new(gtk::Orientation::Vertical, 12);
    let heading = gtk::Label::builder().label(text(title)).xalign(0.0).build();
    heading.add_css_class("heading");
    group.append(&heading);
    group.append(list);
    if let Some(footer) = footer {
        let note = gtk::Label::builder()
            .label(text(footer))
            .wrap(true)
            .xalign(0.0)
            .build();
        note.add_css_class("dim-label");
        note.add_css_class("caption-text");
        group.append(&note);
    }
    group
}

fn gio_menu(items: &[(&str, &str)]) -> gtk::gio::Menu {
    let menu = gtk::gio::Menu::new();
    for (label, action) in items {
        menu.append(Some(&text(label)), Some(action));
    }
    menu
}
