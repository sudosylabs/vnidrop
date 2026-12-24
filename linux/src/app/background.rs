use std::{collections::HashMap, rc::Rc};

use adw::prelude::*;
use gtk::{
    gio,
    glib::{self, variant::ObjectPath, Variant},
};
use vnidrop_gnome::background::{self, Answer, Question};

use super::{
    i18n::{format, text},
    App,
};

const PORTAL: &str = "org.freedesktop.portal.Desktop";
pub(super) const PORTAL_PATH: &str = "/org/freedesktop/portal/desktop";
const BACKGROUND: &str = "org.freedesktop.portal.Background";

/// Only a sandbox can stop an app that closed its window. Elsewhere there is nobody to ask.
fn sandboxed() -> bool {
    std::path::Path::new("/.flatpak-info").exists()
}

/// Asks the desktop to let VniDrop run without a window. It may show the person a question.
pub(super) async fn allowed() -> bool {
    if !sandboxed() {
        return true;
    }
    match gio::bus_get_future(gio::BusType::Session).await {
        Ok(connection) => request(&connection, PORTAL).await,
        Err(_) => false,
    }
}

/// `portal` is the bus name to ask, so a test can answer without replacing the desktop's portal.
pub(super) async fn request(connection: &gio::DBusConnection, portal: &str) -> bool {
    let Some(sender) = connection.unique_name() else {
        return false;
    };
    // The reply is a signal on a path both sides derive, so listen before asking.
    let token = std::format!("vnidrop_{}", uuid::Uuid::new_v4().simple());
    let path = std::format!(
        "{PORTAL_PATH}/request/{}/{token}",
        sender.trim_start_matches(':').replace('.', "_")
    );
    let (reply, response) = async_channel::bounded(1);
    let _subscription = connection.subscribe_to_signal(
        Some(portal),
        Some("org.freedesktop.portal.Request"),
        Some("Response"),
        Some(&path),
        None,
        gio::DBusSignalFlags::NONE,
        move |signal| {
            let allowed = signal
                .parameters
                .get::<(u32, HashMap<String, Variant>)>()
                .is_some_and(|(code, results)| {
                    code == 0
                        && results.get("background").and_then(Variant::get::<bool>) == Some(true)
                });
            let _ = reply.try_send(allowed);
        },
    );
    let options = HashMap::from([
        ("handle_token", token.to_variant()),
        (
            "reason",
            text("linux_background_portal_reason").to_variant(),
        ),
        ("autostart", false.to_variant()),
    ]);
    let asked = connection
        .call_future(
            Some(portal),
            PORTAL_PATH,
            BACKGROUND,
            "RequestBackground",
            Some(&("", options).to_variant()),
            Some(<(ObjectPath,)>::static_variant_type().as_ref()),
            gio::DBusCallFlags::NONE,
            -1,
        )
        .await;
    asked.is_ok() && response.recv().await.unwrap_or(false)
}

impl App {
    pub(super) fn setup_answers(self: &Rc<Self>) {
        let action = gio::SimpleAction::new("notification-answer", Some(glib::VariantTy::STRING));
        let weak = Rc::downgrade(self);
        action.connect_activate(move |_, value| {
            let answer = value
                .and_then(|v| v.str())
                .and_then(|s| serde_json::from_str::<Answer>(s).ok());
            if let (Some(app), Some(answer)) = (weak.upgrade(), answer) {
                app.answer_notification(answer);
            }
        });
        self.application.add_action(&action);
    }

    /// Answers without opening the window, unless the question is gone or the answer fails.
    pub(super) fn answer_notification(self: &Rc<Self>, answer: Answer) {
        let pending = self
            .snapshot
            .borrow()
            .as_ref()
            .is_some_and(|snapshot| answer.question.is_pending(snapshot));
        if !pending {
            self.window.present();
            return;
        }
        self.answered_unseen.set(!self.window.is_visible());
        match answer.question {
            Question::Receiver(id) => {
                let receiver = self
                    .snapshot
                    .borrow()
                    .as_ref()
                    .and_then(|s| s.requests.iter().find(|r| r.id == id))
                    .map(vnidrop_gnome::impact::receiver_name)
                    .unwrap_or_default();
                self.respond_to_receiver(id, receiver, answer.accepted);
            }
            Question::Offer(id) => self.answer_offer(id, answer.accepted),
            Question::Pairing(peer) => {
                let device = self.named_devices().into_iter().find(|d| d.peer == peer);
                if let Some(device) = device {
                    self.device_action(
                        device,
                        if answer.accepted {
                            vnidrop_gnome::devices::DeviceAction::Accept
                        } else {
                            vnidrop_gnome::devices::DeviceAction::Decline
                        },
                    );
                }
            }
        }
    }

    /// The window's close button: hides it when VniDrop should keep running, else quits.
    pub(super) fn close_window(self: &Rc<Self>) {
        let running = self.session.borrow().is_some() && !self.closing.get();
        if !running || !self.preferences.borrow().run_in_background {
            self.request_close();
            return;
        }
        // The hidden window still holds the application, so sharing and receiving go on.
        self.window.set_visible(false);
        self.update_notifications();
        self.update_desktop_status();
    }

    /// Dock progress, and the line under VniDrop in the desktop's list of background apps.
    pub(super) fn update_desktop_status(&self) {
        let (fraction, active) = {
            let snapshot = self.snapshot.borrow();
            let Some(snapshot) = snapshot.as_ref() else {
                return;
            };
            (
                background::dock_fraction(snapshot),
                background::active_count(snapshot),
            )
        };
        // Docks draw whole pixels; a signal for every chunk would only wake them.
        let percent = fraction.map(|f| (f * 100.0).floor() as u32);
        if self.dock_percent.replace(percent) != percent {
            self.set_dock_progress(percent);
        }
        if !self.window.is_visible() && sandboxed() {
            let message = if active == 0 {
                String::new()
            } else {
                format(
                    "background_active_transfers",
                    &[("count", &active.to_string())],
                )
            };
            if *self.background_status.borrow() != message {
                if let Some(connection) = self.application.dbus_connection() {
                    set_status(&connection, &message);
                }
                self.background_status.replace(message);
            }
        }
    }

    pub(super) fn set_dock_progress(&self, percent: Option<u32>) {
        let (Some(connection), Some(id)) = (
            self.application.dbus_connection(),
            self.application.application_id(),
        ) else {
            return;
        };
        // Docks that support it listen for this signal; the others, such as plain GNOME, ignore it.
        let _ = connection.emit_signal(
            None,
            "/com/vnidrop/VniDrop",
            "com.canonical.Unity.LauncherEntry",
            "Update",
            Some(&launcher_entry(&id, percent)),
        );
    }
}

fn launcher_entry(application_id: &str, percent: Option<u32>) -> Variant {
    (
        std::format!("application://{application_id}.desktop"),
        HashMap::from([
            (
                "progress",
                (f64::from(percent.unwrap_or(0)) / 100.0).to_variant(),
            ),
            ("progress-visible", percent.is_some().to_variant()),
        ]),
    )
        .to_variant()
}

fn set_status(connection: &gio::DBusConnection, message: &str) {
    connection.call(
        Some(PORTAL),
        PORTAL_PATH,
        BACKGROUND,
        "SetStatus",
        Some(&(HashMap::from([("message", message.to_variant())]),).to_variant()),
        None,
        gio::DBusCallFlags::NONE,
        -1,
        None::<&gio::Cancellable>,
        // Desktops without the list have nothing to update.
        |_| {},
    );
}
