mod about;
mod activity;
mod composer;
mod details;
mod device_transfers;
mod devices;
mod diagnostics;
mod dialogs;
mod history;
mod i18n;
mod navigation;
mod notifications;
mod prefs_pages;
mod previews;
mod qr;
mod receive_details;
mod receive_page;
mod receivers;
mod send_details;
mod settings;
mod sidebar;
mod widgets;

#[cfg(test)]
mod tests;

use std::{
    cell::{Cell, RefCell},
    collections::{BTreeSet, HashMap, VecDeque},
    path::PathBuf,
    rc::Rc,
    sync::Arc,
    time::Duration,
};

use adw::prelude::*;
use gtk::{gio, glib};
use vnidrop_gnome::{
    error::Result,
    preferences::Preferences,
    session::{Session, Snapshot},
};

use i18n::text;

const SHORTCUTS: &[(&str, &[&str])] = &[
    ("send", &["<Primary>n"]),
    ("send-folder", &["<Primary><Shift>n"]),
    ("open", &["<Primary>o"]),
    ("history", &["<Primary>h"]),
    ("preferences", &["<Primary>comma"]),
    ("keyboard-shortcuts", &["<Primary>question"]),
    ("quit", &["<Primary>q"]),
];

pub(super) struct App {
    application: adw::Application,
    window: adw::ApplicationWindow,
    builder: gtk::Builder,
    content_nav: adw::NavigationView,
    transfer_list: gtk::Box,
    details: gtk::Box,
    toasts: adw::ToastOverlay,
    profile: PathBuf,
    preferences: RefCell<Preferences>,
    report: RefCell<vnidrop_gnome::diagnostics::Submission>,
    session: RefCell<Option<Arc<Session>>>,
    snapshot: RefCell<Option<Snapshot>>,
    selected: RefCell<Option<(u64, String)>>,
    refreshing: Cell<bool>,
    refresh_again: Cell<bool>,
    force_refresh_again: Cell<bool>,
    busy: Cell<usize>,
    transfer_operations: Cell<usize>,
    closing: Cell<bool>,
    confirming_close: Cell<bool>,
    reconfiguring: Cell<bool>,
    settings_reads: Cell<usize>,
    notifications: RefCell<vnidrop_gnome::notifications::Tracker>,
    previews: RefCell<std::collections::BTreeMap<u64, gtk::gdk::Texture>>,
    preview_ids: RefCell<std::collections::BTreeSet<u64>>,
    preview_loading: Cell<bool>,
    notification_target: RefCell<Option<vnidrop_gnome::notifications::Target>>,
    reviewing: Cell<bool>,
    /// An invitation review is on the Receive page; queued invitations wait for it to close.
    review_on_screen: Cell<bool>,
    pending: RefCell<VecDeque<gio::File>>,
    receive_drafts: RefCell<HashMap<u64, dialogs::ReceiveDraft>>,
    rows: RefCell<Vec<sidebar::TransferRow>>,
    sidebar_layout: RefCell<String>,
    history_rows: RefCell<Vec<sidebar::TransferRow>>,
    history_layout: RefCell<String>,
    detail_fingerprint: RefCell<String>,
    preference_queue: RefCell<VecDeque<dialogs::PreferenceWrite>>,
    saving_preferences: Cell<bool>,
    composer: RefCell<Option<Rc<composer::Composer>>>,
    activity: RefCell<Option<Rc<activity::Activity>>>,
    receiver_history: RefCell<Option<Rc<receivers::ReceiverHistory>>>,
    qr: RefCell<Option<Rc<qr::QrDialog>>>,
    devices: RefCell<Option<Rc<devices::DevicesView>>>,
    device_busy: RefCell<BTreeSet<String>>,
    device_names: RefCell<HashMap<String, String>>,
    targeted_busy: RefCell<BTreeSet<String>>,
    targeted_history: RefCell<Option<Rc<device_transfers::DeviceTransfers>>>,
    device_expiry: RefCell<Option<(i64, glib::SourceId)>>,
    showing_devices: Cell<bool>,
    dropping: Cell<bool>,
    navigating: Cell<bool>,
    review_highlight: RefCell<Option<gtk::Widget>>,
    reviewed_request: RefCell<Option<String>>,
    reviewed_offer: RefCell<Option<String>>,
    review_actions: RefCell<HashMap<String, gtk::Button>>,
    status_progress: RefCell<Option<widgets::StatusProgress>>,
    prefs_devices: RefCell<Option<glib::WeakRef<gtk::Box>>>,
    relay_checks: RefCell<Vec<(vnidrop::CoreRelayMode, glib::WeakRef<gtk::CheckButton>)>>,
    prefs_devices_rendered: RefCell<String>,
    #[allow(clippy::type_complexity)]
    storage_controls: RefCell<
        Option<(
            glib::WeakRef<gtk::Button>,
            glib::WeakRef<gtk::Button>,
            glib::WeakRef<adw::ButtonRow>,
        )>,
    >,
    receiver_progress: RefCell<Vec<(String, widgets::ProgressView)>>,
    banner_ticket: RefCell<Option<String>>,
    completions: RefCell<vnidrop_gnome::receiving::Completions>,
}

