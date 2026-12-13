use super::*;

fn descendant<T: IsA<gtk::Widget> + glib::object::IsClass>(
    widget: &impl IsA<gtk::Widget>,
) -> Option<T> {
    if let Ok(found) = widget.as_ref().clone().downcast::<T>() {
        return Some(found);
    }
    let mut child = widget.as_ref().first_child();
    while let Some(widget) = child {
        if let Some(found) = descendant::<T>(&widget) {
            return Some(found);
        }
        child = widget.next_sibling();
    }
    None
}

pub(super) fn assert_qr_background(window: &adw::ApplicationWindow, texture: &gtk::gdk::Texture) {
    if !window
        .application()
        .and_downcast::<adw::Application>()
        .unwrap()
        .style_manager()
        .is_dark()
    {
        return;
    }
    let drawing = descendant::<gtk::DrawingArea>(&window.visible_dialog().unwrap()).unwrap();
    let bounds = drawing.compute_bounds(window).unwrap();
    let stride = texture.width() as usize * 4;
    let mut pixels = vec![0; stride * texture.height() as usize];
    texture.download(&mut pixels, stride);
    let offset = (bounds.y() as usize + 2) * stride + (bounds.x() as usize + 2) * 4;
    assert!(
        pixels[offset..offset + 3]
            .iter()
            .any(|channel| *channel < 250),
        "QR white background must be confined to the square code, not the drawing area"
    );
}

fn row_count(list: &gtk::ListBox) -> usize {
    let mut count = 0;
    let mut child = list.first_child();
    while let Some(row) = child {
        count += 1;
        child = row.next_sibling();
    }
    count
}

fn assert_scrollable(app: &Rc<App>, dialog: &adw::Dialog, expected_rows: usize) {
    render_window(&app.window);
    let scroll = descendant::<gtk::ScrolledWindow>(dialog).unwrap();
    let list = descendant::<gtk::ListBox>(dialog).unwrap();
    assert_eq!(row_count(&list), expected_rows);
    let adjustment = scroll.vadjustment();
    assert!(
        adjustment.upper() > adjustment.page_size(),
        "Long history must scroll within the dialog"
    );
    adjustment.set_value(adjustment.upper());
    render_window(&app.window);
    let last = list.last_child().unwrap().compute_bounds(&scroll).unwrap();
    assert!(
        last.y() >= 0.0 && last.y() + last.height() <= scroll.height() as f32,
        "The final history row must be reachable by scrolling"
    );
}

