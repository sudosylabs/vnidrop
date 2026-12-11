use super::{
    dialogs::{self, fact},
    i18n::{format, text},
    widgets::icon_button,
    App,
};
use adw::prelude::*;
use gtk::{gio, glib};
use std::{rc::Rc, sync::Arc, time::Duration};
use vnidrop::{CoreRelayMode as Mode, CoreStorageUsage};
use vnidrop_gnome::reconfiguration::Maintenance;
use vnidrop_gnome::{preferences::Preferences, presentation, receiving, session::Session};

impl App {
    pub(super) fn attach_session(self: &Rc<Self>, session: Arc<Session>) {
        let changes = session.changes();
        self.session.replace(Some(session.clone()));
        self.refreshing.set(false);
        self.refresh_again.set(false);
        self.force_refresh_again.set(false);
        self.set_ready(true);
        self.refresh();
        let weak = Rc::downgrade(self);
        glib::spawn_future_local(async move {
            while changes.recv().await.is_ok() {
                glib::timeout_future(Duration::from_millis(120)).await;
                let Some(app) = weak.upgrade() else {
                    break;
                };
                if app.closing.get()
                    || !app
                        .session
                        .borrow()
                        .as_ref()
                        .is_some_and(|current| Arc::ptr_eq(current, &session))
                {
                    break;
                }
                app.refresh_snapshot(false);
            }
        });
    }

    fn reconfigure(
        self: &Rc<Self>,
        next: Preferences,
        maintenance: Maintenance,
        relay_dialog: Option<adw::PreferencesDialog>,
    ) {
        let notify_failure = |key| {
            if let Some(dialog) = &relay_dialog {
                dialog.add_toast(adw::Toast::new(&text(key)));
            } else {
                self.error(key);
            }
        };
        if self.reconfiguring.get()
            || self.saving_preferences.get()
            || self.busy.get() > usize::from(self.refreshing.get()) + self.settings_reads.get()
        {
            notify_failure("relay_apply_active_transfers");
            return;
        }
        if self
            .snapshot
            .borrow()
            .as_ref()
            .is_some_and(|s| s.has_obligations())
        {
            notify_failure("relay_apply_active_transfers");
            return;
        }
        if self.session.borrow().is_none() {
            notify_failure("error_starting_up");
            return;
        }
        if let Some(dialog) = &relay_dialog {
            dialog.set_can_close(false);
            dialog.set_sensitive(false);
        }
        self.reconfiguring.set(true);
        self.set_ready(false);
        self.object::<gtk::Stack>("root")
            .set_visible_child_name("startup");
        self.show_progress(&text(match maintenance {
            Maintenance::None => "relay_applying",
            Maintenance::Cache => "storage_clearing_transfer_cache",
            Maintenance::Temporary => "storage_cleaning",
        }));
        let app = self.clone();
        let hold = self.application.hold();
        glib::spawn_future_local(async move {
            while app.busy.get() != 0 {
                glib::timeout_future(Duration::from_millis(20)).await;
            }
            let session = app.session.borrow_mut().take();
            let mut failure = Some("error_starting_up");
            if let Some(session) = session {
                let (profile, previous) = (app.profile.clone(), app.preferences.borrow().clone());
                let result = gio::spawn_blocking(move || {
                    vnidrop_gnome::reconfiguration::apply(
                        session,
                        &profile,
                        previous,
                        next,
                        maintenance,
                    )
                })
                .await;
                app.reconfiguring.set(false);
                match result {
                    Ok(result) => {
                        failure = result.error;
                        app.preferences.replace(result.preferences);
                        if let Some(session) = result.session {
                            app.attach_session(session);
                        } else {
                            app.snapshot.borrow_mut().take();
                            app.startup_error("relay_restore_failed");
                        }
                    }
                    Err(_) => {
                        failure = Some("relay_restore_failed");
                        app.startup_error("relay_restore_failed");
                    }
                }
            }
            app.reconfiguring.set(false);
            app.window.set_sensitive(true);
            if let Some(dialog) = &relay_dialog {
                dialog.set_sensitive(true);
                dialog.set_can_close(true);
                if let Some(key) = failure {
                    dialog.add_toast(adw::Toast::new(&text(key)));
                } else {
                    dialog.close();
                }
            }
            if failure.is_none() || relay_dialog.is_none() {
                app.error(failure.unwrap_or(match maintenance {
                    Maintenance::Cache => "storage_transfer_cache_cleared",
                    Maintenance::Temporary => "linux_storage_cleaned",
                    Maintenance::None => "relay_settings_applied",
                }));
            }
            app.pump_invitations();
            drop(hold);
        });
    }

