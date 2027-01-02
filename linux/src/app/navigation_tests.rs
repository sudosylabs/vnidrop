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
    oldest.receiver_name = Some("A & <b>B".into());
    let mut newer = oldest.clone();
    newer.id = "newer-pending".into();
    newer.requested_at = 2;
    snapshot.requests = vec![newer.into(), oldest.clone().into()];
    app.snapshot.replace(Some(snapshot));
    app.render();
    let banner = app.object::<adw::Banner>("requests");
    assert!(
        !banner.uses_markup() && banner.title().contains("A & <b>B"),
        "peer names are shown as text, not parsed as markup"
    );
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
            remote_form_factor: vnidrop::DeviceFormFactor::Unknown,
        });
    }
    app.review_device_request();
    let view = app.devices.borrow().clone().unwrap();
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
    app.window.set_default_size(460, 620);
    until("default review route", || app.window.width() > 420);
    app.review_device_request();
    assert_review_visible(app, &allow);
    capture(&app.window, "devices-page-wide");
    assert_eq!(
        action_row(&view.device_details, &text("device_id_label"))
            .and_then(|row| row.subtitle())
            .as_deref(),
        Some(peer),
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
        text("saved_devices_unknown"),
        "a device that is not saved is never called a saved device"
    );
    app.content_nav.pop();
    render_window(&app.window);
    assert!(view.selected.borrow().is_none());
    assert!(!app.showing_devices.get());
    assert_eq!(
        app.content_nav
            .visible_page()
            .and_then(|page| page.tag())
            .as_deref(),
        Some("home"),
        "Back from a device returns to Home"
    );
    // Home is the only list of devices, so a pending decision must be answerable there.
    let allow = button(&app.transfer_list, &|b| {
        b.label().as_deref() == Some(&text("pairing_accept"))
    })
    .expect("Home offers the pairing decision inline");
    assert!(allow.has_css_class("suggested-action"));
    assert!(button(&app.transfer_list, &|b| {
        b.label().as_deref() == Some(&text("saved_devices_decline_action"))
    })
    .is_some());
    capture(&app.window, "home-needs-attention-wide");
    // In a compact window the intro shrinks so the decision is in view without scrolling.
    let hero = app.transfer_list.first_child().unwrap();
    assert!(hero.widget_name() == "home_hero" && hero.has_css_class("compact"));
    let size = (app.window.default_width(), app.window.default_height());
    app.window.set_default_size(390, 700);
    until("compact window", || app.window.width() < 420);
    render_window(&app.window);
    let scroll = allow.ancestor(gtk::ScrolledWindow::static_type()).unwrap();
    let bounds = allow.compute_bounds(&scroll).unwrap();
    assert!(
        bounds.y() >= 0.0 && bounds.y() + bounds.height() <= scroll.height() as f32,
        "the pairing decision is above the fold on a compact Home"
    );
    capture(&app.window, "home-needs-attention-narrow");
    app.window.set_default_size(size.0, size.1);
    until("restored window", || app.window.width() >= size.0.min(420));
    app.show_transfers();
    assert_eq!(
        app.object::<gtk::Stack>("content_stack")
            .visible_child_name()
            .as_deref(),
        Some("transfer")
    );
    assert!(!app.object::<gtk::Button>("manage_device").is_visible());
}