pub fn run() -> glib::ExitCode {
    let mut args = std::env::args().collect::<Vec<_>>();
    let mut profile = glib::home_dir().join(".vnidrop");
    let mut custom_profile = false;
    let mut argument_error = false;
    if let Some(index) = args.iter().position(|arg| arg == "--profile") {
        args.remove(index);
        if index < args.len() {
            profile = PathBuf::from(args.remove(index));
            custom_profile = true;
            argument_error = !profile.is_absolute();
        } else {
            argument_error = true;
        }
    }
    if argument_error {
        eprintln!("{}", text("linux_profile_arguments"));
        return glib::ExitCode::FAILURE;
    }
    let app_id = if custom_profile {
        let identity =
            std::fs::create_dir_all(&profile).and_then(|()| std::fs::canonicalize(&profile));
        let Ok(identity) = identity else {
            eprintln!("{}", text("error_filesystem"));
            return glib::ExitCode::FAILURE;
        };
        profile = identity;
        if std::fs::canonicalize(glib::home_dir().join(".vnidrop"))
            .ok()
            .as_ref()
            == Some(&profile)
        {
            "com.vnidrop.VniDrop".into()
        } else {
            format!(
                "com.vnidrop.VniDrop.Profile{}",
                &blake3::hash(profile.as_os_str().as_encoded_bytes()).to_hex()[..16]
            )
        }
    } else {
        "com.vnidrop.VniDrop".into()
    };
    let application = adw::Application::builder()
        .application_id(app_id)
        .flags(gio::ApplicationFlags::HANDLES_OPEN)
        .build();
    let holder: Rc<RefCell<Option<Rc<App>>>> = Rc::default();
    let startup_holder = holder.clone();
    application.connect_startup(move |application| {
        gio::resources_register_include!("icons.gresource").expect("compiled icon resources");
        gtk::IconTheme::for_display(&gtk::gdk::Display::default().expect("GTK display"))
            .add_resource_path("/com/vnidrop/VniDrop/icons");
        gtk::Window::set_default_icon_name("com.vnidrop.VniDrop");
        let app = App::new(application, profile.clone());
        app.initialize();
        startup_holder.replace(Some(app));
    });
    let activate_holder = holder.clone();
    application.connect_activate(move |_| {
        if let Some(app) = activate_holder.borrow().as_ref() {
            app.window.present();
        }
    });
    let open_holder = holder.clone();
    application.connect_open(move |_, files, _| {
        if let Some(app) = open_holder.borrow().as_ref() {
            app.window.present();
            for file in files {
                app.enqueue_invitation(file.clone());
            }
        }
    });
    application.connect_shutdown(move |_| {
        holder.borrow_mut().take();
    });
    application.run_with_args(&args)
}