pub(super) fn histories_remain_bounded(app: &Rc<App>) {
    let saved = app.snapshot.borrow().clone().unwrap();
    let template = (*saved.requests[0]).clone();
    let id = template.transfer_id;
    app.window.set_default_size(1080, 700);
    until("wide history dialogs", || app.window.width() > 900);
    let mut fixture = saved.clone();
    fixture.requests = (0..40)
        .map(|i| {
            let mut request = template.clone();
            request.id = format!("finished-{i}");
            request.receiver_name = Some(format!("Receiver {i}"));
            request.status = [
                "completed",
                "failed",
                "refused",
                "expired",
                "cancelled",
                "aborted",
            ][i % 6]
                .into();
            request.into()
        })
        .collect();
    for status in ["requested", "accepted", "future-status"] {
        let mut request = template.clone();
        request.id = status.into();
        request.status = status.into();
        fixture.requests.push(request.into());
    }
    let mut unrelated = template.clone();
    unrelated.id = "other-transfer".into();
    unrelated.transfer_id += 1;
    fixture.requests.push(unrelated.into());
    app.snapshot.replace(Some(fixture));
    app.render();
    assert_eq!(
        app.receiver_progress.borrow().len(),
        8,
        "Ongoing receivers and the five newest finished ones stay on the page"
    );
    assert_eq!(
        app.review_actions.borrow().len(),
        1,
        "Pending approvals remain reachable"
    );
    render_window(&app.window);
    let mut card = app
        .review_actions
        .borrow()
        .values()
        .next()
        .unwrap()
        .clone()
        .upcast::<gtk::Widget>();
    while !card.has_css_class("review-target") {
        card = card.parent().unwrap();
    }
    fn history_row(widget: &gtk::Widget) -> Option<adw::ActionRow> {
        if let Some(row) = widget.downcast_ref::<adw::ActionRow>() {
            if row.title() == text("linux_receiver_history") {
                return Some(row.clone());
            }
        }
        let mut child = widget.first_child();
        while let Some(widget) = child {
            if let Some(row) = history_row(&widget) {
                return Some(row);
            }
            child = widget.next_sibling();
        }
        None
    }
    let history_row = history_row(app.details.upcast_ref()).unwrap();
    assert_eq!(
        history_row.parent(),
        card.parent(),
        "Receiver history closes the receivers list"
    );
    app.show_receiver_history(id);
    let history = app.window.visible_dialog().unwrap();
    assert_scrollable(app, &history, 40);
    let height = history.height();
    let mut snapshot = app.snapshot.borrow_mut();
    let request = snapshot
        .as_mut()
        .unwrap()
        .requests
        .iter_mut()
        .find(|request| request.id == "accepted")
        .unwrap();
    let mut completed = (**request).clone();
    completed.status = "completed".into();
    *request = completed.into();
    drop(snapshot);
    app.render();
    assert_scrollable(app, &history, 41);
    assert_eq!(
        history.height(),
        height,
        "Receiver history must not grow with more rows"
    );
    capture(&app.window, "receiver-history-wide");
    app.window.set_default_size(390, 700);
    until("narrow receiver history", || app.window.width() < 500);
    assert_scrollable(app, &history, 41);
    capture(&app.window, "receiver-history-narrow");
    history.close();
    until("receiver history closed", || {
        app.receiver_history.borrow().is_none()
    });
    app.snapshot.replace(Some(saved.clone()));
    app.render();
    app.window.set_default_size(1080, 700);
    until("wide activity history", || app.window.width() > 900);
    app.show_activity(id, "send".into());
    until("persisted activity loaded", || app.busy.get() == 0);
    render_window(&app.window);
    let activity = app.window.visible_dialog().unwrap();
    let existing_rows = row_count(&descendant::<gtk::ListBox>(&activity).unwrap());
    let height = activity.height();
    let mut event = saved.events[0].clone();
    event.transfer_id = Some(id);
    event.direction = Some("send".into());
    event.kind = "receiver-completed".into();
    app.snapshot.borrow_mut().as_mut().unwrap().events = (0..80)
        .map(|i| {
            let mut event = event.clone();
            event.id = format!("history-{i}");
            event
        })
        .collect();
    app.render();
    assert_scrollable(app, &activity, existing_rows + 80);
    assert_eq!(
        activity.height(),
        height,
        "Activity must keep its height when events arrive"
    );
    capture(&app.window, "activity-long-wide");
    app.window.set_default_size(390, 700);
    until("narrow activity history", || app.window.width() < 500);
    assert_scrollable(app, &activity, existing_rows + 80);
    capture(&app.window, "activity-long-narrow");
    activity.close();
    until("long activity closed", || app.activity.borrow().is_none());
    app.snapshot.replace(Some(saved));
    app.render();
}

fn labels(widget: &gtk::Widget, found: &mut Vec<String>) {
    if let Some(label) = widget.downcast_ref::<gtk::Label>() {
        found.push(label.label().to_string());
    }
    let mut child = widget.first_child();
    while let Some(widget) = child {
        labels(&widget, found);
        child = widget.next_sibling();
    }
}

pub(super) fn send_details_layout(app: &Rc<App>) {
    let mut found = Vec::new();
    labels(app.details.upcast_ref(), &mut found);
    for key in [
        "linux_no_one_asked",
        "linux_no_one_asked_body",
        "transfer_receivers_title",
    ] {
        assert!(found.contains(&text(key)), "{key}: {found:?}");
    }
    assert_eq!(
        app.object::<adw::WindowTitle>("detail_title").title(),
        text("nav_send")
    );
    assert!(
        action_row(&app.details, "résumé.txt").is_some(),
        "{found:?}"
    );
    assert!(action_row(&app.details, &text("mac_save_invitation_file"))
        .is_some_and(|row| row.is_activatable()));
    assert!(
        button(&app.details, &|b| b.label().as_deref()
            == Some(&text("linux_copy_invitation")))
        .is_none(),
        "an invitation is a QR code or a file, never copied text"
    );
    assert!(button(&app.details, &|b| b.has_css_class("qr-tile")).is_some());
    until("inline QR drawn", || {
        descendant::<gtk::DrawingArea>(&app.details).is_some()
    });
    let ask = descendant::<adw::SwitchRow>(&app.details).unwrap();
    assert_eq!(ask.title(), text("linux_ask_each_receiver"));
    assert!(ask.is_active(), "a new share asks before each receiver");
    assert!(!app.object::<adw::Banner>("failure_banner").is_revealed());
    let drop = app
        .window
        .observe_controllers()
        .iter::<glib::Object>()
        .filter_map(|c| c.ok().and_downcast::<gtk::DropTarget>())
        .next()
        .unwrap();
    drop.emit_by_name::<gtk::gdk::DragAction>("enter", &[&10.0f64, &10.0f64]);
    assert!(
        app.dropping.get(),
        "Dragging over the window prepares a send"
    );
    drop.emit_by_name::<()>("leave", &[]);
    assert!(!app.dropping.get());
    render_window(&app.window);
    capture(&app.window, "send-details");
}

