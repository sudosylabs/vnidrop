use super::*;

pub(super) fn theme(widget: &gtk::Widget) -> Option<adw::ToggleGroup> {
    if let Some(group) = widget.downcast_ref::<adw::ToggleGroup>() {
        return Some(group.clone());
    }
    let mut child = widget.first_child();
    while let Some(widget) = child {
        if let Some(group) = theme(&widget) {
            return Some(group);
        }
        child = widget.next_sibling();
    }
    None
}

pub(super) fn relay(dialog: &adw::Dialog, key: &str) -> gtk::CheckButton {
    action_row(dialog, &text(key))
        .and_then(|row| row.activatable_widget())
        .and_downcast::<gtk::CheckButton>()
        .unwrap_or_else(|| panic!("relay choice {key}"))
}

pub(super) fn settings_restart_and_preview_workflow(root: &std::path::Path) {
    super::super::previews::verify_preview_cache();
    let application = adw::Application::builder()
        .application_id("com.vnidrop.VniDrop.SettingsUITest")
        .flags(gio::ApplicationFlags::NON_UNIQUE)
        .build();
    application.register(None::<&gio::Cancellable>).unwrap();
    let profile = root.join("settings-profile");
    let downloads = root.join("settings-downloads");
    let mut preferences = Preferences::defaults(downloads.clone(), "Settings test".into());
    preferences.network.mode = vnidrop::CoreRelayMode::LocalOnly;
    preferences.save(&profile).unwrap();
    let app = App::new(&application, profile.clone());
    app.window.present();
    app.initialize();
    until("settings initialized", || {
        app.snapshot.borrow().is_some() && app.busy.get() == 0
    });
    let identity = app
        .session
        .borrow()
        .as_ref()
        .unwrap()
        .call(|core| Ok(core.status().endpoint_id))
        .unwrap();
    app.show_preferences();
    let dialog = app.window.visible_dialog().unwrap();
    render_window(&app.window);
    let style = theme(dialog.upcast_ref()).unwrap();
    assert_eq!(style.n_toggles(), 3);
    assert_eq!(style.active_name().as_deref(), Some("System"));
    assert!(relay(&dialog, "linux_mode_local").is_active());
    style.set_active_name(Some("Dark"));
    until("theme persists without Save", || {
        !app.saving_preferences.get() && app.preferences.borrow().theme == "Dark"
    });
    assert_eq!(
        app.application.style_manager().color_scheme(),
        adw::ColorScheme::ForceDark
    );
    render_window(&app.window);
    dialog.close();
    until("theme dialog closed", || {
        app.window.visible_dialog().is_none()
    });
    app.show_preferences();
    let dialog = app.window.visible_dialog().unwrap();
    assert_eq!(
        theme(dialog.upcast_ref()).unwrap().active_name().as_deref(),
        Some("Dark")
    );
    capture(&app.window, "preferences-wide");
    app.window.set_default_size(390, 700);
    until("narrow preferences", || app.window.width() < 500);
    capture(&app.window, "preferences-narrow");
    button(&dialog, &|b| {
        b.tooltip_text().as_deref() == Some(&text("linux_rename_device"))
    })
    .expect("Device Name has a rename button")
    .emit_clicked();
    until("rename prompt", || {
        app.window
            .visible_dialog()
            .is_some_and(|d| d.is::<adw::AlertDialog>())
    });
    let prompt = app.window.visible_dialog().unwrap();
    entry(&prompt, &text("linux_name"))
        .unwrap()
        .set_text("  Native preferences ");
    assert_eq!(
        app.preferences.borrow().username,
        "Settings test",
        "typing alone does not rename the device"
    );
    activate_button(&prompt, "saved_devices_label_action");
    until("device name saved without a Save button", || {
        !app.saving_preferences.get() && app.preferences.borrow().username == "Native preferences"
    });
    assert!(action_row(&dialog, &text("linux_device_name"))
        .is_some_and(|row| row.subtitle().as_deref() == Some("Native preferences")));
    dialog.close();
    until("preferences closed", || {
        app.window.visible_dialog().is_none()
    });
    let stored = Preferences::load(&profile, preferences.clone()).unwrap();
    assert_eq!(
        (stored.theme.as_str(), stored.username.as_str()),
        ("Dark", "Native preferences")
    );
    app.show_preferences();
    let dialog = app.window.visible_dialog().unwrap();
    dialog
        .downcast_ref::<adw::PreferencesDialog>()
        .unwrap()
        .set_visible_page_name("network");
    render_window(&app.window);
    capture(&app.window, "preferences-network");
    fn check_labels(widget: &gtk::Widget, visible: &mut Vec<String>) {
        if let Some(label) = widget.downcast_ref::<gtk::Label>() {
            if label.is_mapped() {
                visible.push(label.text().to_string());
            }
            if label.is_mapped() && label.text().contains(&text("linux_mode_first")) {
                assert!(
                    !label.layout().is_ellipsized(),
                    "network option must be fully visible"
                );
            }
        }
        let mut child = widget.first_child();
        while let Some(widget) = child {
            check_labels(&widget, visible);
            child = widget.next_sibling();
        }
    }
    let mut visible = Vec::new();
    check_labels(dialog.upcast_ref(), &mut visible);
    for key in [
        "linux_network_automatic",
        "linux_mode_local",
        "linux_mode_first",
        "linux_mode_only",
        "linux_mode_first_body",
    ] {
        assert!(
            visible.contains(&text(key)),
            "network option visible: {key}"
        );
    }
    relay(&dialog, "linux_mode_only").set_active(true);
    render_window(&app.window);
    assert_eq!(
        app.preferences.borrow().network.mode,
        vnidrop::CoreRelayMode::LocalOnly,
        "a mode that needs your servers waits until one is added"
    );
    assert!(
        relay(&dialog, "linux_mode_local").is_active()
            && !relay(&dialog, "linux_mode_only").is_active(),
        "the refused choice returns to the saved mode"
    );
    assert!(!app.reconfiguring.get());
    let old_session = app.session.borrow().as_ref().unwrap().clone();
    relay(&dialog, "linux_network_automatic").set_active(true);
    until("network restart complete", || {
        app.session
            .borrow()
            .as_ref()
            .is_some_and(|current| !Arc::ptr_eq(current, &old_session))
            && !app.reconfiguring.get()
            && app.session.borrow().is_some()
            && app.window.visible_dialog().is_none()
    });
    assert_eq!(
        app.session
            .borrow()
            .as_ref()
            .unwrap()
            .call(|core| Ok(core.status().endpoint_id))
            .unwrap(),
        identity
    );
    until("network snapshot settled", || app.busy.get() == 0);
    let source = root.join("review-source.txt");
    std::fs::write(&source, b"review").unwrap();
    let share = app
        .session
        .borrow()
        .as_ref()
        .unwrap()
        .call(|core| {
            core.share_files(
                vnidrop_gnome::draft::sources(vec![source.clone()]).unwrap(),
                vnidrop::ShareMetadataInput {
                    transfer_id: 990,
                    transfer_name: Some("Review files".into()),
                    sender_name: Some("Native".into()),
                    access_mode: vnidrop::TransferAccessMode::ApprovalRequired,
                },
            )
        })
        .unwrap();
    app.preferences.borrow_mut().receive_directory = source.clone();
    app.review_saved_invitation(share.ticket);
    let content = app.object::<gtk::Box>("invitation_content");
    let shows =
        |key: &str| descendant::<gtk::Label>(&content, &|l| l.label() == text(key)).is_some();
    until("receive review", || shows("linux_accept_files"));
    render_window(&app.window);
    assert!(descendant::<gtk::Label>(&content, &|l| l.label().starts_with("Native")).is_some());
    capture(&app.window, "receive-accept");
    button(&content, &|b| {
        b.label().as_deref() == Some(&text("linux_accept"))
    })
    .unwrap()
    .emit_clicked();
    until("an unwritable folder returns to the first step", || {
        shows("linux_open_invitation_title")
    });
    assert!(app.receive_drafts.borrow().is_empty());
    app.content_nav.pop_to_tag("home");
    app.preferences.borrow_mut().receive_directory = downloads;
    app.session
        .borrow()
        .as_ref()
        .unwrap()
        .call(|core| core.cancel_transfer(990))
        .unwrap();
    app.refresh();
    until("review share stopped", || {
        app.busy.get() == 0 && !app.snapshot.borrow().as_ref().unwrap().has_obligations()
    });
    let old_session = app.session.borrow().as_ref().unwrap().clone();
    app.show_preferences();
    let dialog = app.window.visible_dialog().unwrap();
    dialog
        .downcast_ref::<adw::PreferencesDialog>()
        .unwrap()
        .set_visible_page_name("storage");
    let clear = || {
        button(&dialog, &|b| {
            b.label().as_deref() == Some(&text("linux_clear"))
        })
        .expect("Clean Up offers clearing the transfer cache")
    };
    until("stored transfer data enables Clear", || {
        clear().is_sensitive()
    });
    render_window(&app.window);
    capture(&app.window, "preferences-storage");
    clear().emit_clicked();
    until("cache confirmation", || {
        app.window
            .visible_dialog()
            .is_some_and(|d| d.is::<adw::AlertDialog>())
    });
    render_window(&app.window);
    activate_button(&app.window.visible_dialog().unwrap(), "linux_clear");
    until("cache restart complete", || {
        app.session
            .borrow()
            .as_ref()
            .is_some_and(|current| !Arc::ptr_eq(current, &old_session))
            && !app.reconfiguring.get()
            && app.session.borrow().is_some()
            && app.window.visible_dialog().is_none()
    });
    until("cache snapshot settled", || app.busy.get() == 0);
    app.show_about();
    let about = app.window.visible_dialog().unwrap();
    let about_shows = |icon: &str| {
        super::descendant::<gtk::Image>(&about, &|i| i.icon_name().as_deref() == Some(icon))
            .is_some()
    };
    assert!(about_shows("vnidrop-mark") || about_shows("vnidrop-mark-dark"));
    assert!(!about_shows("com.vnidrop.VniDrop"));
    // An unknown name silently becomes a coloured or broken-image icon.
    let theme = gtk::IconTheme::for_display(&WidgetExt::display(&app.window));
    let missing = super::descendant::<gtk::Image>(&about, &|i| {
        i.icon_name().is_some_and(|name| !theme.has_icon(&name))
    });
    assert_eq!(missing.and_then(|i| i.icon_name()), None);
    capture(&app.window, "about-narrow");
    activate_button(&about, "about_bug_report");
    until("About opens report", || {
        app.window
            .visible_dialog()
            .is_some_and(|d| d.title() == text("about_bug_report"))
    });
    capture(&app.window, "bug-report-narrow");
    let dialog = app.window.visible_dialog().unwrap();
    assert!(button(&dialog, &|b| b
        .child()
        .and_downcast::<adw::ButtonContent>()
        .is_some_and(|c| c.label() == text("bug_report_submit")))
    .is_some());
    dialog.close();
    until("report closed", || app.window.visible_dialog().is_none());
    let image_path = root.join("preview.png");
    let image =
        gtk::gdk_pixbuf::Pixbuf::new(gtk::gdk_pixbuf::Colorspace::Rgb, true, 8, 256, 128).unwrap();
    image.fill(0x6699ccff);
    image.savev(&image_path, "png", &[]).unwrap();
    app.compose(vec![gio::File::for_path(&image_path)]);
    confirm_review(&app, "linux_create_invitation");
    until("image preview visible", || {
        !app.previews.borrow().is_empty() && app.window.visible_dialog().is_none()
    });
    let id = *app.previews.borrow().keys().next().unwrap();
    app.selected.replace(Some((id, "send".into())));
    app.sidebar_layout.borrow_mut().clear();
    app.render();
    fn has_texture(widget: &gtk::Widget) -> bool {
        if widget
            .downcast_ref::<gtk::Image>()
            .and_then(|image| image.paintable())
            .is_some_and(|p| p.is::<gtk::gdk::Texture>())
        {
            return true;
        }
        if widget
            .downcast_ref::<gtk::Picture>()
            .and_then(|picture| picture.paintable())
            .is_some_and(|p| p.is::<gtk::gdk::Texture>())
        {
            return true;
        }
        let mut child = widget.first_child();
        while let Some(widget) = child {
            if has_texture(&widget) {
                return true;
            }
            child = widget.next_sibling();
        }
        false
    }
    assert!(
        app.rows
            .borrow()
            .iter()
            .any(|row| row.key.0 == id && has_texture(row.row.upcast_ref())),
        "rebuilt row retains image preview"
    );
    capture(&app.window, "image-transfer-preview");
    app.session
        .borrow()
        .as_ref()
        .unwrap()
        .call(|core| core.cancel_transfer(id))
        .unwrap();
    app.refresh();
    until("image share stopped", || {
        app.busy.get() == 0 && !app.snapshot.borrow().as_ref().unwrap().has_obligations()
    });
    until("settings idle", || app.busy.get() == 0);
    app.request_close();
    until("settings window closed", || !app.window.is_visible());
}