impl App {
    fn new(application: &adw::Application, profile: PathBuf) -> Rc<Self> {
        let css = gtk::CssProvider::new();
        css.load_from_string(include_str!("style.css"));
        gtk::style_context_add_provider_for_display(
            &gtk::gdk::Display::default().expect("GTK display"),
            &css,
            gtk::STYLE_PROVIDER_PRIORITY_APPLICATION,
        );
        let builder = gtk::Builder::from_string(include_str!("window.ui"));
        let window: adw::ApplicationWindow = builder.object("window").unwrap();
        window.set_application(Some(application));
        let downloads = dialogs::downloads_folder();
        let app = Rc::new(Self {
            application: application.clone(),
            window,
            content_nav: builder.object("content_nav").unwrap(),
            transfer_list: builder.object("home_transfer_list").unwrap(),
            details: builder.object("details").unwrap(),
            toasts: builder.object("toasts").unwrap(),
            builder,
            profile,
            preferences: RefCell::new(Preferences::defaults(
                downloads,
                vnidrop_gnome::settings::device_name(
                    &["/run/host/etc/machine-info", "/etc/machine-info"]
                        .iter()
                        .find_map(|path| std::fs::read_to_string(path).ok())
                        .unwrap_or_default(),
                    &glib::host_name(),
                ),
            )),
            report: RefCell::new(Default::default()),
            session: RefCell::new(None),
            snapshot: RefCell::new(None),
            selected: RefCell::new(None),
            refreshing: Cell::new(false),
            refresh_again: Cell::new(false),
            force_refresh_again: Cell::new(false),
            busy: Cell::new(0),
            transfer_operations: Cell::new(0),
            closing: Cell::new(false),
            confirming_close: Cell::new(false),
            reconfiguring: Cell::new(false),
            settings_reads: Cell::new(0),
            notifications: RefCell::new(Default::default()),
            previews: RefCell::new(Default::default()),
            preview_ids: RefCell::new(Default::default()),
            preview_loading: Cell::new(false),
            notification_target: RefCell::new(None),
            reviewing: Cell::new(false),
            review_on_screen: Cell::new(false),
            pending: RefCell::new(VecDeque::new()),
            receive_drafts: RefCell::new(HashMap::new()),
            rows: RefCell::new(Vec::new()),
            sidebar_layout: RefCell::new(String::new()),
            history_rows: RefCell::new(Vec::new()),
            history_layout: RefCell::new(String::new()),
            detail_fingerprint: RefCell::new(String::new()),
            preference_queue: RefCell::new(VecDeque::new()),
            saving_preferences: Cell::new(false),
            composer: RefCell::new(None),
            activity: RefCell::new(None),
            receiver_history: RefCell::new(None),
            qr: RefCell::new(None),
            devices: RefCell::new(None),
            device_busy: RefCell::new(BTreeSet::new()),
            device_names: RefCell::new(HashMap::new()),
            targeted_busy: RefCell::new(BTreeSet::new()),
            targeted_history: RefCell::new(None),
            device_expiry: RefCell::new(None),
            showing_devices: Cell::new(false),
            dropping: Cell::new(false),
            navigating: Cell::new(false),
            review_highlight: RefCell::new(None),
            reviewed_request: RefCell::new(None),
            reviewed_offer: RefCell::new(None),
            review_actions: RefCell::new(HashMap::new()),
            receiver_progress: RefCell::new(Vec::new()),
            banner_ticket: RefCell::new(None),
            status_progress: RefCell::new(None),
            prefs_devices: RefCell::new(None),
            relay_checks: RefCell::new(Vec::new()),
            prefs_devices_rendered: RefCell::new(String::new()),
            storage_controls: RefCell::new(None),
            completions: RefCell::new(Default::default()),
        });
        app.object::<adw::NavigationPage>("detail_page")
            .set_title(&text("transfer_details_title"));
        let drop_page = app.object::<adw::StatusPage>("drop_zone");
        drop_page.set_title(&text("linux_drop_to_share"));
        drop_page.set_description(Some(&text("linux_drop_next")));
        for (id, key) in [
            ("retry", "linux_try_again"),
            ("startup_network", "linux_network_settings_ellipsis"),
            ("report_error", "linux_report_problem"),
        ] {
            app.object::<gtk::Button>(id).set_label(&text(key));
        }
        app.object::<adw::Banner>("requests")
            .set_button_label(Some(&text("linux_review_requests")));
        app.object::<gtk::Button>("manage_device")
            .set_tooltip_text(Some(&text("linux_manage_device")));
        app.object::<gtk::MenuButton>("detail_menu")
            .set_tooltip_text(Some(&text("linux_transfer_menu")));
        app.object::<gtk::MenuButton>("menu")
            .set_tooltip_text(Some(&text("linux_main_menu")));
        app.object::<adw::NavigationPage>("open_page")
            .set_title(&text("nav_receive"));
        app.object::<adw::NavigationPage>("history_page")
            .set_title(&text("receive_history_title"));
        app.object::<gtk::Button>("history_button")
            .set_tooltip_text(Some(&text("receive_history_title")));
        let empty = app.object::<adw::StatusPage>("history_empty");
        empty.set_title(&text("linux_history_empty_title"));
        empty.set_description(Some(&text("linux_history_empty_body")));
        app.actions();
        app.setup_notifications();
        app.connect_navigation();
        let weak = Rc::downgrade(&app);
        app.window.connect_close_request(move |_| {
            if let Some(app) = weak.upgrade() {
                app.request_close();
            }
            glib::Propagation::Stop
        });
        let drop_target = gtk::DropTarget::new(
            gtk::gdk::FileList::static_type(),
            gtk::gdk::DragAction::COPY,
        );
        let weak = Rc::downgrade(&app);
        drop_target.connect_enter(move |_, _, _| {
            let Some(app) = weak.upgrade().filter(|app| app.session.borrow().is_some()) else {
                return gtk::gdk::DragAction::empty();
            };
            app.set_dropping(true);
            gtk::gdk::DragAction::COPY
        });
        let weak = Rc::downgrade(&app);
        drop_target.connect_leave(move |_| {
            if let Some(app) = weak.upgrade() {
                app.set_dropping(false);
            }
        });
        let weak = Rc::downgrade(&app);
        drop_target.connect_drop(move |_, value, _, _| {
            let (Some(app), Ok(files)) = (weak.upgrade(), value.get::<gtk::gdk::FileList>()) else {
                return false;
            };
            app.set_dropping(false);
            if app.session.borrow().is_none() {
                return false;
            }
            app.compose(files.files());
            true
        });
        app.window.add_controller(drop_target);
        let weak = Rc::downgrade(&app);
        app.window.connect_visible_dialog_notify(move |window| {
            if window.visible_dialog().is_none() {
                if let Some(app) = weak.upgrade() {
                    app.pump_invitations();
                }
            }
        });
        app.render_details();
        app
    }

