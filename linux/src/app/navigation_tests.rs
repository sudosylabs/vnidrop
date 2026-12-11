use super::*;

fn assert_review_visible(app: &Rc<App>, button: &gtk::Button) {
    render_window(&app.window);
    let scroll = button.ancestor(gtk::ScrolledWindow::static_type()).unwrap();
    let bounds = button.compute_bounds(&scroll).unwrap();
    assert!(
        bounds.y() >= 0.0 && bounds.y() + bounds.height() <= scroll.height() as f32,
        "Review must bring the decision into the visible scroll area"
    );
    assert!(button.has_focus(), "Review must focus the decision");
}

pub(super) fn review_routes_to_the_pending_decision(app: &Rc<App>) {
    let mut snapshot = app.snapshot.borrow().clone().unwrap();
    let mut oldest = (*snapshot.requests[0]).clone();
    oldest.id = "oldest-pending".into();
    oldest.status = "requested".into();
    oldest.requested_at = 1;
    let mut newer = oldest.clone();
    newer.id = "newer-pending".into();
    newer.requested_at = 2;
    snapshot.requests = vec![newer.into(), oldest.clone().into()];
    app.snapshot.replace(Some(snapshot));
    app.show_devices();
    app.window.set_default_size(390, 700);
    until("narrow review route", || app.window.width() < 500);
    app.review_transfer_request();
    assert!(!app.showing_devices.get());
    assert_eq!(
        app.selected.borrow().as_ref(),
        Some(&(oldest.transfer_id, "send".into()))
    );
    let approve = app.review_actions.borrow().get(&oldest.id).unwrap().clone();
    assert_review_visible(app, &approve);
    let mut card = approve.parent().unwrap();
    while !card.has_css_class("review-target") {
        card = card.parent().unwrap();
    }
    assert!(
        card.has_css_class("review-highlight"),
        "Review must ring the receiver container"
    );
    assert!(
        card.parent()
            .is_some_and(|list| list.has_css_class("boxed-list")),
        "Receivers share one boxed list"
    );
    let scroll = card.ancestor(gtk::ScrolledWindow::static_type()).unwrap();
    let bounds = card.compute_bounds(&scroll).unwrap();
    assert!(
        bounds.y() >= 0.0 && bounds.y() + bounds.height() <= scroll.height() as f32,
        "Review must reveal the whole receiver container, including its ring"
    );
    capture(&app.window, "review-transfer-narrow");
    app.application
        .style_manager()
        .set_color_scheme(adw::ColorScheme::ForceDark);
    capture(&app.window, "review-transfer-narrow-dark");
    app.application
        .style_manager()
        .set_color_scheme(adw::ColorScheme::ForceLight);
    app.render();
    assert_review_visible(app, &approve);

    let peer = "pending-device-fixture";
    {
        let mut snapshot = app.snapshot.borrow_mut();
        let devices = &mut snapshot.as_mut().unwrap().devices;
        devices.relationships.push(vnidrop::DeviceRelationship {
            remote_endpoint_id: peer.into(),
            state: vnidrop::DeviceRelationshipState::PendingIncoming,
            generation: 1,
            minimum_protocol_version: 2,
            created_at: 1,
            updated_at: 1,
            remote_display_name: None,
            remote_platform: vnidrop::DevicePlatform::Unknown,
        });
    }
    app.review_device_request();
    let view = app.devices.borrow().clone().unwrap();
    assert!(app.split.is_collapsed());
    assert!(app.split.shows_content());
    assert_eq!(view.selected.borrow().as_deref(), Some(peer));
    let allow = view
        .editor
        .borrow()
        .as_ref()
        .unwrap()
        .primary
        .borrow()
        .clone()
        .unwrap();
    assert_review_visible(app, &allow);
    assert!(app.window.visible_dialog().is_none());
    capture(&app.window, "review-device-narrow");
    app.split.set_show_content(false);
    render_window(&app.window);
    assert_eq!(view.selected.borrow().as_deref(), Some(peer));
    capture(&app.window, "devices-list-narrow");
    app.review_device_request();
    assert_review_visible(app, &allow);
    app.window.set_default_size(1080, 700);
    until("wide review route", || app.window.width() > 900);
    assert!(!app.split.is_collapsed());
    app.review_device_request();
    assert_review_visible(app, &allow);
    capture(&app.window, "devices-page-wide");
    assert_eq!(
        action_row(&view.device_details, &text("device_id_label"))
            .and_then(|row| row.subtitle())
            .as_deref(),
        Some(vnidrop_gnome::devices::grouped_id(peer).as_str()),
        "the device page shows its grouped identity"
    );
    assert!(button(&view.device_details, &|b| b.label().as_deref()
        == Some(&text("button_copy")))
    .is_some());
    assert_eq!(
        app.content_nav
            .visible_page()
            .and_then(|page| page.tag())
            .as_deref(),
        Some("detail"),
        "a device opens on the pushed page"
    );
    assert_eq!(
        app.object::<adw::WindowTitle>("detail_title").title(),
        text("saved_devices_unnamed")
    );
    view.show_overview(app, false);
    render_window(&app.window);
    assert!(view.selected.borrow().is_none());
    assert_eq!(app.sidebar.selected(), super::super::sidebar::DEVICES);
    assert_eq!(
        app.content_nav
            .visible_page()
            .and_then(|page| page.tag())
            .as_deref(),
        Some("home"),
        "the overview pops the device page"
    );
    assert_eq!(
        app.object::<gtk::Stack>("home_stack")
            .visible_child_name()
            .as_deref(),
        Some("devices")
    );
    let allow = button(&view.details, &|b| {
        b.label().as_deref() == Some(&text("pairing_accept"))
    })
    .expect("overview offers inline decisions");
    assert!(allow.has_css_class("suggested-action"));
    assert!(button(&view.details, &|b| {
        b.label().as_deref() == Some(&text("saved_devices_decline_action"))
    })
    .is_some());
    capture(&app.window, "devices-overview-wide");
    app.show_transfers();
    assert_eq!(
        app.object::<gtk::Stack>("content_stack")
            .visible_child_name()
            .as_deref(),
        Some("transfer")
    );
    assert!(!app.object::<gtk::Button>("manage_device").is_visible());
    app.show_devices();
    let snapshot = app.snapshot.borrow().clone().unwrap();
    app.snapshot.borrow_mut().as_mut().unwrap().devices = Default::default();
    app.show_devices();
    render_window(&app.window);
    let empty = view
        .details
        .first_child()
        .and_downcast::<adw::StatusPage>()
        .expect("empty Devices page");
    assert_eq!(empty.title(), text("linux_no_saved_devices"));
    assert_eq!(
        empty.width(),
        view.details.width(),
        "Empty state spans the Devices page"
    );
    capture(&app.window, "devices-empty-wide");
    app.application
        .style_manager()
        .set_color_scheme(adw::ColorScheme::ForceDark);
    capture(&app.window, "devices-empty-wide-dark");
    app.application
        .style_manager()
        .set_color_scheme(adw::ColorScheme::ForceLight);
    app.window.set_default_size(390, 700);
    until("narrow empty devices", || app.window.width() < 500);
    capture(&app.window, "devices-empty-narrow");
    app.snapshot.replace(Some(snapshot));
}