    pub(super) fn show_preferences(self: &Rc<Self>) {
        if self.saving_preferences.get() {
            self.error("progress_working");
            return;
        }
        if self.window.visible_dialog().is_some() {
            return;
        }
        let dialog = adw::PreferencesDialog::builder()
            .title(text("preferences_title"))
            .build();
        let page = adw::PreferencesPage::builder()
            .name("general")
            .title(text("settings_general"))
            .icon_name("preferences-system-symbolic")
            .build();
        let preferences = self.preferences.borrow().clone();
        let appearance = adw::PreferencesGroup::builder()
            .title(text("appearance_title"))
            .build();
        let theme = adw::ToggleGroup::builder()
            .valign(gtk::Align::Center)
            .build();
        for (name, key) in [
            ("System", "linux_system"),
            ("Light", "linux_light"),
            ("Dark", "linux_dark"),
        ] {
            theme.add(adw::Toggle::builder().name(name).label(text(key)).build());
        }
        theme.set_active_name(Some(match preferences.theme.as_str() {
            "Light" => "Light",
            "Dark" => "Dark",
            _ => "System",
        }));
        let style = adw::ActionRow::builder().title(text("linux_style")).build();
        style.add_suffix(&theme);
        appearance.add(&style);
        let weak = Rc::downgrade(self);
        theme.connect_active_name_notify(move |group| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            let theme = match group.active_name().as_deref() {
                Some("Light") => "Light",
                Some("Dark") => "Dark",
                _ => "System",
            };
            app.application
                .style_manager()
                .set_color_scheme(match theme {
                    "Light" => adw::ColorScheme::ForceLight,
                    "Dark" => adw::ColorScheme::ForceDark,
                    _ => adw::ColorScheme::Default,
                });
            app.save_preferences(move |prefs| prefs.theme = theme.into());
        });
        page.add(&appearance);
        // Each General setting saves as soon as it changes, as the style switch does.
        let identity = adw::PreferencesGroup::builder()
            .title(text("linux_this_device"))
            .description(text("settings_display_name_description"))
            .build();
        let username = adw::EntryRow::builder()
            .title(text("linux_device_name"))
            .text(&preferences.username)
            .show_apply_button(true)
            .build();
        identity.add(&username);
        page.add(&identity);
        let weak = Rc::downgrade(self);
        username.connect_apply(move |entry| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            let name = entry.text().trim().to_owned();
            if name.is_empty() {
                entry.set_text(&app.preferences.borrow().username);
                app.error("error_invalid_input");
                return;
            }
            app.save_preferences(move |prefs| prefs.username = name);
        });
        let received = adw::PreferencesGroup::builder()
            .title(text("linux_received_files"))
            .build();
        let folder = fact(
            "linux_save_to",
            &receiving::display_folder(&preferences.receive_directory, &glib::home_dir()),
        );
        let choose = gtk::Button::builder()
            .label(text("button_choose_ellipsis"))
            .valign(gtk::Align::Center)
            .build();
        let reset = gtk::Button::builder()
            .icon_name("edit-undo-symbolic")
            .tooltip_text(text("linux_reset_receive_folder"))
            .valign(gtk::Align::Center)
            .visible(preferences.receive_directory != dialogs::downloads_folder())
            .build();
        reset.add_css_class("flat");
        folder.add_suffix(&reset);
        folder.add_suffix(&choose);
        received.add(&folder);
        page.add(&received);
        let save_folder = {
            let (weak, row, reset) = (Rc::downgrade(self), folder.clone(), reset.clone());
            Rc::new(move |path: std::path::PathBuf| {
                let Some(app) = weak.upgrade() else {
                    return;
                };
                let (row, reset) = (row.clone(), reset.clone());
                glib::spawn_future_local(async move {
                    let probe = path.clone();
                    let result = gio::spawn_blocking(move || {
                        vnidrop_gnome::settings::validate_folder(&probe)
                    })
                    .await
                    .unwrap_or(Err("error_filesystem"));
                    if let Err(key) = result {
                        app.error(key);
                        return;
                    }
                    row.set_subtitle(&glib::markup_escape_text(&receiving::display_folder(
                        &path,
                        &glib::home_dir(),
                    )));
                    reset.set_visible(path != dialogs::downloads_folder());
                    app.save_preferences(move |prefs| prefs.receive_directory = path);
                });
            })
        };
        let (weak, save) = (Rc::downgrade(self), save_folder.clone());
        choose.connect_clicked(move |_| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            let save = save.clone();
            glib::spawn_future_local(async move {
                if let Some(folder) = app.choose_folder().await {
                    save(folder);
                }
            });
        });
        reset.connect_clicked(move |_| save_folder(dialogs::downloads_folder()));
        let alerts = adw::PreferencesGroup::builder()
            .title(text("notifications_title"))
            .build();
        let notifications = adw::SwitchRow::builder()
            .title(text("linux_notifications_scope"))
            .subtitle(text("linux_notifications_service"))
            .active(preferences.notifications)
            .build();
        alerts.add(&notifications);
        page.add(&alerts);
        let weak = Rc::downgrade(self);
        notifications.connect_active_notify(move |row| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            let (enabled, row) = (row.is_active(), row.clone());
            glib::spawn_future_local(async move {
                if enabled && !super::notifications::available().await {
                    app.error("notifications_unsupported");
                    row.set_active(false);
                    return;
                }
                app.save_preferences(move |prefs| prefs.notifications = enabled);
            });
        });
        dialog.add(&page);

        let page = adw::PreferencesPage::builder()
            .name("network")
            .title(text("network_title"))
            .icon_name("network-workgroup-symbolic")
            .build();
        let network = adw::PreferencesGroup::builder()
            .title(text("relay_policy_title"))
            .description(text("relay_apply_restart_description"))
            .build();
        let mut modes = Vec::new();
        let mut first: Option<gtk::CheckButton> = None;
        for (mode, key, description) in RELAY_MODES {
            let check = gtk::CheckButton::builder()
                .valign(gtk::Align::Center)
                .active(preferences.network.mode == mode)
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
            network.add(&row);
            modes.push((mode, check));
        }
        page.add(&network);
        let relays = adw::PreferencesGroup::builder()
            .title(text("relay_custom_urls_label"))
            .description(text("relay_custom_urls_help"))
            .build();
        let urls = gtk::TextView::builder()
            .wrap_mode(gtk::WrapMode::WordChar)
            .top_margin(12)
            .bottom_margin(12)
            .left_margin(12)
            .right_margin(12)
            .height_request(90)
            .build();
        urls.buffer()
            .set_text(&preferences.network.relay_urls.join("\n"));
        urls.update_property(&[gtk::accessible::Property::Label(&text(
            "relay_custom_urls_label",
        ))]);
        let scroll = gtk::ScrolledWindow::builder()
            .child(&urls)
            .min_content_height(90)
            .max_content_height(160)
            .propagate_natural_height(true)
            .hscrollbar_policy(gtk::PolicyType::Never)
            .build();
        scroll.add_css_class("card");
        scroll.set_overflow(gtk::Overflow::Hidden);
        urls.set_accepts_tab(false);
        relays.add(&scroll);
        let strict = gtk::Label::builder()
            .label(text("relay_strict_warning"))
            .wrap(true)
            .xalign(0.0)
            .margin_top(12)
            .build();
        strict.add_css_class("caption");
        strict.add_css_class("dim-label");
        relays.add(&strict);
        page.add(&relays);
        let privacy = adw::PreferencesGroup::builder()
            .description(text("relay_privacy_description"))
            .build();
        let identity = fact("network_this_device_id", "");
        identity.set_subtitle_lines(0);
        identity.add_css_class("device-id");
        let copy = gtk::Button::builder()
            .label(text("button_copy"))
            .valign(gtk::Align::Center)
            .sensitive(false)
            .build();
        copy.add_css_class("flat");
        identity.add_suffix(&copy);
        privacy.add(&identity);
        page.add(&privacy);
        let (row, button) = (identity.clone(), copy.clone());
        self.settings_reads.set(self.settings_reads.get() + 1);
        self.dispatch(
            |session| session.call(|core| Ok(core.status().endpoint_id)),
            move |app, result| {
                app.settings_reads.set(app.settings_reads.get() - 1);
                if let Ok(id) = result {
                    row.set_subtitle(&vnidrop_gnome::devices::grouped_id(&id));
                    button.set_sensitive(true);
                    button.connect_clicked(move |button| button.clipboard().set_text(&id));
                }
            },
        );
        let modes = Rc::new(modes);
        let selected = {
            let modes = modes.clone();
            move || {
                modes
                    .iter()
                    .find(|(_, check)| check.is_active())
                    .map(|(mode, _)| *mode)
                    .unwrap_or(Mode::Automatic)
            }
        };
        let apply = icon_button("relay_apply", "network-transmit-receive-symbolic");
        // Apply restarts the connection, so it is offered only for an actual change.
        let update_mode = {
            let (relays, selected, apply, urls) = (
                relays.clone(),
                selected.clone(),
                apply.clone(),
                urls.clone(),
            );
            let saved = preferences.network.clone();
            move || {
                let mode = selected();
                let custom = matches!(mode, Mode::StrictCustom | Mode::CustomWithDirectFallback);
                relays.set_visible(custom);
                strict.set_visible(mode == Mode::StrictCustom);
                let buffer = urls.buffer();
                let input = buffer.text(&buffer.start_iter(), &buffer.end_iter(), false);
                let entered: Vec<_> = input
                    .lines()
                    .map(str::trim)
                    .filter(|line| !line.is_empty())
                    .collect();
                apply.set_sensitive(mode != saved.mode || (custom && entered != saved.relay_urls));
            }
        };
        update_mode();
        for (_, check) in modes.iter() {
            let update_mode = update_mode.clone();
            check.connect_active_notify(move |_| update_mode());
        }
        let changed = update_mode.clone();
        urls.buffer().connect_changed(move |_| changed());
        apply.add_css_class("suggested-action");
        apply.add_css_class("pill");
        apply.set_halign(gtk::Align::Center);
        let blocked = gtk::Label::builder()
            .wrap(true)
            .justify(gtk::Justification::Center)
            .margin_top(8)
            .build();
        blocked.add_css_class("caption");
        blocked.add_css_class("dim-label");
        let active = self
            .snapshot
            .borrow()
            .as_ref()
            .map(|s| {
                s.transfers
                    .iter()
                    .filter(|t| presentation::is_active(t))
                    .count()
            })
            .unwrap_or(0);
        blocked.set_label(&format(
            "relay_apply_blocked_count",
            &[("count", &active.to_string())],
        ));
        blocked.set_visible(active != 0);
        let apply_group = adw::PreferencesGroup::new();
        apply_group.add(&apply);
        apply_group.add(&blocked);
        page.add(&apply_group);
        let (weak, close) = (Rc::downgrade(self), dialog.clone());
        apply.connect_clicked(move |_| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            let mut next = app.preferences.borrow().clone();
            let buffer = urls.buffer();
            let input = buffer.text(&buffer.start_iter(), &buffer.end_iter(), false);
            match vnidrop_gnome::settings::network(selected(), &input, &next.network.relay_urls) {
                Ok(config) => {
                    next.network = config;
                    app.reconfigure(next, Maintenance::None, Some(close.clone()));
                }
                Err(key) => close.add_toast(adw::Toast::new(&text(key))),
            }
        });
        dialog.add(&page);

        let page = adw::PreferencesPage::builder()
            .name("storage")
            .title(text("storage_title"))
            .icon_name("drive-harddisk-symbolic")
            .build();
        let storage = adw::PreferencesGroup::builder()
            .title(text("storage_title"))
            .description(text("storage_footer"))
            .build();
        let usage = gtk::Box::new(gtk::Orientation::Vertical, 0);
        storage.add(&usage);
        let refresh = gtk::Button::builder()
            .icon_name("view-refresh-symbolic")
            .tooltip_text(text("storage_refresh"))
            .valign(gtk::Align::Center)
            .build();
        refresh.add_css_class("flat");
        storage.set_header_suffix(Some(&refresh));
        page.add(&storage);
        let cleanup_group = adw::PreferencesGroup::builder()
            .title(text("linux_clean_up"))
            .build();
        let (weak, rows) = (Rc::downgrade(self), usage.clone());
        refresh.connect_clicked(move |_| {
            if let Some(app) = weak.upgrade() {
                app.storage_usage(&rows);
            }
        });
        self.storage_usage(&usage);
        let cleanup = gtk::Button::builder()
            .label(text("linux_clean_up"))
            .valign(gtk::Align::Center)
            .build();
        let row = adw::ActionRow::builder()
            .title(text("storage_temporary"))
            .subtitle(text("linux_temporary_cleanup_body"))
            .build();
        row.add_suffix(&cleanup);
        cleanup_group.add(&row);
        let clear = gtk::Button::builder()
            .icon_name("user-trash-symbolic")
            .tooltip_text(text("storage_clear_transfer_cache"))
            .valign(gtk::Align::Center)
            .build();
        clear.add_css_class("destructive-action");
        let row = adw::ActionRow::builder()
            .title(text("storage_clear_transfer_cache"))
            .subtitle(text("storage_transfer_data_description"))
            .build();
        row.add_suffix(&clear);
        cleanup_group.add(&row);
        let (weak, close) = (Rc::downgrade(self), dialog.clone());
        clear.connect_clicked(move |_| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            close.force_close();
            glib::spawn_future_local(async move {
                if dialogs::confirm(
                    &app.window,
                    "storage_clear_transfer_cache",
                    "storage_clear_transfer_cache_description",
                    "storage_clear_transfer_cache",
                )
                .await
                {
                    let next = app.preferences.borrow().clone();
                    app.reconfigure(next, Maintenance::Cache, None);
                }
            });
        });
        let (weak, close) = (Rc::downgrade(self), dialog.clone());
        cleanup.connect_clicked(move |_| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            close.force_close();
            glib::spawn_future_local(async move {
                if dialogs::confirm(
                    &app.window,
                    "storage_free_up_space",
                    "linux_temporary_cleanup_body",
                    "storage_free_up_space",
                )
                .await
                {
                    let next = app.preferences.borrow().clone();
                    app.reconfigure(next, Maintenance::Temporary, None);
                }
            });
        });
        page.add(&cleanup_group);
        dialog.add(&page);
        dialog.present(Some(&self.window));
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
                let temporary = vnidrop_gnome::storage::temporary_usage(&profile);
                Ok((usage, received, temporary))
            },
            move |app, result| {
                app.settings_reads.set(app.settings_reads.get() - 1);
                while let Some(child) = rows.first_child() {
                    rows.remove(&child);
                }
                match result {
                    Ok((
                        CoreStorageUsage {
                            blob_store_bytes,
                            database_bytes,
                            logs_bytes,
                            previews_bytes,
                            other_core_bytes,
                        },
                        received,
                        temporary,
                    )) => {
                        let group = adw::PreferencesGroup::new();
                        for (key, bytes) in [
                            ("storage_received_files", received),
                            ("storage_transfer_data", blob_store_bytes),
                            (
                                "storage_app_data",
                                database_bytes + logs_bytes + previews_bytes + other_core_bytes,
                            ),
                            (
                                "storage_total",
                                blob_store_bytes
                                    + database_bytes
                                    + logs_bytes
                                    + previews_bytes
                                    + other_core_bytes
                                    + received
                                    + temporary.unwrap_or(0),
                            ),
                        ] {
                            let row = adw::ActionRow::builder().title(text(key)).build();
                            if let Some(description) = match key {
                                "storage_received_files" => {
                                    Some("storage_received_files_description")
                                }
                                "storage_transfer_data" => {
                                    Some("storage_transfer_data_description")
                                }
                                _ => None,
                            } {
                                row.set_subtitle(&text(description));
                            }
                            let size = gtk::Label::new(Some(&glib::format_size(bytes)));
                            size.add_css_class("dim-label");
                            size.set_selectable(true);
                            row.add_suffix(&size);
                            group.add(&row);
                        }
                        let row = adw::ActionRow::builder()
                            .title(text("storage_temporary"))
                            .build();
                        match temporary {
                            Ok(bytes) => {
                                let size = gtk::Label::new(Some(&glib::format_size(bytes)));
                                size.add_css_class("dim-label");
                                size.set_selectable(true);
                                row.add_suffix(&size);
                            }
                            Err(_) => row.set_subtitle(&text("storage_unavailable")),
                        }
                        group.add(&row);
                        rows.append(&group);
                    }
                    Err(key) => app.error(key),
                }
            },
        );
    }
}

/// The order and wording the other apps use: recommended first, local-only last.
const RELAY_MODES: [(Mode, &str, &str); 4] = [
    (
        Mode::Automatic,
        "relay_mode_automatic",
        "relay_mode_automatic_description",
    ),
    (
        Mode::StrictCustom,
        "relay_mode_custom",
        "relay_mode_custom_description",
    ),
    (
        Mode::CustomWithDirectFallback,
        "relay_mode_custom_direct_fallback",
        "relay_mode_custom_direct_fallback_description",
    ),
    (
        Mode::LocalOnly,
        "relay_mode_local_only",
        "relay_mode_local_only_description",
    ),
];
