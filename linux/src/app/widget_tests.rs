use super::*;

pub(super) fn readiness_and_clipboard() {
    let dispatches = Rc::new(Cell::new(0));
    let pending = dispatches.clone();
    let source = glib::idle_add_local(move || {
        pending.set(pending.get() + 1);
        if pending.get() < 1000 {
            glib::ControlFlow::Continue
        } else {
            glib::ControlFlow::Break
        }
    });
    until("readiness while background events remain pending", || {
        dispatches.get() > 0
    });
    assert!(
        dispatches.get() < 1000,
        "Readiness must be observed before draining a continuously pending source"
    );
    source.remove();
    let label = gtk::Label::new(Some("Clipboard lifetime fixture"));
    label.set_selectable(true);
    super::super::widgets::protect_selection(&label);
    let clipboard = label.primary_clipboard();
    label.select_region(0, -1);
    assert!(clipboard.content().is_some());
    drop(label);
    clipboard.set_text("Replacement selection");
    fn selectable_label(widget: &gtk::Widget) -> Option<gtk::Label> {
        if let Some(label) = widget.downcast_ref::<gtk::Label>() {
            if label.is_selectable() {
                return Some(label.clone());
            }
        }
        let mut child = widget.first_child();
        while let Some(widget) = child {
            if let Some(label) = selectable_label(&widget) {
                return Some(label);
            }
            child = widget.next_sibling();
        }
        None
    }
    let row = super::super::dialogs::fact("field_username", "Subtitle clipboard fixture");
    let label = selectable_label(row.upcast_ref()).unwrap();
    label.select_region(0, -1);
    assert!(clipboard.content().is_some());
    drop(label);
    drop(row);
    clipboard.set_text("Replacement subtitle selection");
}

pub(super) fn stop_confirmation(app: &Rc<App>) {
    activate_row(&app.details, "linux_stop_sharing_ellipsis");
    until("stop confirmation", || {
        app.window.visible_dialog().is_some()
    });
    let dialog = app
        .window
        .visible_dialog()
        .unwrap()
        .downcast::<adw::AlertDialog>()
        .unwrap();
    capture(&app.window, "stop-confirmation");
    assert_eq!(
        dialog.heading().as_deref(),
        Some(text("linux_stop_sharing_title").as_str())
    );
    assert_eq!(dialog.response_label("confirm"), text("linux_stop_sharing"));
    assert_ne!(
        dialog.response_label("cancel"),
        dialog.response_label("confirm"),
        "Dismissal and stopping must have distinct labels"
    );
    activate_button(&dialog, "button_cancel");
    until("stop dismissed", || app.window.visible_dialog().is_none());
    assert!(app
        .snapshot
        .borrow()
        .as_ref()
        .unwrap()
        .transfers
        .iter()
        .any(|transfer| transfer.status == "sharing"));
}

/// Ubuntu's libadwaita names an accent of its own, which must not show beside ours.
#[gtk::test]
fn accent_text_is_purple_over_a_theme_with_its_own_accent() {
    adw::init().unwrap();
    let application = adw::Application::builder()
        .application_id("com.vnidrop.VniDrop.AccentTest")
        .flags(gio::ApplicationFlags::NON_UNIQUE)
        .build();
    application.register(None::<&gio::Cancellable>).unwrap();
    let app = App::new(&application, tempfile::tempdir().unwrap().path().into());
    let display = gtk::gdk::Display::default().unwrap();
    let theme = gtk::CssProvider::new();
    theme.load_from_string(":root { --accent-color: #E95420; --accent-bg-color: #E95420; }");
    gtk::style_context_add_provider_for_display(
        &display,
        &theme,
        gtk::STYLE_PROVIDER_PRIORITY_SETTINGS,
    );
    let label = gtk::Label::builder().css_classes(["accent"]).build();
    app.toasts.set_child(Some(&label));
    app.window.present();
    until("accent label", || label.is_mapped());
    let color = label.color();
    gtk::style_context_remove_provider_for_display(&display, &theme);
    app.window.destroy();
    assert!(
        color.blue() > color.red() && color.red() > color.green(),
        "the accent is {color}"
    );
}
