use super::*;
use crate::app::background::{request, PORTAL_PATH};
use glib::{variant::ObjectPath, Variant};
use vnidrop_gnome::{
    background::{Answer, Question},
    presentation::ReceiverStatus,
};

const PORTAL_XML: &str = r#"<node><interface name="org.freedesktop.portal.Background">
  <method name="RequestBackground">
    <arg type="s" name="parent_window" direction="in"/>
    <arg type="a{sv}" name="options" direction="in"/>
    <arg type="o" name="handle" direction="out"/>
  </method>
</interface></node>"#;

fn application(name: &str) -> adw::Application {
    let application = adw::Application::builder()
        .application_id(std::format!("com.vnidrop.VniDrop.{name}"))
        .flags(gio::ApplicationFlags::NON_UNIQUE)
        .build();
    application.register(None::<&gio::Cancellable>).unwrap();
    application
}

/// Adds a saved device named Studio, as after pairing.
fn save_studio(snapshot: &mut vnidrop_gnome::session::Snapshot) {
    snapshot.devices.saved.push(vnidrop::SavedDevice {
        endpoint_id: "studio".into(),
        local_label: Some("Studio".into()),
        remote_display_name: None,
        remote_platform: vnidrop::DevicePlatform::Unknown,
        remote_form_factor: vnidrop::DeviceFormFactor::Unknown,
        created_at: 1,
        last_authenticated_at: None,
    });
    snapshot
        .devices
        .relationships
        .push(vnidrop::DeviceRelationship {
            remote_endpoint_id: "studio".into(),
            state: vnidrop::DeviceRelationshipState::Saved,
            generation: 1,
            minimum_protocol_version: 2,
            created_at: 1,
            updated_at: 1,
            remote_display_name: None,
            remote_platform: vnidrop::DevicePlatform::Unknown,
            remote_form_factor: vnidrop::DeviceFormFactor::Unknown,
        });
}

fn open_session(profile: &std::path::Path) -> Arc<Session> {
    Session::open(
        profile.to_str().unwrap().to_owned(),
        vnidrop::CoreNetworkConfig {
            mode: vnidrop::CoreRelayMode::LocalOnly,
            relay_urls: vec![],
        },
    )
    .unwrap()
}

/// The desktop's answer decides, and it arrives as a signal after the call returns.
#[gtk::test]
fn the_background_portal_answer_is_followed() {
    let connection = gio::bus_get_sync(gio::BusType::Session, None::<&gio::Cancellable>).unwrap();
    // A desktop's real portal can own the portal name, so the stand-in answers at its own.
    let portal = connection.unique_name().unwrap();
    let reply = Rc::new(Cell::new((0u32, true)));
    let asked = Rc::new(RefCell::new(String::new()));
    let (answer, reason) = (reply.clone(), asked.clone());
    let interface = gio::DBusNodeInfo::for_xml(PORTAL_XML)
        .unwrap()
        .lookup_interface("org.freedesktop.portal.Background")
        .unwrap();
    let registration = connection
        .register_object(PORTAL_PATH, &interface)
        .method_call(move |connection, sender, _, _, _, parameters, invocation| {
            let (_, options) = parameters
                .get::<(String, HashMap<String, Variant>)>()
                .unwrap();
            reason.replace(options["reason"].get::<String>().unwrap());
            assert_eq!(options["autostart"].get::<bool>(), Some(false));
            let token = options["handle_token"].get::<String>().unwrap();
            let path = std::format!(
                "{PORTAL_PATH}/request/{}/{token}",
                sender.unwrap().trim_start_matches(':').replace('.', "_")
            );
            let handle = ObjectPath::try_from(path.clone()).unwrap();
            invocation.return_value(Some(&(handle,).to_variant()));
            let (code, background) = answer.get();
            let results = HashMap::from([("background", background.to_variant())]);
            connection
                .emit_signal(
                    None,
                    &path,
                    "org.freedesktop.portal.Request",
                    "Response",
                    Some(&(code, results).to_variant()),
                )
                .unwrap();
        })
        .build()
        .unwrap();
    for (answer, expected) in [((0, true), true), ((0, false), false), ((1, true), false)] {
        reply.set(answer);
        let result = Rc::new(Cell::new(None));
        let (done, connection, portal) = (result.clone(), connection.clone(), portal.clone());
        glib::spawn_future_local(
            async move { done.set(Some(request(&connection, &portal).await)) },
        );
        until("portal answer", || result.get().is_some());
        assert_eq!(result.get(), Some(expected), "portal answered {answer:?}");
    }
    assert_eq!(*asked.borrow(), text("linux_background_portal_reason"));
    connection.unregister_object(registration).unwrap();
}

