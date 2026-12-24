use std::{sync::mpsc, thread, time::Instant};

use super::*;

#[path = "background_ui_tests.rs"]
mod background_ui_tests;
#[path = "device_transfers_tests.rs"]
mod device_transfers_tests;
#[path = "navigation_tests.rs"]
mod navigation_tests;
#[path = "reporting_ui_tests.rs"]
mod reporting_ui_tests;
#[path = "settings_ui_tests.rs"]
mod settings_ui_tests;
#[path = "transfer_details_tests.rs"]
mod transfer_details_tests;
#[path = "widget_tests.rs"]
mod widget_tests;

fn confirm_review(app: &Rc<App>, label: &str) {
    let dialog = app.window.visible_dialog().expect("draft review");
    assert!(!app.window.is_resizable());
    let submit = button(&dialog, &|b| b.label().as_deref() == Some(&text(label))).unwrap();
    until("draft ready", || submit.is_sensitive());
    assert!(app.composer.borrow().is_none());
    capture(&app.window, label);
    submit.emit_clicked();
    until("review dismissed", || app.window.visible_dialog().is_none());
}

fn until(description: &str, condition: impl Fn() -> bool) {
    eprintln!("GTK workflow: {description}");
    let context = glib::MainContext::default();
    let deadline = Instant::now() + Duration::from_secs(20);
    while !condition() {
        assert!(Instant::now() < deadline, "timed out: {description}");
        if context.pending() {
            context.iteration(false);
        } else {
            thread::sleep(Duration::from_millis(5));
        }
    }
}

fn button(
    widget: &impl IsA<gtk::Widget>,
    matches: &impl Fn(&gtk::Button) -> bool,
) -> Option<gtk::Button> {
    if let Some(button) = widget.as_ref().downcast_ref::<gtk::Button>() {
        if matches(button) {
            return Some(button.clone());
        }
    }
    let mut child = widget.as_ref().first_child();
    while let Some(widget) = child {
        if let Some(button) = button(&widget, matches) {
            return Some(button);
        }
        child = widget.next_sibling();
    }
    None
}

fn activate_button(widget: &impl IsA<gtk::Widget>, key: &str) {
    button(widget, &|button| {
        button.label().as_deref() == Some(&text(key))
            || button
                .child()
                .and_downcast::<adw::ButtonContent>()
                .is_some_and(|content| content.label() == text(key))
    })
    .expect("native action button")
    .emit_clicked();
}

fn activate_row(widget: &impl IsA<gtk::Widget>, key: &str) {
    fn find(widget: &gtk::Widget, title: &str) -> Option<adw::ButtonRow> {
        if let Some(row) = widget.downcast_ref::<adw::ButtonRow>() {
            if row.title() == title {
                return Some(row.clone());
            }
        }
        let mut child = widget.first_child();
        while let Some(widget) = child {
            if let Some(row) = find(&widget, title) {
                return Some(row);
            }
            child = widget.next_sibling();
        }
        None
    }
    find(widget.as_ref(), &text(key))
        .expect("native action row")
        .emit_by_name::<()>("activated", &[]);
}

fn descendant<T: IsA<gtk::Widget>>(
    widget: &impl IsA<gtk::Widget>,
    matches: &impl Fn(&T) -> bool,
) -> Option<T> {
    if let Some(found) = widget.as_ref().downcast_ref::<T>() {
        if matches(found) {
            return Some(found.clone());
        }
    }
    let mut child = widget.as_ref().first_child();
    while let Some(widget) = child {
        if let Some(found) = descendant(&widget, matches) {
            return Some(found);
        }
        child = widget.next_sibling();
    }
    None
}

fn action_row(widget: &impl IsA<gtk::Widget>, title: &str) -> Option<adw::ActionRow> {
    if let Some(row) = widget.as_ref().downcast_ref::<adw::ActionRow>() {
        if row.title() == title {
            return Some(row.clone());
        }
    }
    let mut child = widget.as_ref().first_child();
    while let Some(widget) = child {
        if let Some(row) = action_row(&widget, title) {
            return Some(row);
        }
        child = widget.next_sibling();
    }
    None
}

fn entry(widget: &impl IsA<gtk::Widget>, title: &str) -> Option<adw::EntryRow> {
    if let Some(entry) = widget.as_ref().downcast_ref::<adw::EntryRow>() {
        if entry.title() == title {
            return Some(entry.clone());
        }
    }
    let mut child = widget.as_ref().first_child();
    while let Some(widget) = child {
        if let Some(entry) = entry(&widget, title) {
            return Some(entry);
        }
        child = widget.next_sibling();
    }
    None
}

fn capture(window: &adw::ApplicationWindow, name: &str) {
    let rendered = render_window(window);
    let Ok(directory) = std::env::var("VNIDROP_UI_SCREENSHOTS") else {
        return;
    };
    let path = std::path::Path::new(&directory);
    std::fs::create_dir_all(path).unwrap();
    rendered
        .save_to_png(path.join(format!("{name}.png")))
        .unwrap();
}