pub(super) fn notification_routes_after_modal_closes(app: &Rc<App>) {
    use vnidrop_gnome::notifications::Target;
    let saved = app.snapshot.borrow().clone().unwrap();
    let mut fixture = saved.clone();
    let mut request = (*fixture.requests[0]).clone();
    request.status = "requested".into();
    fixture.requests[0] = request.clone().into();
    app.snapshot.replace(Some(fixture));
    app.show_devices();
    let (dialog, _, _) = super::super::dialogs::content("linux_about");
    dialog.present(Some(&app.window));
    render_window(&app.window);
    let target = serde_json::to_string(&Target::Transfer(
        request.transfer_id,
        "send".into(),
        Some(request.id.clone()),
    ))
    .unwrap()
    .to_variant();
    app.application
        .activate_action("notification-open", Some(&target));
    app.open_notification_target();
    assert!(app.notification_target.borrow().is_some());
    dialog.close();
    until("notification target after modal", || {
        app.notification_target.borrow().is_none()
    });
    render_window(&app.window);
    assert_eq!(
        *app.selected.borrow(),
        Some((request.transfer_id, "send".into()))
    );
    assert!(app
        .review_actions
        .borrow()
        .get(&request.id)
        .unwrap()
        .has_focus());
    app.snapshot.replace(Some(saved));
    app.render();
}

