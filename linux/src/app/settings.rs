use super::{dialogs, i18n::text, App};
use adw::prelude::*;
use gtk::{gio, glib};
use std::{rc::Rc, sync::Arc, time::Duration};
use vnidrop_gnome::reconfiguration::Maintenance;
use vnidrop_gnome::{
    preferences::{NotificationTopics, Preferences},
    receiving,
    session::Session,
};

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

    /// Shows the mode that is actually saved. A change that was refused or rolled back must
    /// not leave its radio button selected.
    pub(super) fn sync_relay_checks(&self) {
        let saved = self.preferences.borrow().network.mode;
        for (mode, check) in self.relay_checks.borrow().iter() {
            if let Some(check) = check.upgrade().filter(|_| *mode == saved) {
                check.set_active(true);
            }
        }
    }

    pub(super) fn reconfigure(
        self: &Rc<Self>,
        next: Preferences,
        maintenance: Maintenance,
        relay_dialog: Option<adw::PreferencesDialog>,
    ) {
        let notify_failure = |key| {
            self.sync_relay_checks();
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
            if self.busy.get() == 0 && !self.closing.get() {
                self.apply_while_stopped(next, relay_dialog);
            } else {
                notify_failure("error_starting_up");
            }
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
                    app.sync_relay_checks();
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

    /// After a failed start there is no core to restart: save the explicit choice and start
    /// again with it. Nothing is relaxed unless the person picked it.
    fn apply_while_stopped(
        self: &Rc<Self>,
        next: Preferences,
        dialog: Option<adw::PreferencesDialog>,
    ) {
        let completion = self.save_preferences(move |prefs| prefs.network = next.network);
        let app = self.clone();
        glib::spawn_future_local(async move {
            match completion.recv().await.unwrap_or(Err("error_generic")) {
                Ok(()) => {
                    if let Some(dialog) = &dialog {
                        dialog.close();
                    }
                    app.initialize();
                }
                Err(key) => {
                    app.sync_relay_checks();
                    match &dialog {
                        Some(dialog) => dialog.add_toast(adw::Toast::new(&text(key))),
                        None => app.error(key),
                    }
                }
            }
        });
    }

    /// Network settings while VniDrop is not running, from the startup error page.
    pub(super) fn show_startup_network(self: &Rc<Self>) {
        if self.window.visible_dialog().is_some() || self.session.borrow().is_some() {
            return;
        }
        let dialog = adw::PreferencesDialog::builder()
            .title(text("network_title"))
            .build();
        dialog.add(&self.network_page(&dialog));
        super::dialogs::present(&dialog, &self.window);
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
        dialog.add(&self.general_page(&dialog));
        dialog.add(&self.devices_page());
        dialog.add(&self.network_page(&dialog));
        dialog.add(&self.storage_page(&dialog));
        super::dialogs::present(&dialog, &self.window);
    }

    fn general_page(self: &Rc<Self>, dialog: &adw::PreferencesDialog) -> adw::PreferencesPage {
        let page = adw::PreferencesPage::builder()
            .name("general")
            .title(text("settings_general"))
            .icon_name("preferences-system-symbolic")
            .build();
        let preferences = self.preferences.borrow().clone();

        let identity = adw::PreferencesGroup::builder()
            .title(text("linux_this_device"))
            .description(text("linux_name_shown"))
            .build();
        let username = adw::ActionRow::builder()
            .title(text("linux_device_name"))
            .subtitle(glib::markup_escape_text(&preferences.username))
            .build();
        let rename = flat_icon("document-edit-symbolic", "linux_rename_device");
        username.add_suffix(&rename);
        username.set_activatable_widget(Some(&rename));
        identity.add(&username);
        let (weak, row) = (Rc::downgrade(self), username.clone());
        rename.connect_clicked(move |_| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            let current = app.preferences.borrow().username.clone();
            let row = row.clone();
            glib::spawn_future_local(async move {
                let Some(name) = ask_name(&app.window, "linux_rename_device", &current).await
                else {
                    return;
                };
                row.set_subtitle(&glib::markup_escape_text(&name));
                app.save_preferences(move |prefs| prefs.username = name);
            });
        });
        let id_row = device_id_row(dialog, None);
        identity.add(&id_row);
        page.add(&identity);
        self.settings_reads.set(self.settings_reads.get() + 1);
        let target = id_row.clone();
        let toasts = dialog.clone();
        self.dispatch(
            |session| session.call(|core| Ok(core.status().endpoint_id)),
            move |app, result| {
                app.settings_reads.set(app.settings_reads.get() - 1);
                if let Ok(id) = result {
                    fill_device_id(&target, &toasts, &id);
                }
            },
        );

        let received = adw::PreferencesGroup::builder()
            .title(text("linux_receiving"))
            .build();
        let folder = adw::ActionRow::builder()
            .title(text("linux_download_folder"))
            .subtitle(glib::markup_escape_text(&receiving::display_folder(
                &preferences.receive_directory,
                &glib::home_dir(),
            )))
            .build();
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

        let background = adw::PreferencesGroup::new();
        let keep_running = adw::SwitchRow::builder()
            .title(text("linux_background_title"))
            .subtitle(text("linux_background_description"))
            .active(preferences.run_in_background)
            .build();
        background.add(&keep_running);
        page.add(&background);
        let weak = Rc::downgrade(self);
        keep_running.connect_active_notify(move |row| {
            let (Some(app), row) = (weak.upgrade(), row.clone()) else {
                return;
            };
            glib::spawn_future_local(async move {
                let on = row.is_active();
                if on && !super::background::allowed().await {
                    app.error("linux_background_denied");
                    row.set_active(false);
                    return;
                }
                // Switched off again while the desktop was asking.
                if row.is_active() != on {
                    return;
                }
                app.save_preferences(move |prefs| prefs.run_in_background = on);
            });
        });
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
        let shown = |on: bool| preferences.notifications && on;
        let topics = preferences.notification_topics;
        let switches: Rc<Vec<adw::SwitchRow>> = Rc::new(
            [
                (
                    "linux_topic_requests",
                    "linux_topic_requests_body",
                    topics.requests,
                ),
                (
                    "linux_topic_devices",
                    "linux_topic_devices_body",
                    topics.devices,
                ),
                (
                    "linux_topic_finished",
                    "linux_topic_finished_body",
                    topics.finished,
                ),
            ]
            .into_iter()
            .map(|(title, subtitle, on)| {
                adw::SwitchRow::builder()
                    .title(text(title))
                    .subtitle(text(subtitle))
                    .active(shown(on))
                    .build()
            })
            .collect(),
        );
        for row in switches.iter() {
            alerts.add(row);
            let (weak, rows, changed) = (Rc::downgrade(self), switches.clone(), row.clone());
            row.connect_active_notify(move |_| {
                let Some(app) = weak.upgrade() else {
                    return;
                };
                let topics = NotificationTopics {
                    requests: rows[0].is_active(),
                    devices: rows[1].is_active(),
                    finished: rows[2].is_active(),
                };
                let (enabling, changed) = (changed.is_active(), changed.clone());
                glib::spawn_future_local(async move {
                    if enabling
                        && !app.preferences.borrow().notifications
                        && !super::notifications::available().await
                    {
                        app.error("notifications_unsupported");
                        changed.set_active(false);
                        return;
                    }
                    app.save_preferences(move |prefs| {
                        prefs.notifications = topics.any();
                        if topics.any() {
                            prefs.notification_topics = topics;
                        }
                    });
                });
            });
        }
        page.add(&alerts);

        let appearance = adw::PreferencesGroup::builder()
            .title(text("linux_appearance"))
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
        page
    }
}