fn render_window(window: &adw::ApplicationWindow) -> gtk::gdk::Texture {
    let frames = Rc::new(Cell::new(0));
    let rendered = frames.clone();
    window.add_tick_callback(move |_, _| {
        rendered.set(rendered.get() + 1);
        if rendered.get() >= 5 {
            glib::ControlFlow::Break
        } else {
            glib::ControlFlow::Continue
        }
    });
    window.queue_draw();
    until("screenshot frame", || frames.get() >= 5);
    let paintable = gtk::WidgetPaintable::new(Some(window));
    let node = RefCell::new(None);
    until("rendered window", || {
        let snapshot = gtk::Snapshot::new();
        paintable.snapshot(
            &snapshot,
            f64::from(paintable.intrinsic_width()),
            f64::from(paintable.intrinsic_height()),
        );
        node.replace(snapshot.to_node());
        if node.borrow().is_none() {
            window.queue_draw();
        }
        node.borrow().is_some()
    });
    let node = node.into_inner().unwrap();
    let renderer = gtk::gsk::CairoRenderer::new();
    renderer.realize(None::<&gtk::gdk::Surface>).unwrap();
    let texture = renderer.render_texture(&node, None);
    renderer.unrealize();
    assert_eq!(
        (texture.width(), texture.height()),
        (paintable.intrinsic_width(), paintable.intrinsic_height()),
        "Window captures must preserve intrinsic pixels, including decorations"
    );
    texture
}

fn assert_scannable(window: &adw::ApplicationWindow, ticket: &str) {
    let texture = render_window(window);
    if let Ok(directory) = std::env::var("VNIDROP_UI_SCREENSHOTS") {
        texture
            .save_to_png(std::path::Path::new(&directory).join("qr-decode.png"))
            .unwrap();
    }
    transfer_details_tests::assert_qr_background(window, &texture);
    let (width, height) = (texture.width() as usize, texture.height() as usize);
    let mut rgba = vec![0; width * height * 4];
    texture.download(&mut rgba, width * 4);
    let gray: Vec<_> = rgba
        .as_chunks::<4>()
        .0
        .iter()
        .map(|pixel| pixel[0])
        .collect();
    let mut decoder = quircs::Quirc::default();
    assert!(
        decoder
            .identify(width, height, &gray)
            .filter_map(|code| code.ok())
            .filter_map(|code| code.decode().ok())
            .any(|code| code.payload == ticket.as_bytes()),
        "rendered QR must decode to the unchanged invitation"
    );
}

#[gtk::test]
fn dispatch_rejection_completes_and_keeps_invitations_pending() {
    adw::init().unwrap();
    let application = adw::Application::builder()
        .application_id("com.vnidrop.VniDrop.DispatchTest")
        .flags(gio::ApplicationFlags::NON_UNIQUE)
        .build();
    application.register(None::<&gio::Cancellable>).unwrap();
    let root = tempfile::tempdir().unwrap();
    let profile = root.path().join("profile");
    let session = Session::open(
        profile.to_str().unwrap().to_owned(),
        vnidrop::CoreNetworkConfig {
            mode: vnidrop::CoreRelayMode::LocalOnly,
            relay_urls: vec![],
        },
    )
    .unwrap();
    let app = App::new(&application, profile);
    app.session.replace(Some(session.clone()));
    app.reconfiguring.set(true);

    let result = Rc::new(Cell::new(None));
    let completed = result.clone();
    app.dispatch(
        |_| panic!("reconfiguration must reject new work"),
        move |_, outcome: Result<()>| completed.set(Some(outcome)),
    );
    app.enqueue_invitation(gio::File::for_path(root.path().join("queued.vnd")));
    let pending = app.pending.borrow().len();
    let reviewing = app.reviewing.get();
    session.close();

    assert_eq!(result.get(), Some(Err("error_starting_up")));
    assert_eq!(pending, 1);
    assert!(!reviewing);
}

#[gtk::test]
fn unreachable_strict_relay_offers_network_settings_from_the_error_page() {
    adw::init().unwrap();
    gtk::Settings::default()
        .unwrap()
        .set_gtk_enable_animations(false);
    let application = adw::Application::builder()
        .application_id("com.vnidrop.VniDrop.StrictRelayTest")
        .flags(gio::ApplicationFlags::NON_UNIQUE)
        .build();
    application.register(None::<&gio::Cancellable>).unwrap();
    let root = tempfile::tempdir().unwrap();
    let profile = root.path().join("profile");
    let mut preferences = Preferences::defaults(root.path().join("downloads"), "Strict".into());
    preferences.network.mode = vnidrop::CoreRelayMode::StrictCustom;
    // A reserved name never resolves, so the only allowed relay is unreachable.
    preferences.network.relay_urls = vec!["https://relay.invalid".into()];
    preferences.save(&profile).unwrap();
    let app = App::new(&application, profile.clone());
    app.window.present();
    app.initialize();
    let settings = app.object::<gtk::Button>("startup_network");
    until("strict relay startup fails", || {
        app.object::<gtk::Box>("startup_actions").is_visible()
    });
    assert!(app.session.borrow().is_none());
    assert!(
        settings.is_visible(),
        "the error page offers network settings"
    );
    // The real error comes first; strict mode is offered as a possible reason, not the proven one.
    let description = app
        .object::<adw::StatusPage>("startup")
        .description()
        .unwrap_or_default();
    let note = text("startup_strict_relay_body");
    assert!(
        description.ends_with(note.as_str()) && description.len() > note.len() + 1,
        "{description}"
    );
    capture(&app.window, "startup-strict-relay");
    settings.emit_clicked();
    let dialog = app.window.visible_dialog().expect("network settings");
    settings_ui_tests::relay(&dialog, "linux_mode_local").set_active(true);
    until("started with the chosen mode", || {
        app.session.borrow().is_some() && app.window.visible_dialog().is_none()
    });
    assert_eq!(
        Preferences::load(&profile, preferences)
            .unwrap()
            .network
            .mode,
        vnidrop::CoreRelayMode::LocalOnly,
        "the explicit choice is saved"
    );
    app.session.borrow_mut().take().unwrap().close();
    app.window.destroy();
}