#[gtk::test]
fn docks_hear_progress_for_this_application_and_when_it_ends() {
    adw::init().unwrap();
    let application = application("DockTest");
    let app = App::new(&application, tempfile::tempdir().unwrap().path().into());
    let connection = gio::bus_get_sync(gio::BusType::Session, None::<&gio::Cancellable>).unwrap();
    let heard: Rc<RefCell<Vec<(String, f64, bool)>>> = Rc::default();
    let updates = heard.clone();
    let _subscription = connection.subscribe_to_signal(
        None,
        Some("com.canonical.Unity.LauncherEntry"),
        Some("Update"),
        None,
        None,
        gio::DBusSignalFlags::NONE,
        move |signal| {
            let (id, values) = signal
                .parameters
                .get::<(String, HashMap<String, Variant>)>()
                .unwrap();
            updates.borrow_mut().push((
                id,
                values["progress"].get().unwrap(),
                values["progress-visible"].get().unwrap(),
            ));
        },
    );
    app.set_dock_progress(Some(61));
    app.set_dock_progress(None);
    until("dock signals", || heard.borrow().len() == 2);
    let id = "application://com.vnidrop.VniDrop.DockTest.desktop".to_owned();
    assert_eq!(
        *heard.borrow(),
        [(id.clone(), 0.61, true), (id, 0.0, false)]
    );
    app.window.destroy();
}

#[gtk::test]
fn a_closed_window_keeps_sharing_and_answers_from_the_notification() {
    adw::init().unwrap();
    let application = application("BackgroundTest");
    let root = tempfile::tempdir().unwrap();
    let session = open_session(&root.path().join("sender"));
    let app = App::new(&application, root.path().join("sender"));
    app.session.replace(Some(session.clone()));
    app.preferences.borrow_mut().run_in_background = true;
    app.window.present();
    let source = root.path().join("notes.txt");
    std::fs::write(&source, b"sent while the window is closed").unwrap();
    let share = session
        .call(|core| {
            core.share_files(
                vnidrop_gnome::draft::sources(vec![source]).unwrap(),
                vnidrop::ShareMetadataInput {
                    transfer_id: 77,
                    transfer_name: Some("Notes".into()),
                    sender_name: None,
                    access_mode: vnidrop::TransferAccessMode::ApprovalRequired,
                },
            )
        })
        .unwrap();

    app.window.close();
    until("window hidden", || !app.window.is_visible());
    assert!(!app.closing.get() && !app.confirming_close.get());
    assert!(session.has_obligations().unwrap(), "the share must go on");

    // A stale button never answers; it opens the window to show what is true now.
    app.answer_notification(Answer {
        question: Question::Receiver("gone".into()),
        accepted: true,
    });
    assert!(app.window.is_visible());
    app.window.close();
    until("window hidden again", || !app.window.is_visible());

    let receiver = open_session(&root.path().join("receiver"));
    let output = root.path().join("output");
    std::fs::create_dir_all(&output).unwrap();
    let (peer, folder) = (receiver.clone(), output.to_str().unwrap().to_owned());
    let worker = thread::spawn(move || {
        peer.call(|core| core.receive(share.ticket, folder, Some("Other device".into())))
    });
    until("request while closed", || {
        app.refresh();
        app.snapshot.borrow().as_ref().is_some_and(|s| {
            s.requests
                .iter()
                .any(|r| r.delivery == ReceiverStatus::Requested)
        })
    });
    let id = app.snapshot.borrow().as_ref().unwrap().requests[0]
        .id
        .clone();
    let answer = Answer {
        question: Question::Receiver(id),
        accepted: true,
    };
    // Through the action, as the desktop sends it.
    application.activate_action(
        "notification-answer",
        Some(&serde_json::to_string(&answer).unwrap().to_variant()),
    );
    until("received after approval", || worker.is_finished());
    worker.join().unwrap().unwrap();
    assert_eq!(
        std::fs::read(output.join("notes.txt")).unwrap(),
        b"sent while the window is closed"
    );
    assert!(
        !app.window.is_visible(),
        "answering must not open the window"
    );
    receiver.close();

    // Quit still asks first, and it needs the window to ask.
    app.request_close();
    until("quit confirmation", || {
        app.window.visible_dialog().is_some()
    });
    assert!(app.window.is_visible());
    app.window.visible_dialog().unwrap().force_close();
    until("dismissed quit confirmation", || {
        !app.confirming_close.get()
    });
    session.close();
    app.window.destroy();
}