    fn object<T: IsA<glib::Object>>(&self, id: &str) -> T {
        self.builder.object(id).expect("window template object")
    }

    fn action(self: &Rc<Self>, name: &str, callback: impl Fn(Rc<Self>) + 'static) {
        let action = gio::SimpleAction::new(name, None);
        let weak = Rc::downgrade(self);
        action.connect_activate(move |_, _| {
            if let Some(app) = weak.upgrade() {
                callback(app);
            }
        });
        self.application.add_action(&action);
    }

    fn actions(self: &Rc<Self>) {
        self.action("review-requests", |app| {
            app.review_transfer_request();
            app.present_approval();
        });
        self.action("review-devices", |app| app.review_device_request());
        self.action("send", |app| app.compose(Vec::new()));
        self.action("send-folder", |app| app.compose_folder());
        self.action("open", |app| app.show_receive());
        self.action("history", |app| app.show_history());
        self.action("remove-transfer", |app| {
            let selected = app.selected.borrow().clone();
            if let Some((id, _)) = selected {
                app.confirm_transfer_action(id);
            }
        });
        self.action("preferences", |app| app.show_preferences());
        self.action("quit", |app| app.request_close());
        self.action("retry", |app| app.initialize());
        self.action("startup-network", |app| app.show_startup_network());
        self.action("bug-report", |app| app.show_bug_report());
        self.action("about", |app| app.show_about());
        self.action("keyboard-shortcuts", |app| app.show_shortcuts());
        self.action("transfer-activity", |app| {
            let selected = app.selected.borrow().clone();
            if let Some((id, direction)) = selected {
                app.show_activity(id, direction);
            }
        });
        // The primary menu holds only app-wide items; Report a Problem lives in About.
        let menu = gio::Menu::new();
        menu.append(Some(&text("preferences_title")), Some("app.preferences"));
        menu.append(
            Some(&text("linux_keyboard_shortcuts")),
            Some("app.keyboard-shortcuts"),
        );
        menu.append(Some(&text("linux_about")), Some("app.about"));
        self.object::<gtk::MenuButton>("menu")
            .set_menu_model(Some(&menu));
        let transfer = gio::Menu::new();
        transfer.append(
            Some(&text("linux_remove_history")),
            Some("app.remove-transfer"),
        );
        transfer.append(
            Some(&text("transfer_activity_title")),
            Some("app.transfer-activity"),
        );
        self.object::<gtk::MenuButton>("detail_menu")
            .set_menu_model(Some(&transfer));
        for (action, accels) in SHORTCUTS {
            self.application
                .set_accels_for_action(&std::format!("app.{action}"), accels);
        }
        self.set_ready(false);
    }