#[gtk::test]
fn queued_preference_changes_preserve_each_others_fields() {
    adw::init().unwrap();
    let application = adw::Application::builder()
        .application_id("com.vnidrop.VniDrop.PreferenceQueueTest")
        .flags(gio::ApplicationFlags::NON_UNIQUE)
        .build();
    application.register(None::<&gio::Cancellable>).unwrap();
    let root = tempfile::tempdir().unwrap();
    let app = App::new(&application, root.path().join("profile"));
    let initial = app.preferences.borrow().clone();

    app.save_preferences(|prefs| prefs.theme = "Dark".into());
    app.save_preferences(|prefs| prefs.diagnostics_install_id = "existing-test-id".into());
    until("preference writes persisted", || {
        !app.saving_preferences.get()
    });

    let persisted = Preferences::load(&app.profile, initial).unwrap();
    assert_eq!(persisted.theme, "Dark");
    assert_eq!(persisted.diagnostics_install_id, "existing-test-id");
    app.window.destroy();
}

#[gtk::test]
fn blocked_relay_apply_keeps_the_preferences_draft_open() {
    adw::init().unwrap();
    gtk::Settings::default()
        .unwrap()
        .set_gtk_enable_animations(false);
    let application = adw::Application::builder()
        .application_id("com.vnidrop.VniDrop.RelayApplyTest")
        .flags(gio::ApplicationFlags::NON_UNIQUE)
        .build();
    application.register(None::<&gio::Cancellable>).unwrap();
    let root = tempfile::tempdir().unwrap();
    let app = App::new(&application, root.path().join("profile"));
    app.window.present();
    app.busy.set(1);
    app.show_preferences();
    let dialog = app.window.visible_dialog().unwrap();
    // Choosing a mode applies it at once; busy work blocks the restart and keeps the dialog.
    let mode = settings_ui_tests::relay(&dialog, "linux_mode_local");
    mode.set_active(true);
    assert_eq!(app.window.visible_dialog(), Some(dialog.clone()));
    assert!(
        !mode.is_active()
            && settings_ui_tests::relay(&dialog, "linux_network_automatic").is_active(),
        "a blocked change leaves the saved mode selected"
    );
    assert!(!app.reconfiguring.get());
    assert_eq!(
        app.preferences.borrow().network.mode,
        vnidrop::CoreRelayMode::Automatic
    );
    dialog.force_close();
    app.window.destroy();
}

#[gtk::test]
fn quit_does_not_confirm_for_unrelated_background_work() {
    adw::init().unwrap();
    let application = adw::Application::builder()
        .application_id("com.vnidrop.VniDrop.QuitInBackgroundTest")
        .flags(gio::ApplicationFlags::NON_UNIQUE)
        .build();
    application.register(None::<&gio::Cancellable>).unwrap();
    let root = tempfile::tempdir().unwrap();
    let profile = root.path().join("profile");
    let session = Session::open(
        profile.to_str().unwrap().to_owned(),
        vnidrop::CoreNetworkConfig {
            mode: vnidrop::CoreRelayMode::LocalOnly,
            relay_urls: vec![],
        },
    )
    .unwrap();
    let app = App::new(&application, profile);
    app.session.replace(Some(session.clone()));
    app.window.present();
    app.busy.set(1);
    app.request_close();
    until("quit decision", || {
        app.closing.get() || app.window.visible_dialog().is_some()
    });
    let prompted = app.window.visible_dialog().is_some();
    if let Some(dialog) = app.window.visible_dialog() {
        dialog.force_close();
        until("dismissed quit confirmation", || {
            !app.confirming_close.get()
        });
        session.close();
        app.window.destroy();
    } else {
        until("window closed", || !app.window.is_visible());
    }
    assert!(
        !prompted,
        "unrelated background work triggered a transfer warning"
    );
}

