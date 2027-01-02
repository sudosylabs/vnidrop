use super::{
    i18n::text,
    widgets::{follow_brand_mark, icon_button},
    App,
};
use adw::prelude::*;
use gtk::glib;
use std::{cell::Cell, rc::Rc};

impl App {
    pub(super) fn show_about(self: &Rc<Self>) {
        if self.window.visible_dialog().is_some() {
            return;
        }
        let dialog = adw::PreferencesDialog::builder()
            .title(text("about_title"))
            .build();
        let page = adw::PreferencesPage::new();
        let intro = adw::PreferencesGroup::new();
        let header = gtk::Box::new(gtk::Orientation::Vertical, 12);
        let icon = gtk::Image::new();
        follow_brand_mark(&icon, "icon-name");
        icon.set_pixel_size(80);
        header.append(&icon);
        let name = gtk::Label::new(Some("VniDrop"));
        name.add_css_class("title-1");
        header.append(&name);
        for key in ["about_tagline", "about_description"] {
            let label = gtk::Label::builder()
                .label(text(key))
                .wrap(true)
                .justify(gtk::Justification::Center)
                .build();
            header.append(&label);
        }
        intro.add(&header);
        page.add(&intro);
        for (title, points) in [
            (
                "about_is_title",
                vec![
                    ("mail-send-symbolic", "about_is_direct"),
                    ("security-high-symbolic", "about_is_in_control"),
                    ("channel-secure-symbolic", "about_is_encrypted"),
                    ("vnidrop-code-symbolic", "about_is_open"),
                ],
            ),
            (
                "about_isnt_title",
                vec![
                    ("network-server-symbolic", "about_isnt_cloud"),
                    ("view-refresh-symbolic", "about_isnt_sync"),
                    ("system-users-symbolic", "about_isnt_public"),
                ],
            ),
            (
                "about_privacy_title",
                vec![
                    ("qr-code-symbolic", "about_invitation_privacy"),
                    ("action-unavailable-symbolic", "about_privacy_deny"),
                    ("network-transmit-receive-symbolic", "about_privacy_relay"),
                    ("drive-harddisk-symbolic", "about_privacy_local"),
                ],
            ),
        ] {
            let group = adw::PreferencesGroup::builder()
                .title(glib::markup_escape_text(&text(title)))
                .build();
            for (icon, key) in points {
                let row = adw::ActionRow::builder()
                    .title(glib::markup_escape_text(&text(key)))
                    .title_lines(0)
                    .build();
                row.add_prefix(&gtk::Image::from_icon_name(icon));
                group.add(&row);
            }
            page.add(&group);
        }
        let info = adw::PreferencesGroup::new();
        let version = include_str!("../../../version.properties")
            .lines()
            .find_map(|line| line.strip_prefix("PRODUCT_VERSION="))
            .unwrap_or(env!("CARGO_PKG_VERSION"));
        let os = glib::os_info("PRETTY_NAME").unwrap_or_else(|| "Linux".into());
        let model = vnidrop_gnome::diagnostics::device_model();
        for (key, value) in [
            ("version_title", Some(version)),
            ("device_model_title", model.as_deref()),
            ("os_version_title", Some(os.as_str())),
        ]
        .into_iter()
        .filter_map(|(key, value)| Some((key, value?)))
        {
            info.add(
                &adw::ActionRow::builder()
                    .title(glib::markup_escape_text(&text(key)))
                    .subtitle(glib::markup_escape_text(value))
                    .build(),
            );
        }
        let privacy = include_str!("../../../app.properties")
            .lines()
            .find_map(|line| line.strip_prefix("PRIVACY_POLICY_URL="))
            .expect("privacy policy URL");
        info.add(&gtk::LinkButton::with_label(
            privacy,
            &text("about_privacy_policy_label"),
        ));
        let license = icon_button("about_license_label", "text-x-generic-symbolic");
        let weak = Rc::downgrade(self);
        license.connect_clicked(move |_| {
            if let Some(app) = weak.upgrade() {
                let license = adw::AboutDialog::builder()
                    .application_name("VniDrop")
                    .version(version)
                    .developer_name("Sudosy Labs")
                    .license_type(gtk::License::Apache20)
                    .website("https://github.com/sudosylabs/vnidrop")
                    .build();
                follow_brand_mark(&license, "application-icon");
                super::dialogs::present(&license, &app.window);
            }
        });
        info.add(&license);
        page.add(&info);
        let actions = adw::PreferencesGroup::new();
        let report = icon_button("about_bug_report", "vnidrop-bug-symbolic");
        actions.add(&report);
        page.add(&actions);
        let reporting = Rc::new(Cell::new(false));
        let (closing, flag) = (dialog.clone(), reporting.clone());
        report.connect_clicked(move |_| {
            flag.set(true);
            closing.close();
        });
        let weak = Rc::downgrade(self);
        dialog.connect_closed(move |_| {
            if reporting.get() {
                let weak = weak.clone();
                glib::idle_add_local_once(move || {
                    if let Some(app) = weak.upgrade() {
                        app.show_bug_report();
                    }
                });
            }
        });
        dialog.add(&page);
        super::dialogs::present(&dialog, &self.window);
    }
}