pub(super) fn flat_icon(icon: &str, tooltip: &str) -> gtk::Button {
    let button = gtk::Button::builder()
        .icon_name(icon)
        .tooltip_text(text(tooltip))
        .valign(gtk::Align::Center)
        .build();
    button.add_css_class("flat");
    button
}

/// The Device ID as one unbroken string, with a Copy button that confirms in `toasts`.
pub(super) fn device_id_row(toasts: &adw::PreferencesDialog, id: Option<&str>) -> adw::ActionRow {
    let row = adw::ActionRow::builder()
        .title(text("device_id_label"))
        .subtitle_lines(0)
        .build();
    row.add_css_class("device-id");
    if let Some(id) = id {
        fill_device_id(&row, toasts, id);
    }
    row
}

fn fill_device_id(row: &adw::ActionRow, toasts: &adw::PreferencesDialog, id: &str) {
    row.set_subtitle(id);
    let copy = flat_icon("edit-copy-symbolic", "linux_copy_device_id");
    let (id, toasts) = (id.to_owned(), toasts.downgrade());
    copy.connect_clicked(move |button| {
        button.clipboard().set_text(&id);
        if let Some(toasts) = toasts.upgrade() {
            toasts.add_toast(adw::Toast::new(&text("linux_device_id_copied")));
        }
    });
    row.add_suffix(&copy);
}

/// A rename prompt over `parent`; returns the trimmed name, or nothing when cancelled or empty.
pub(super) async fn ask_name(
    parent: &impl IsA<gtk::Widget>,
    heading: &str,
    current: &str,
) -> Option<String> {
    ask_text(
        parent,
        heading,
        "linux_name",
        current,
        "saved_devices_label_action",
    )
    .await
}

pub(super) async fn ask_text(
    parent: &impl IsA<gtk::Widget>,
    heading: &str,
    field: &str,
    current: &str,
    verb: &str,
) -> Option<String> {
    let entry = adw::EntryRow::builder()
        .title(text(field))
        .text(current)
        .activates_default(true)
        .build();
    let list = gtk::ListBox::builder()
        .selection_mode(gtk::SelectionMode::None)
        .build();
    list.add_css_class("boxed-list");
    list.append(&entry);
    let alert = adw::AlertDialog::builder()
        .heading(text(heading))
        .extra_child(&list)
        .build();
    alert.add_responses(&[("cancel", &text("button_cancel")), ("confirm", &text(verb))]);
    alert.set_close_response("cancel");
    alert.set_default_response(Some("confirm"));
    alert.set_response_appearance("confirm", adw::ResponseAppearance::Suggested);
    let confirmed = super::dialogs::choose(alert, parent).await == "confirm";
    let value = entry.text().trim().to_owned();
    (confirmed && !value.is_empty()).then_some(value)
}