pub(super) fn notification_routes_after_modal_closes(app: &Rc<App>) {
    use vnidrop_gnome::notifications::Target;
    let saved = app.snapshot.borrow().clone().unwrap();
    let mut fixture = saved.clone();
    let mut request = (*fixture.requests[0]).clone();
    request.status = "requested".into();
    fixture.requests[0] = request.clone().into();
    app.snapshot.replace(Some(fixture));
    let (dialog, _, _) = super::super::dialogs::content("linux_about");
    super::dialogs::present(&dialog, &app.window);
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
    let home = app.object::<gtk::Stack>("home_stack");
    assert_eq!(home.visible_child_name().as_deref(), Some("list"));
    assert!(button(&app.transfer_list, &|b| b.label().as_deref()
        == Some(&text("linux_send_files_ellipsis")))
    .is_some_and(|b| b.is_mapped() && b.has_css_class("suggested-action")));
    assert!(!app.object::<adw::Banner>("requests").is_revealed());
    let style = app.application.style_manager();
    let original = style.color_scheme();
    for (scheme, name, expected) in [
        (
            adw::ColorScheme::ForceLight,
            "transfers-empty",
            0xFF6226D9_u32,
        ),
        (
            adw::ColorScheme::ForceDark,
            "transfers-empty-dark",
            0xFFC5A8FF_u32,
        ),
    ] {
        style.set_color_scheme(scheme);
        let texture = render_window(&app.window);
        let stride = texture.width() as usize * 4;
        let mut pixels = vec![0; stride * texture.height() as usize];
        texture.download(&mut pixels, stride);
        // GDK downloads opaque pixels as native-endian ARGB32.
        assert!(
            pixels
                .as_chunks::<4>()
                .0
                .iter()
                .filter(|pixel| **pixel == expected.to_ne_bytes())
                .count()
                > 200,
            "Landing mark missing or wrong colour in {name}"
        );
        capture(&app.window, name);
    }
    style.set_color_scheme(original);
    // The drop page replaces the list; it is never drawn over it.
    app.set_dropping(true);
    render_window(&app.window);
    assert_eq!(home.visible_child_name().as_deref(), Some("drop"));
    assert!(app.object::<adw::StatusPage>("drop_zone").is_mapped());
    assert!(!app.transfer_list.is_mapped());
    capture(&app.window, "transfers-drop");
    app.set_dropping(false);
    render_window(&app.window);
    assert_eq!(home.visible_child_name().as_deref(), Some("list"));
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
        .and_then(|hero| hero.next_sibling())
        .and_downcast::<gtk::Label>()
        .unwrap();
    assert_eq!(heading.label(), text("transfers_section_active"));
    let row = app
        .rows
        .borrow()
        .iter()
        .find(|row| row.key == key)
        .map(|row| (row.row.clone(), row.title.label()))
        .unwrap();
    assert_eq!(row.1, "résumé.txt");
    assert!(row
        .0
        .parent()
        .is_some_and(|list| list.has_css_class("boxed-list")));
    app.render();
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

pub(super) fn history_lists_finished_transfers_and_returns(app: &Rc<App>) {
    let saved = app.snapshot.borrow().clone();
    let base = (*saved.as_ref().unwrap().transfers[0]).clone();
    let stored = |id: u64, direction: &str, status: &str, updated_at: i64| {
        let mut transfer = base.clone();
        transfer.transfer_id = id;
        transfer.local_id = std::format!("{direction}:{id}");
        transfer.direction = direction.into();
        transfer.status = status.into();
        transfer.updated_at = updated_at;
        transfer.transfer_name = Some(std::format!("History {id}"));
        vnidrop_gnome::presentation::InvitationTransfer::from(transfer)
    };
    let page = || {
        app.content_nav
            .visible_page()
            .and_then(|page| page.tag())
            .map(String::from)
    };
    let set = |transfers: Vec<vnidrop_gnome::presentation::InvitationTransfer>| {
        app.snapshot.borrow_mut().as_mut().unwrap().transfers = transfers;
        app.render();
    };
    set(vec![
        stored(901, "send", "sharing", 90),
        stored(902, "receive", "done", 10),
        stored(903, "send", "failed", 40),
    ]);
    app.content_nav.pop_to_tag("home");
    app.show_history();
    assert_eq!(
        page().as_deref(),
        Some("history"),
        "History is pushed above Home"
    );
    let rows: Vec<_> = app
        .history_rows
        .borrow()
        .iter()
        .map(|row| {
            (
                row.key.clone(),
                row.arrow.icon_name().map(String::from),
                row.arrow.has_css_class("error"),
            )
        })
        .collect();
    assert_eq!(
        rows,
        [
            (
                (903, "send".into()),
                Some("vnidrop-arrow-up-symbolic".into()),
                true
            ),
            (
                (902, "receive".into()),
                Some("vnidrop-arrow-down-symbolic".into()),
                false
            ),
        ],
        "History lists finished transfers newest first, the failed one with a red arrow"
    );
    let theme = gtk::IconTheme::for_display(&WidgetExt::display(&app.window));
    for icon in ["vnidrop-arrow-up-symbolic", "vnidrop-arrow-down-symbolic"] {
        assert!(
            theme.has_icon(icon),
            "{icon} ships in the app's icon resources"
        );
    }
    capture(&app.window, "history");

    app.history_rows.borrow()[0].row.activate();
    render_window(&app.window);
    assert_eq!(
        page().as_deref(),
        Some("detail"),
        "a History row opens its transfer"
    );
    app.content_nav.pop();
    render_window(&app.window);
    assert_eq!(
        page().as_deref(),
        Some("history"),
        "Back from a transfer returns to History"
    );

    app.selected.replace(Some((902, "receive".into())));
    app.show_transfers();
    assert_eq!(page().as_deref(), Some("detail"));
    set(vec![stored(903, "send", "failed", 40)]);
    assert_eq!(
        page().as_deref(),
        Some("history"),
        "a transfer removed while open closes back to History"
    );

    set(vec![stored(901, "send", "sharing", 90)]);
    assert_eq!(
        app.object::<gtk::Stack>("history_stack")
            .visible_child_name()
            .as_deref(),
        Some("empty"),
        "a running share is not History"
    );
    capture(&app.window, "history-empty");
    app.content_nav.pop();
    assert_eq!(
        page().as_deref(),
        Some("home"),
        "Back from History returns to Home"
    );
    app.snapshot.replace(saved);
    app.render();
}