pub(super) fn empty_shell_and_shortcuts(app: &Rc<App>) {
    assert_eq!(
        app.object::<gtk::Stack>("root")
            .visible_child_name()
            .as_deref(),
        Some("main")
    );
    assert_eq!(app.sidebar.items().n_items(), 2);
    assert_eq!(app.sidebar.selected(), super::super::sidebar::TRANSFERS);
    let home = app.object::<gtk::Stack>("home_stack");
    assert_eq!(home.visible_child_name().as_deref(), Some("empty"));
    assert!(app.object::<adw::StatusPage>("empty").is_mapped());
    assert!(!app.object::<adw::Banner>("requests").is_revealed());
    capture(&app.window, "transfers-empty");
    // The drop page replaces the list; it is never drawn over it.
    app.set_dropping(true);
    render_window(&app.window);
    assert_eq!(home.visible_child_name().as_deref(), Some("drop"));
    assert!(app.object::<adw::StatusPage>("drop_zone").is_mapped());
    assert!(!app.object::<adw::StatusPage>("empty").is_mapped());
    capture(&app.window, "transfers-drop");
    app.set_dropping(false);
    render_window(&app.window);
    assert_eq!(home.visible_child_name().as_deref(), Some("empty"));
    assert!(!app.object::<adw::StatusPage>("drop_zone").is_mapped());
    let menu = app.object::<gtk::MenuButton>("menu").menu_model().unwrap();
    let actions: Vec<_> = (0..menu.n_items())
        .map(|i| {
            menu.item_attribute_value(i, gio::MENU_ATTRIBUTE_ACTION, None)
                .and_then(|v| v.get::<String>())
                .unwrap()
        })
        .collect();
    assert_eq!(
        actions,
        ["app.preferences", "app.keyboard-shortcuts", "app.about"]
    );
    assert_eq!(
        app.application
            .accels_for_action("app.send-folder")
            .iter()
            .map(gtk::accelerator_parse)
            .collect::<Vec<_>>(),
        [gtk::accelerator_parse("<Primary><Shift>n")]
    );
    app.application.activate_action("keyboard-shortcuts", None);
    until("shortcuts dialog", || {
        app.window
            .visible_dialog()
            .is_some_and(|d| d.is::<adw::ShortcutsDialog>())
    });
    capture(&app.window, "shortcuts");
    app.window.visible_dialog().unwrap().close();
    until("shortcuts closed", || app.window.visible_dialog().is_none());
}

pub(super) fn sidebar_lists_active_transfer(app: &Rc<App>, transfer_id: u64) {
    let key = (transfer_id, "send".to_string());
    let heading = app
        .transfer_list
        .first_child()
        .and_downcast::<gtk::Label>()
        .unwrap();
    assert_eq!(heading.label(), text("linux_section_in_progress"));
    let row = app
        .rows
        .borrow()
        .iter()
        .find(|row| row.key == key)
        .map(|row| (row.row.clone(), row.title.label()))
        .unwrap();
    assert_eq!(row.1, "Research notes");
    assert!(row
        .0
        .parent()
        .is_some_and(|list| list.has_css_class("boxed-list")));
    app.render();
    assert_eq!(app.sidebar.selected(), super::super::sidebar::TRANSFERS);
    let page = || {
        app.content_nav
            .visible_page()
            .and_then(|page| page.tag())
            .map(String::from)
    };
    assert_eq!(page().as_deref(), Some("detail"));
    app.content_nav.pop();
    assert_eq!(
        app.selected.borrow().as_ref(),
        None,
        "Back clears the selection"
    );
    assert_eq!(page().as_deref(), Some("home"));
    capture(&app.window, "transfers-list-wide");
    row.0.activate();
    assert_eq!(app.selected.borrow().as_ref(), Some(&key));
    assert_eq!(page().as_deref(), Some("detail"));
}