#[gtk::test]
fn quit_confirms_when_the_latest_core_facts_show_a_live_share() {
    adw::init().unwrap();
    let application = adw::Application::builder()
        .application_id("com.vnidrop.VniDrop.QuitSharingTest")
        .flags(gio::ApplicationFlags::NON_UNIQUE)
        .build();
    application.register(None::<&gio::Cancellable>).unwrap();
    let root = tempfile::tempdir().unwrap();
    let profile = root.path().join("profile");
    let session = Session::open(
        profile.to_str().unwrap().to_owned(),
        vnidrop::CoreNetworkConfig {
            mode: vnidrop::CoreRelayMode::LocalOnly,
            relay_urls: vec![],
        },
    )
    .unwrap();
    let app = App::new(&application, profile);
    app.session.replace(Some(session.clone()));
    let idle = session.snapshot().unwrap();
    assert!(!idle.has_obligations());
    app.snapshot.replace(Some(idle));
    app.window.present();

    let source = root.path().join("stay-available.txt");
    std::fs::write(&source, b"keep the share available").unwrap();
    session
        .call(|core| {
            core.share_files(
                vnidrop_gnome::draft::sources(vec![source]).unwrap(),
                vnidrop::ShareMetadataInput {
                    transfer_id: 42,
                    transfer_name: Some("Available files".into()),
                    sender_name: None,
                    access_mode: vnidrop::TransferAccessMode::ApprovalRequired,
                },
            )
        })
        .unwrap();
    app.request_close();
    until("live share quit decision", || {
        app.closing.get() || app.window.visible_dialog().is_some()
    });
    let prompted = app.window.visible_dialog().is_some();
    if let Some(dialog) = app.window.visible_dialog() {
        let cancel_label = text("button_cancel");
        let cancel_button = || {
            button(&dialog, &|button| {
                button.is_mapped() && button.label().as_deref() == Some(cancel_label.as_str())
            })
        };
        // On libadwaita 1.5 the sheet opens on a later frame than its dialog maps.
        until("quit confirmation can be cancelled", || {
            cancel_button().is_some()
        });
        cancel_button().unwrap().emit_clicked();
        until("dismissed quit confirmation", || {
            !app.confirming_close.get() && app.window.visible_dialog().is_none()
        });
        assert!(app.window.is_visible());
        assert!(session.snapshot().unwrap().has_obligations());
        session.close();
        app.window.destroy();
    } else {
        until("window closed", || !app.window.is_visible());
    }
    assert!(prompted, "the live share needs a quit confirmation");
}