    fn show_shortcuts(&self) {
        if self.window.visible_dialog().is_some() {
            return;
        }
        let section = adw::ShortcutsSection::new(None);
        for (action, _) in SHORTCUTS {
            let title = match *action {
                "send" => "linux_send_files",
                "send-folder" => "linux_send_folder",
                "open" => "button_receive",
                "history" => "receive_history_title",
                "preferences" => "preferences_title",
                "keyboard-shortcuts" => "linux_keyboard_shortcuts",
                _ => "linux_quit",
            };
            section.add(adw::ShortcutsItem::from_action(
                &text(title),
                &std::format!("app.{action}"),
            ));
        }
        let dialog = adw::ShortcutsDialog::new();
        dialog.add(section);
        dialogs::present(&dialog, &self.window);
    }

    fn set_ready(&self, ready: bool) {
        for name in ["send", "send-folder", "open", "history", "preferences"] {
            self.application
                .lookup_action(name)
                .and_downcast::<gio::SimpleAction>()
                .unwrap()
                .set_enabled(ready);
        }
    }

    fn initialize(self: &Rc<Self>) {
        if self.busy.get() != 0 || self.session.borrow().is_some() || self.closing.get() {
            return;
        }
        self.show_progress("VniDrop");
        self.busy.set(1);
        let profile = self.profile.clone();
        let defaults = self.preferences.borrow().clone();
        let app = self.clone();
        let hold = self.application.hold();
        glib::spawn_future_local(async move {
            let result = gio::spawn_blocking(move || {
                let preferences = Preferences::load(&profile, defaults)?;
                let path = profile.to_str().ok_or("linux_local_files_only")?.to_owned();
                // Keep the loaded preferences when the core fails, so the error page can
                // offer the network settings that caused it.
                let session = Session::open(path, preferences.network_config());
                Ok((preferences, session))
            })
            .await
            .unwrap_or(Err("error_generic"));
            app.busy.set(0);
            match result {
                Ok((preferences, session)) => {
                    app.preferences.replace(preferences);
                    app.apply_appearance();
                    match session {
                        Ok(session) => {
                            app.attach_session(session);
                            app.pump_invitations();
                        }
                        Err(key) => app.startup_error(key),
                    }
                }
                Err(key) => app.startup_error(key),
            }
            drop(hold);
        });
    }

    fn show_progress(&self, title: &str) {
        let page = self.object::<adw::StatusPage>("startup");
        page.set_title(title);
        page.set_description(Some(&text("app_starting")));
        page.set_icon_name(Some("folder-download-symbolic"));
        self.object::<adw::Spinner>("spinner").set_visible(true);
        self.object::<gtk::Label>("startup_caption")
            .set_visible(false);
        self.object::<gtk::Box>("startup_actions")
            .set_visible(false);
    }

    fn startup_error(&self, key: &str) {
        self.object::<gtk::Stack>("root")
            .set_visible_child_name("startup");
        let page = self.object::<adw::StatusPage>("startup");
        page.set_title(&text("linux_startup_error"));
        page.set_description(Some(&text(key)));
        let keyring = matches!(key, "linux_keyring_locked" | "linux_keyring_unavailable");
        // Only your servers is the one mode that cannot start without a relay.
        let strict = !keyring
            && self.preferences.borrow().network.mode == vnidrop::CoreRelayMode::StrictCustom;
        // Strict mode can explain the failure but does not prove it: keep the real error first.
        if strict {
            page.set_description(Some(&format!(
                "{} {}",
                text(key),
                text("startup_strict_relay_body")
            )));
        }
        page.set_icon_name(Some(if keyring {
            "dialog-password-symbolic"
        } else if strict {
            "network-offline-symbolic"
        } else {
            "dialog-error-symbolic"
        }));
        self.object::<gtk::Button>("startup_network")
            .set_visible(strict);

        let caption = self.object::<gtk::Label>("startup_caption");
        caption.set_label(&text("linux_keyring_explanation"));
        caption.set_visible(keyring);
        self.object::<adw::Spinner>("spinner").set_visible(false);
        self.object::<gtk::Box>("startup_actions").set_visible(true);
    }