#[gtk::test]
fn files_dropped_on_a_saved_device_are_addressed_to_it() {
    adw::init().unwrap();
    let application = application("DropDeviceTest");
    let root = tempfile::tempdir().unwrap();
    let session = open_session(&root.path().join("profile"));
    let app = App::new(&application, root.path().join("profile"));
    app.session.replace(Some(session.clone()));
    let mut snapshot = session.snapshot().unwrap();
    save_studio(&mut snapshot);
    app.snapshot.replace(Some(snapshot));
    app.object::<gtk::Stack>("root")
        .set_visible_child_name("main");
    app.window.present();
    app.set_dropping(true);
    let list = app.object::<gtk::Box>("drop_devices");
    let row = action_row(&list, "Studio").expect("a drop place for the saved device");
    until("drop page", || row.is_mapped());
    render_window(&app.window);
    capture(&app.window, "drop-devices");

    let file = root.path().join("photo.jpg");
    std::fs::write(&file, b"photo").unwrap();
    let files = gtk::gdk::FileList::from_array(&[gio::File::for_path(&file)]).to_value();
    let files = glib::BoxedValue(files);
    let target = row
        .observe_controllers()
        .iter::<glib::Object>()
        .filter_map(|c| c.ok().and_downcast::<gtk::DropTarget>())
        .next()
        .unwrap();
    assert!(target.emit_by_name::<bool>("drop", &[&files, &5.0f64, &5.0f64]));
    assert!(!app.dropping.get());
    let dialog = app.window.visible_dialog().expect("send review");
    // Sending to a device says Send; a new share for anyone says Create Invitation.
    assert!(button(&dialog, &|b| b.label().as_deref()
        == Some(&text("send_title")))
    .is_some());
    dialog.force_close();
    session.close();
    app.window.destroy();
}

#[gtk::test]
fn home_shows_an_interrupted_direct_transfer_and_resumes_it() {
    adw::init().unwrap();
    let application = application("HomeDirectTest");
    let root = tempfile::tempdir().unwrap();
    let session = open_session(&root.path().join("profile"));
    let app = App::new(&application, root.path().join("profile"));
    app.session.replace(Some(session.clone()));
    let show = |state: vnidrop::TargetedTransferState, verified_bytes: u64| {
        let mut snapshot = session.snapshot().unwrap();
        save_studio(&mut snapshot);
        snapshot.targeted.push(vnidrop::TargetedTransfer {
            id: "direct".into(),
            role: vnidrop::TargetedTransferRole::Receiver,
            sender_endpoint_id: "studio".into(),
            receiver_endpoint_id: "here".into(),
            manifest_id: "manifest".into(),
            transfer_name: "Holiday.zip".into(),
            file_count: 1,
            total_size: 1_000,
            verified_bytes,
            state,
            created_at: 1,
            updated_at: 1,
        });
        app.snapshot.replace(Some(snapshot));
        app.render();
    };
    app.object::<gtk::Stack>("root")
        .set_visible_child_name("main");
    app.window.present();
    show(vnidrop::TargetedTransferState::Interrupted, 180);
    let (row, resume) = {
        let rows = app.direct_rows.borrow();
        assert_eq!(rows.len(), 1, "Home lists the interrupted transfer");
        let line = &rows[0].row;
        assert_eq!(line.title.label(), "Holiday.zip");
        assert!(line
            .subtitle
            .label()
            .starts_with(&text("progress_interrupted")));
        assert!(line.bar.is_visible());
        (line.row.clone(), rows[0].resume.clone())
    };
    until("interrupted row", || row.is_mapped());
    render_window(&app.window);
    capture(&app.window, "home-interrupted-direct");
    assert!(resume.is_visible());

    // Resuming happens in the same row, which then shows the transfer going on.
    show(vnidrop::TargetedTransferState::Transferring, 400);
    assert_eq!(app.direct_rows.borrow()[0].row.row, row);
    assert!(!resume.is_visible());

    show(vnidrop::TargetedTransferState::Completed, 1_000);
    assert!(app.direct_rows.borrow().is_empty());

    show(vnidrop::TargetedTransferState::Interrupted, 400);
    let (row, resume) = {
        let rows = app.direct_rows.borrow();
        (rows[0].row.row.clone(), rows[0].resume.clone())
    };
    row.parent()
        .and_downcast::<gtk::ListBox>()
        .unwrap()
        .emit_by_name::<()>("row-activated", &[&row]);
    let view = app.devices.borrow().clone().unwrap();
    assert_eq!(view.selected.borrow().as_deref(), Some("studio"));

    resume.emit_clicked();
    until("resume sent for this transfer", || {
        app.targeted_busy.borrow().contains("direct")
    });
    until("resume answered", || {
        !app.targeted_busy.borrow().contains("direct")
    });
    session.close();
    app.window.destroy();
}