/// Renders injected receive rows so each lifecycle is checked without a second device.
pub(super) fn receive_details_layout(app: &Rc<App>) {
    let stored = |status: &str| -> vnidrop_gnome::presentation::InvitationTransfer {
        vnidrop::StoredTransfer {
            local_id: "layout-receive".into(),
            transfer_id: 4242,
            peer_id: None,
            direction: "receive".into(),
            status: status.into(),
            transfer_name: Some("Field notes".into()),
            content_hash: None,
            ticket: Some("layout-ticket".into()),
            file_count: 1,
            total_size: 2048,
            access_mode: vnidrop::TransferAccessMode::ApprovalRequired,
            created_at: 1_000,
            updated_at: 93_400,
        }
        .into()
    };
    let show = |status: &str| {
        {
            let mut snapshot = app.snapshot.borrow_mut();
            let snapshot = snapshot.as_mut().unwrap();
            snapshot.transfers.retain(|t| t.transfer_id != 4242);
            snapshot.transfers.push(stored(status));
            snapshot
                .artifacts
                .retain(|a| a.transfer_local_id != "layout-receive");
            snapshot.artifacts.push(vnidrop::ReceivedArtifact {
                id: "layout-artifact".into(),
                transfer_local_id: "layout-receive".into(),
                protocol_transfer_id: 4242,
                relative_path: "Field notes/a.txt".into(),
                locator_kind: vnidrop::ReceivedLocatorKind::FilesystemPath,
                locator: "/srv/received/Field notes/a.txt".into(),
                logical_size: 2048,
                published_at: 93_400,
            });
        }
        app.selected.replace(Some((4242, "receive".into())));
        app.render_details();
        let mut found = Vec::new();
        labels(app.details.upcast_ref(), &mut found);
        found
    };

    let found = show("done");
    assert!(
        found.contains(&text("linux_files_received")),
        "a finished receive says so: {found:?}"
    );
    assert!(found.contains(&text("receive_saved_to").replace("{location}", "/srv/received")));
    let open = button(&app.details, &|b| {
        b.label().as_deref() == Some(&text("button_show_in_files"))
    })
    .unwrap();
    assert!(open.is_sensitive());
    assert!(open.has_css_class("suggested-action"));
    let title = app.object::<adw::WindowTitle>("detail_title");
    assert_eq!(title.title(), text("nav_receive"));
    assert!(app.object::<gtk::MenuButton>("detail_menu").is_visible());
    assert!(!app.object::<gtk::Box>("detail_bottom").is_visible());
    capture(&app.window, "receive-done");

    let found = show("failed");
    assert!(found.contains(&text("notifications_receive_failed_title")));
    assert!(
        found.contains(&text("error_generic")),
        "without a recorded reason the page still explains: {found:?}"
    );
    assert!(button(&app.details, &|b| {
        b.label().as_deref() == Some(&text("linux_try_again"))
    })
    .is_some_and(|b| b.has_css_class("suggested-action")));
    assert_eq!(app.banner_ticket.borrow().as_deref(), Some("layout-ticket"));
    assert!(
        button(&app.details, &|b| {
            b.label().as_deref() == Some(&text("button_show_in_files"))
        })
        .is_none(),
        "Show in Files waits for a finished receive"
    );
    capture(&app.window, "receive-failed");

    let found = show("receiving");
    assert!(found.contains(&text("linux_waiting_approval")), "{found:?}");
    assert!(app.object::<gtk::Box>("detail_bottom").is_visible());
    assert!(!app.object::<gtk::MenuButton>("detail_menu").is_visible());
    capture(&app.window, "receive-waiting");

    {
        let mut snapshot = app.snapshot.borrow_mut();
        let snapshot = snapshot.as_mut().unwrap();
        snapshot.transfers.retain(|t| t.transfer_id != 4242);
        snapshot
            .artifacts
            .retain(|a| a.transfer_local_id != "layout-receive");
    }
    app.selected.replace(None);
    app.render_details();
    assert!(app.banner_ticket.borrow().is_none());
    assert!(!app.object::<gtk::Box>("detail_bottom").is_visible());
}

pub(super) fn qr_dialog_layout(app: &Rc<App>) {
    let dialog = app.window.visible_dialog().unwrap();
    assert_eq!(dialog.title(), text("linux_scan_to_receive"));
    let mut found = Vec::new();
    labels(dialog.upcast_ref(), &mut found);
    assert!(found.contains(&"résumé.txt".to_string()));
    assert!(found.contains(&text("linux_scan_hint")));
    assert!(button(&dialog, &|b| b.label().as_deref()
        == Some(&text("linux_save_invitation")))
    .is_some());
}