#[gtk::test]
fn native_draft_approval_receive_and_shutdown() {
    adw::init().expect("GTK display (use xvfb-run for headless testing)");
    widget_tests::readiness_and_clipboard();
    gio::resources_register_include!("icons.gresource").expect("compiled icon resources");
    gtk::IconTheme::for_display(&gtk::gdk::Display::default().unwrap())
        .add_resource_path("/com/vnidrop/VniDrop/icons");
    gtk::Settings::default()
        .unwrap()
        .set_gtk_enable_animations(false);
    let application = adw::Application::builder()
        .application_id("com.vnidrop.VniDrop.UITest")
        .flags(gio::ApplicationFlags::NON_UNIQUE)
        .build();
    application.register(None::<&gio::Cancellable>).unwrap();
    let root = tempfile::tempdir().unwrap();
    let profile = root.path().join("sender");
    let output = root.path().join("output");
    std::fs::create_dir(&output).unwrap();
    let mut preferences = Preferences::defaults(output.clone(), "Sender".into());
    preferences.network.mode = vnidrop::CoreRelayMode::LocalOnly;
    preferences.save(&profile).unwrap();
    let app = App::new(&application, profile);
    app.window.present();
    app.initialize();
    until("initial snapshot", || app.snapshot.borrow().is_some());
    navigation_tests::empty_shell_and_shortcuts(&app);

    let source = root.path().join("résumé.txt");
    std::fs::write(&source, b"GTK approval verified bytes").unwrap();
    assert!(!app.window.is_resizable());
    app.compose(vec![]);
    let dialog = app.window.visible_dialog().unwrap();
    for key in [
        "linux_choose_files_ellipsis",
        "linux_choose_folder_ellipsis",
    ] {
        assert!(
            button(&dialog, &|b| b.label().as_deref() == Some(&text(key)))
                .unwrap()
                .is_visible()
        );
    }
    dialog.close();
    until("empty draft cancelled", || {
        app.window.visible_dialog().is_none()
    });
    app.compose(vec![gio::File::for_path(&output)]);
    let dialog = app.window.visible_dialog().unwrap();
    let confirm = button(&dialog, &|b| {
        b.label().as_deref() == Some(&text("linux_create_invitation"))
    })
    .unwrap();
    until("folder in review", || confirm.is_sensitive());
    assert!(app.snapshot.borrow().as_ref().unwrap().transfers.is_empty());
    button(&dialog, &|b| {
        b.label().as_deref() == Some(&text("button_cancel"))
    })
    .unwrap()
    .emit_clicked();
    until("folder draft cancelled", || {
        app.window.visible_dialog().is_none()
    });
    assert!(app.snapshot.borrow().as_ref().unwrap().transfers.is_empty());
    app.preferences.borrow_mut().username = "Native Sender".into();
    app.compose(vec![gio::File::for_path(&source)]);
    confirm_review(&app, "linux_create_invitation");
    let waiting = Instant::now();
    let reported = Cell::new(false);
    until("published invitation", || {
        if waiting.elapsed() > Duration::from_secs(5) && !reported.replace(true) {
            eprintln!(
                "GTK publication state: busy={}, transfers={:?}",
                app.busy.get(),
                app.snapshot.borrow().as_ref().map(|s| s
                    .transfers
                    .iter()
                    .map(|t| &t.status)
                    .collect::<Vec<_>>())
            );
        }
        app.snapshot
            .borrow()
            .as_ref()
            .is_some_and(|s| s.transfers.iter().any(|t| t.status == "sharing"))
            && app.composer.borrow().is_none()
    });
    until("send page shown", || {
        app.content_nav
            .visible_page()
            .is_some_and(|page| page.tag().as_deref() == Some("detail"))
    });
    capture(&app.window, "send-page");
    let shared = app.selected.borrow().clone();
    let invalid = root.path().join("invalid.vnd");
    std::fs::write(&invalid, b"not an invitation").unwrap();
    let second = root.path().join("second.vnd");
    std::fs::write(&second, b"also not an invitation").unwrap();
    app.enqueue_invitation(gio::File::for_path(&invalid));
    app.enqueue_invitation(gio::File::for_path(&second));
    until("unreadable invitation explained", || {
        app.content_nav
            .visible_page()
            .is_some_and(|page| page.tag().as_deref() == Some("receive"))
            && descendant::<gtk::Label>(&app.object::<gtk::Box>("invitation_content"), &|l| {
                l.label() == text("linux_invitation_unreadable_title")
            })
            .is_some()
    });
    assert_eq!(
        app.pending.borrow().len(),
        1,
        "a second invitation waits while the first is on screen"
    );
    assert!(!app.reviewing.get());
    assert!(
        descendant::<gtk::Label>(&app.object::<gtk::Box>("invitation_content"), &|l| {
            l.label() == text("error_invalid_ticket")
        })
        .is_some()
    );
    capture(&app.window, "invitation-unreadable");
    app.content_nav.pop_to_tag("home");
    until("the waiting invitation opens next", || {
        app.pending.borrow().is_empty()
            && app.review_on_screen.get()
            && app
                .content_nav
                .visible_page()
                .is_some_and(|page| page.tag().as_deref() == Some("receive"))
    });
    app.content_nav.pop_to_tag("home");
    app.selected.replace(shared);
    app.show_transfers();
    until("send page again", || {
        app.content_nav
            .visible_page()
            .is_some_and(|page| page.tag().as_deref() == Some("detail"))
    });
    widget_tests::stop_confirmation(&app);
    let transfer = app
        .snapshot
        .borrow()
        .as_ref()
        .unwrap()
        .transfers
        .iter()
        .find(|transfer| transfer.status == "sharing")
        .unwrap()
        .clone();
    assert_eq!(transfer.transfer_name.as_deref(), Some("résumé.txt"));
    let inspection = app
        .session
        .borrow()
        .as_ref()
        .unwrap()
        .call(|core| core.inspect_ticket(transfer.ticket.clone().unwrap()))
        .unwrap();
    assert_eq!(
        inspection.metadata.sender_name.as_deref(),
        Some("Native Sender")
    );
    assert_eq!(
        app.selected.borrow().as_ref(),
        Some(&(transfer.transfer_id, "send".into()))
    );
    navigation_tests::sidebar_lists_active_transfer(&app, transfer.transfer_id);
    transfer_details_tests::send_details_layout(&app);

    app.show_qr(transfer.transfer_id);
    until("QR ready", || {
        app.qr.borrow().as_ref().is_some_and(|qr| qr.ready.get())
    });
    assert_scannable(&app.window, transfer.ticket.as_ref().unwrap());
    transfer_details_tests::qr_dialog_layout(&app);
    capture(&app.window, "invitation-qr-wide");
    app.window.set_default_size(390, 700);
    until("narrow QR", || app.window.width() < 500);
    application
        .style_manager()
        .set_color_scheme(adw::ColorScheme::ForceDark);
    assert_scannable(&app.window, transfer.ticket.as_ref().unwrap());
    capture(&app.window, "invitation-qr-narrow-dark");
    app.window.visible_dialog().unwrap().close();
    until("QR closed", || app.qr.borrow().is_none());
    application
        .style_manager()
        .set_color_scheme(adw::ColorScheme::ForceLight);
    app.window.set_default_size(1080, 700);
    let qr = vnidrop_gnome::qr::InvitationQr::encode(transfer.ticket.as_ref().unwrap()).unwrap();
    let side = qr.width * 4;
    let pixels: Vec<_> = (0..side * side)
        .map(|i| qr.pixels[(i / side / 4) * qr.width + i % side / 4])
        .collect();
    let mut decoder = quircs::Quirc::default();
    let decoded = decoder
        .identify(side, side, &pixels)
        .next()
        .unwrap()
        .unwrap()
        .decode()
        .unwrap()
        .payload;
    assert_eq!(decoded, transfer.ticket.as_ref().unwrap().as_bytes());
    let scanned_ticket = String::from_utf8(decoded).unwrap();

    let receiver_profile = root.path().join("receiver");
    let destination = output.clone();
    let (done, completion) = mpsc::channel();
    let (shutdown_receiver, receiver_lifetime) = mpsc::channel::<bool>();
    let (receiver_ready, receiver_shared) = mpsc::channel();
    thread::spawn(move || {
        let receiver = Session::open(
            receiver_profile.to_str().unwrap().into(),
            vnidrop::CoreNetworkConfig {
                mode: vnidrop::CoreRelayMode::LocalOnly,
                relay_urls: vec![],
            },
        )
        .unwrap();
        receiver_ready.send(receiver.clone()).unwrap();
        let result = receiver.call(|core| {
            core.receive(
                scanned_ticket,
                destination.to_str().unwrap().into(),
                Some("Receiver".into()),
            )
        });
        done.send(result).unwrap();
        while let Ok(accept) = receiver_lifetime.recv_timeout(Duration::from_secs(60)) {
            if !accept {
                break;
            }
            let pending = receiver
                .call(|core| core.list_device_relationships())
                .unwrap()
                .into_iter()
                .find(|r| r.state == vnidrop::DeviceRelationshipState::PendingIncoming)
                .unwrap();
            receiver
                .call(|core| core.respond_to_device_pairing(pending.remote_endpoint_id, true))
                .unwrap();
        }
        receiver.close();
    });
    app.selected.replace(None);
    app.render_details();
    until("global approval banner", || {
        app.object::<adw::Banner>("requests").is_revealed()
    });
    application.activate_action("review-requests", None);
    assert_eq!(
        app.selected.borrow().as_ref(),
        Some(&(transfer.transfer_id, "send".into()))
    );
    let approve = button(&app.details, &|button| {
        button.label().as_deref() == Some(&text("button_approve"))
    })
    .unwrap();
    let alert = app
        .window
        .visible_dialog()
        .and_downcast::<adw::AlertDialog>()
        .expect("Review asks about the oldest request");
    assert_eq!(
        alert.heading().as_deref(),
        Some(text("linux_receive_request").as_str())
    );
    assert!(alert.body().starts_with("Receiver "), "{}", alert.body());
    assert_eq!(alert.default_response().as_deref(), Some("approve"));
    assert_eq!(alert.close_response(), "close");
    capture(&app.window, "approval-alert");
    alert.close();
    until("dismissal leaves the request pending", || {
        app.window.visible_dialog().is_none() && approve.has_focus()
    });
    render_window(&app.window);
    let scroll = approve
        .ancestor(gtk::ScrolledWindow::static_type())
        .unwrap();
    let bounds = approve.compute_bounds(&scroll).unwrap();
    assert!(
        bounds.y() >= 0.0 && bounds.y() + bounds.height() <= scroll.height() as f32,
        "Review must reveal the pending approval controls"
    );
    assert!(
        approve.has_focus(),
        "Review must focus the pending approval action"
    );
    let mut container = approve.parent();
    let mut highlighted = false;
    while let Some(widget) = container {
        highlighted |= widget.has_css_class("review-highlight");
        container = widget.parent();
    }
    assert!(highlighted, "Review must ring the receiver container");
    app.present_approval();
    let alert = app.window.visible_dialog().unwrap();
    // A refresh while the alert is open rebuilds the receiver rows; the answer must still land.
    app.detail_fingerprint.borrow_mut().clear();
    app.render_details();
    assert!(
        !approve.is_ancestor(&app.details),
        "the rows behind the alert were rebuilt"
    );
    activate_button(&alert, "button_approve");
    let received = RefCell::new(None);
    until("receiver completion", || {
        if let Ok(result) = completion.try_recv() {
            received.replace(Some(result));
        }
        received.borrow().is_some()
    });
    received.into_inner().unwrap().unwrap();
    assert_eq!(
        std::fs::read(output.join("résumé.txt")).unwrap(),
        b"GTK approval verified bytes"
    );
    until("approval banner dismissed", || {
        !app.object::<adw::Banner>("requests").is_revealed()
    });
    let receipt_started = Instant::now();
    let receipt_reported = Cell::new(false);
    until("sender delivery receipt", || {
        let snapshot = app.snapshot.borrow();
        let snapshot = snapshot.as_ref().unwrap();
        if receipt_started.elapsed() > Duration::from_secs(2) && !receipt_reported.replace(true) {
            eprintln!(
                "receipt: refreshing={}, busy={}, requests={:?}, events={:?}",
                app.refreshing.get(),
                app.busy.get(),
                snapshot
                    .requests
                    .iter()
                    .map(|r| &r.status)
                    .collect::<Vec<_>>(),
                snapshot
                    .events
                    .iter()
                    .map(|e| (&e.phase, &e.kind))
                    .collect::<Vec<_>>()
            );
        }
        !app.refreshing.get()
            && app.busy.get() == 0
            && snapshot.requests.iter().any(|request| {
                request.transfer_id == transfer.transfer_id && request.status == "completed"
            })
            && snapshot.events.iter().any(|event| {
                event.transfer_id == Some(transfer.transfer_id)
                    && event.kind == "receiver-completed"
            })
    });
    transfer_details_tests::receive_details_layout(&app);
    until("pairing eligibility", || {
        app.snapshot
            .borrow()
            .as_ref()
            .unwrap()
            .devices
            .list(glib::real_time() / 1000)
            .iter()
            .any(|d| d.needs_attention())
    });
    app.review_device_request();
    let device_view = app.devices.borrow().clone().unwrap();
    let eligible = device_view.editor.borrow().as_ref().unwrap().target.clone();
    render_window(&app.window);
    assert_eq!(device_view.selected.borrow().as_ref(), Some(&eligible.peer));
    assert!(app.window.visible_dialog().is_none());
    assert!(device_view
        .editor
        .borrow()
        .as_ref()
        .unwrap()
        .primary
        .borrow()
        .as_ref()
        .unwrap()
        .has_focus());
    capture(&app.window, "device-remember");
    app.show_transfers();
    assert!(app
        .snapshot
        .borrow()
        .as_ref()
        .unwrap()
        .devices
        .saved
        .is_empty());
    // Remember from Home: the decision must be reachable without the devices page.
    app.show_transfers();
    render_window(&app.window);
    activate_button(&app.transfer_list, "pairing_accept");
    until("outgoing pairing", || {
        app.snapshot
            .borrow()
            .as_ref()
            .unwrap()
            .devices
            .relationships
            .iter()
            .any(|r| r.state == vnidrop::DeviceRelationshipState::PendingOutgoing)
    });
    capture(&app.window, "devices-pending");
    shutdown_receiver.send(true).unwrap();
    until("mutually saved device", || {
        !app.snapshot
            .borrow()
            .as_ref()
            .unwrap()
            .devices
            .saved
            .is_empty()
    });
    let saved_device = app
        .snapshot
        .borrow()
        .as_ref()
        .unwrap()
        .devices
        .list(glib::real_time() / 1000)
        .into_iter()
        .find(|d| matches!(d.state, vnidrop_gnome::devices::DeviceState::Saved { .. }))
        .unwrap();
    app.open_device(&saved_device);
    device_view.show_management(&app);
    render_window(&app.window);
    let device_details = app
        .window
        .visible_dialog()
        .expect("device management dialog");
    let label = entry(&device_details, &text("saved_devices_label_title")).unwrap();
    label.set_text("  Research laptop  ");
    app.refresh();
    until("device refresh keeps label draft", || !app.refreshing.get());
    assert_eq!(label.text(), "  Research laptop  ");
    device_details.close();
    until("management closed", || {
        app.window.visible_dialog().is_none()
    });
    app.show_transfers();
    app.open_device(&saved_device);
    device_view.show_management(&app);
    render_window(&app.window);
    let device_details = app.window.visible_dialog().unwrap();
    assert_eq!(
        entry(&device_details, &text("saved_devices_label_title"))
            .unwrap()
            .text(),
        "  Research laptop  "
    );
    capture(&app.window, "device-management");
    activate_button(&device_details, "saved_devices_label_save");
    until("saved device label", || {
        app.snapshot.borrow().as_ref().unwrap().devices.saved[0]
            .local_label
            .as_deref()
            == Some("Research laptop")
    });
    until("management saved and closed", || {
        app.window.visible_dialog().is_none() && device_details.parent().is_none()
    });
    app.window.set_default_size(390, 700);
    until("narrow devices", || app.window.width() < 500);
    capture(&app.window, "devices-saved-narrow");
    let labeled = app
        .snapshot
        .borrow()
        .as_ref()
        .unwrap()
        .devices
        .list(glib::real_time() / 1000)
        .into_iter()
        .find(|d| d.peer == saved_device.peer)
        .unwrap();
    app.open_device(&labeled);
    device_view.show_management(&app);
    render_window(&app.window);
    let device_details = app.window.visible_dialog().unwrap();
    activate_button(&device_details, "saved_devices_block_action");
    until("block confirmation", || {
        app.window
            .visible_dialog()
            .is_some_and(|d| d.is::<adw::AlertDialog>())
    });
    capture(&app.window, "device-block-confirmation");
    render_window(&app.window);
    activate_button(&app.window.visible_dialog().unwrap(), "button_cancel");
    until("block cancelled", || app.window.visible_dialog().is_none());
    assert!(app
        .snapshot
        .borrow()
        .as_ref()
        .unwrap()
        .devices
        .blocked
        .is_empty());
    device_view.show_management(&app);
    render_window(&app.window);
    let device_details = app.window.visible_dialog().unwrap();
    activate_button(&device_details, "saved_devices_label_clear");
    until("cleared label", || {
        app.snapshot.borrow().as_ref().unwrap().devices.saved[0]
            .local_label
            .is_none()
    });
    until("cleared label closes management", || {
        app.window.visible_dialog().is_none()
    });
    app.show_transfers();
    assert!(!app.showing_devices.get());
    app.window.set_default_size(1080, 700);
    device_transfers_tests::native_saved_device_delivery(
        &app,
        receiver_shared
            .recv_timeout(Duration::from_secs(2))
            .unwrap(),
        root.path(),
    );
    shutdown_receiver.send(false).unwrap();

    let saved = app.snapshot.borrow().clone().unwrap();
    let mut fixture = saved.clone();
    let request = fixture
        .requests
        .iter_mut()
        .find(|request| request.transfer_id == transfer.transfer_id)
        .unwrap();
    let mut updated = (**request).clone();
    updated.status = "accepted".into();
    updated.completed_at = None;
    *request = updated.clone().into();
    let request = updated;
    let sample = |request_id, bytes| vnidrop::SenderProgress {
        transfer: vnidrop::TransferIdentity::Invitation {
            id: transfer.transfer_id,
        },
        receiver_key: vnidrop::receiver_progress_key(request.remote_endpoint_id.clone()),
        connection_id: 1,
        request_id,
        request_payload_bytes: bytes,
    };
    fixture.sender_progress = vec![sample(1, 13)];
    // Render recorded progress in a window without live callbacks racing the fixture.
    let preview = App::new(&application, root.path().join("progress-view"));
    preview.set_ready(true);
    preview
        .selected
        .replace(Some((transfer.transfer_id, "send".into())));
    preview.window.present();
    preview.snapshot.replace(Some(fixture.clone()));
    preview.render();
    let progress_root = preview.receiver_progress.borrow()[0].1.root.clone();
    let row = progress_root
        .ancestor(adw::ActionRow::static_type())
        .and_downcast::<adw::ActionRow>()
        .unwrap();
    // A sender sees activity, never a percentage: request bytes are not the whole transfer.
    assert_eq!(
        row.subtitle().as_deref(),
        Some(text("progress_sending").as_str())
    );
    fixture.sender_progress = vec![sample(2, 20)];
    preview.snapshot.replace(Some(fixture));
    preview.render();
    assert_eq!(
        preview.receiver_progress.borrow()[0].1.root,
        progress_root,
        "byte updates preserve detail controls"
    );
    assert_eq!(
        row.subtitle().as_deref(),
        Some(text("progress_sending").as_str())
    );
    let scroll = preview
        .details
        .ancestor(gtk::ScrolledWindow::static_type())
        .unwrap()
        .downcast::<gtk::ScrolledWindow>()
        .unwrap();
    scroll.vadjustment().set_value(scroll.vadjustment().upper());
    capture(&preview.window, "transfer-progress-wide");
    preview.window.set_default_size(390, 700);
    until("narrow progress", || preview.window.width() < 500);
    scroll.vadjustment().set_value(scroll.vadjustment().upper());
    capture(&preview.window, "transfer-progress-narrow");
    preview.snapshot.replace(Some(saved));
    preview.render();
    preview.show_activity(transfer.transfer_id, "send".into());
    capture(&preview.window, "transfer-activity-narrow");
    preview.window.visible_dialog().unwrap().close();
    until("activity closed", || preview.activity.borrow().is_none());
    transfer_details_tests::histories_remain_bounded(&preview);

    preview.show_qr(transfer.transfer_id);
    until("preview QR ready", || {
        preview
            .qr
            .borrow()
            .as_ref()
            .is_some_and(|qr| qr.ready.get())
    });
    {
        let mut snapshot = preview.snapshot.borrow_mut();
        let transfer = snapshot
            .as_mut()
            .unwrap()
            .transfers
            .iter_mut()
            .find(|t| t.transfer_id == transfer.transfer_id)
            .unwrap();
        let mut stopped = (**transfer).clone();
        stopped.status = "stopped".into();
        *transfer = stopped.into();
    }
    preview.render();
    until("stopped share dismisses QR", || {
        preview.qr.borrow().is_none()
    });
    preview.show_qr(transfer.transfer_id);
    assert!(preview.qr.borrow().is_none());
    {
        let mut snapshot = preview.snapshot.borrow_mut();
        let transfer = snapshot
            .as_mut()
            .unwrap()
            .transfers
            .iter_mut()
            .find(|t| t.transfer_id == transfer.transfer_id)
            .unwrap();
        let mut sharing = (**transfer).clone();
        sharing.status = "sharing".into();
        sharing.ticket = Some("a".repeat(2954));
        *transfer = sharing.into();
    }
    preview.show_qr(transfer.transfer_id);
    until("oversized QR fallback", || {
        preview
            .qr
            .borrow()
            .as_ref()
            .is_some_and(|qr| qr.ready.get())
    });
    capture(&preview.window, "invitation-qr-unavailable");
    preview.window.visible_dialog().unwrap().close();
    until("fallback closed", || preview.qr.borrow().is_none());
    navigation_tests::review_routes_to_the_pending_decision(&preview);
    navigation_tests::notification_routes_after_modal_closes(&preview);
    navigation_tests::history_lists_finished_transfers_and_returns(&preview);
    preview.window.destroy();

    app.window.set_default_size(390, 700);
    until("narrow window", || app.window.width() < 420);
    application
        .style_manager()
        .set_color_scheme(adw::ColorScheme::ForceDark);
    assert!(application.style_manager().is_dark());
    app.dispatch(
        move |session| session.call(|core| core.cancel_transfer(transfer.transfer_id)),
        |app, result| {
            result.unwrap();
            app.refresh();
        },
    );
    until("share stopped", || {
        app.busy.get() == 0
            && app
                .snapshot
                .borrow()
                .as_ref()
                .is_some_and(|s| !s.has_obligations())
    });
    app.request_close();
    until("window closed", || !app.window.is_visible());
    assert!(app.session.borrow().is_none());
    settings_ui_tests::settings_restart_and_preview_workflow(root.path());
    reporting_ui_tests::report_failure_retry_and_receipt(root.path());
}