    fn dispatch<T: Send + 'static>(
        self: &Rc<Self>,
        operation: impl FnOnce(Arc<Session>) -> Result<T> + Send + 'static,
        complete: impl FnOnce(Rc<Self>, Result<T>) + 'static,
    ) {
        self.dispatch_background(false, operation, complete);
    }

    fn dispatch_background<T: Send + 'static>(
        self: &Rc<Self>,
        starts_transfer: bool,
        operation: impl FnOnce(Arc<Session>) -> Result<T> + Send + 'static,
        complete: impl FnOnce(Rc<Self>, Result<T>) + 'static,
    ) {
        if self.closing.get() {
            return;
        }
        let session = if self.reconfiguring.get() {
            None
        } else {
            self.session.borrow().clone()
        };
        let Some(session) = session else {
            complete(self.clone(), Err("error_starting_up"));
            return;
        };
        self.busy.set(self.busy.get() + 1);
        if starts_transfer {
            self.transfer_operations
                .set(self.transfer_operations.get() + 1);
        }
        let app = self.clone();
        let hold = self.application.hold();
        glib::spawn_future_local(async move {
            let result = gio::spawn_blocking(move || operation(session))
                .await
                .unwrap_or(Err("error_generic"));
            app.busy.set(app.busy.get() - 1);
            if starts_transfer {
                app.transfer_operations
                    .set(app.transfer_operations.get() - 1);
            }
            if !app.closing.get() {
                complete(app, result);
            }
            drop(hold);
        });
    }

    fn refresh(self: &Rc<Self>) {
        self.refresh_snapshot(true);
    }

    fn refresh_snapshot(self: &Rc<Self>, force: bool) {
        if self.reconfiguring.get() || self.session.borrow().is_none() {
            return;
        }
        if self.refreshing.replace(true) {
            self.refresh_again.set(true);
            self.force_refresh_again
                .set(self.force_refresh_again.get() || force);
            return;
        }
        self.dispatch(
            move |session| session.presentation_snapshot(force),
            |app, result| {
                app.refreshing.set(false);
                match result {
                    Ok(snapshot) => {
                        let finished = app.completions.borrow_mut().update(&snapshot.transfers);
                        app.snapshot.replace(Some(snapshot));
                        app.render();
                        app.announce_received(&finished);
                        app.load_previews();
                        app.update_notifications();
                        app.open_notification_target();
                    }
                    Err(key) => app.error(key),
                }
                if app.refresh_again.replace(false) {
                    app.refresh_snapshot(app.force_refresh_again.replace(false));
                }
            },
        );
    }

    fn error(&self, key: &str) {
        #[cfg(test)]
        eprintln!("GTK feedback: {key}");
        self.toasts.add_toast(adw::Toast::new(&text(key)));
    }

    fn apply_appearance(&self) {
        self.application.style_manager().set_color_scheme(
            match self.preferences.borrow().theme.as_str() {
                "Light" => adw::ColorScheme::ForceLight,
                "Dark" => adw::ColorScheme::ForceDark,
                _ => adw::ColorScheme::Default,
            },
        );
    }

    fn request_close(self: &Rc<Self>) {
        if self.reconfiguring.get() || self.closing.get() || self.confirming_close.replace(true) {
            return;
        }
        let app = self.clone();
        glib::spawn_future_local(async move {
            // A newly opened session may restore shares before its first refresh.
            while app.session.borrow().is_none() && app.busy.get() != 0 {
                glib::timeout_future(Duration::from_millis(30)).await;
            }
            let transfer_was_running = app.transfer_operations.get() != 0;
            let session = app.session.borrow().clone();
            let obligations = if let Some(session) = session {
                gio::spawn_blocking(move || session.has_obligations())
                    .await
                    .ok()
                    .and_then(Result::ok)
            } else {
                None
            };
            let active = transfer_was_running
                || app.transfer_operations.get() != 0
                || obligations.unwrap_or_else(|| {
                    app.snapshot
                        .borrow()
                        .as_ref()
                        .is_some_and(Snapshot::has_obligations)
                });
            let progress = app
                .snapshot
                .borrow()
                .as_ref()
                .map(vnidrop_gnome::impact::quit)
                .unwrap_or_default();
            let body = std::iter::once(text("linux_close_body"))
                .chain((!progress.is_empty()).then(|| progress.join("\n")))
                .collect::<Vec<_>>()
                .join("\n\n");
            if active
                && !dialogs::confirm_text(
                    &app.window,
                    &text("linux_close_title"),
                    &body,
                    "linux_quit_stop",
                )
                .await
            {
                app.confirming_close.set(false);
                return;
            }
            while app.saving_preferences.get() {
                glib::timeout_future(Duration::from_millis(30)).await;
            }
            if app.reconfiguring.get() {
                app.confirming_close.set(false);
                return;
            }
            app.closing.set(true);
            for id in app.notifications.borrow_mut().withdraw_pending() {
                app.application.withdraw_notification(&id);
            }
            app.set_ready(false);
            let session = app.session.borrow_mut().take();
            if let Some(session) = session {
                let _ = gio::spawn_blocking(move || session.close()).await;
            }
            app.window.destroy();
        });
    }
}
