use std::{collections::HashMap, rc::Rc};

use adw::prelude::*;
use gtk::{gio, glib};
use vnidrop_gnome::{
    presentation::{self, InvitationDirection, InvitationStatus, ReceiverStatus},
    progress,
    session::Snapshot,
};

use super::{
    i18n::{format, text},
    App,
};

pub(super) const TRANSFERS: u32 = 0;
pub(super) const DEVICES: u32 = 1;

pub(super) struct TransferRow {
    pub key: (u64, String),
    pub row: gtk::ListBoxRow,
    thumbnail: gtk::Box,
    pub title: gtk::Label,
    percent: gtk::Label,
    pub subtitle: gtk::Label,
    date: gtk::Label,
    pub bar: gtk::ProgressBar,
}

pub(super) struct Navigation {
    transfers_count: gtk::Label,
    devices_count: gtk::Label,
}

fn count_label() -> gtk::Label {
    let label = gtk::Label::new(None);
    label.add_css_class("dim-label");
    label.add_css_class("numeric");
    label
}

fn nav_item(title: &str, icon: &str, count: &gtk::Label) -> adw::SidebarItem {
    // Files dragged over the window start a send; they must not switch the page.
    adw::SidebarItem::builder()
        .title(title)
        .icon_name(icon)
        .suffix(count)
        .drag_motion_activate(false)
        .build()
}

impl Navigation {
    pub(super) fn new(sidebar: &adw::Sidebar) -> Self {
        let (transfers_count, devices_count) = (count_label(), count_label());
        let section = adw::SidebarSection::new();
        section.append(nav_item(
            &text("linux_transfers"),
            "network-transmit-receive-symbolic",
            &transfers_count,
        ));
        section.append(nav_item(
            &text("nav_saved_devices"),
            "computer-symbolic",
            &devices_count,
        ));
        sidebar.append(section);
        Self {
            transfers_count,
            devices_count,
        }
    }
}

fn plain_label(css: &[&str]) -> gtk::Label {
    let label = gtk::Label::builder().xalign(0.0).build();
    for class in css {
        label.add_css_class(class);
    }
    label
}

fn transfer_row(key: (u64, String)) -> TransferRow {
    let thumbnail = gtk::Box::builder()
        .width_request(36)
        .height_request(36)
        .valign(gtk::Align::Center)
        .overflow(gtk::Overflow::Hidden)
        .build();
    thumbnail.add_css_class("transfer-thumbnail");
    // The picture inside expands to fill the tile; the tile itself must not.
    thumbnail.set_hexpand(false);
    let title = plain_label(&[]);
    title.set_ellipsize(gtk::pango::EllipsizeMode::End);
    title.set_hexpand(true);
    let percent = plain_label(&["dim-label", "numeric", "transfer-caption"]);
    let line = gtk::Box::new(gtk::Orientation::Horizontal, 6);
    line.append(&title);
    line.append(&percent);
    let subtitle = plain_label(&["dim-label", "transfer-caption"]);
    subtitle.set_ellipsize(gtk::pango::EllipsizeMode::End);
    let bar = gtk::ProgressBar::builder().margin_top(4).build();
    bar.add_css_class("transfer-bar");
    let column = gtk::Box::builder()
        .orientation(gtk::Orientation::Vertical)
        .spacing(2)
        .valign(gtk::Align::Center)
        .hexpand(true)
        .build();
    column.append(&line);
    column.append(&subtitle);
    column.append(&bar);
    let date = plain_label(&["dim-label", "transfer-caption"]);
    let content = gtk::Box::new(gtk::Orientation::Horizontal, 12);
    content.add_css_class("transfer-row");
    content.append(&thumbnail);
    content.append(&column);
    content.append(&date);
    content.append(&gtk::Image::from_icon_name("go-next-symbolic"));
    let row = gtk::ListBoxRow::builder().child(&content).build();
    TransferRow {
        key,
        row,
        thumbnail,
        title,
        percent,
        subtitle,
        date,
        bar,
    }
}

/// The time alone today, else the short date followed by the time.
pub(super) fn date_and_time(milliseconds: i64) -> String {
    let Ok(then) = glib::DateTime::from_unix_local(milliseconds / 1000) else {
        return text("value_unavailable");
    };
    let time = then.format("%R").map(String::from).unwrap_or_default();
    let date = short_date(milliseconds);
    if date == time {
        return time;
    }
    super::i18n::format(
        "format_separated_pair",
        &[("first", &date), ("second", &time)],
    )
}

/// Time today, "Yesterday", a weekday within the week, else day and month.
fn short_date(milliseconds: i64) -> String {
    let (Ok(then), Ok(now)) = (
        glib::DateTime::from_unix_local(milliseconds / 1000),
        glib::DateTime::now_local(),
    ) else {
        return String::new();
    };
    let days = now.day_of_year() - then.day_of_year() + 365 * (now.year() - then.year());
    let pattern = match days {
        ..=0 => "%R",
        1 => return text("linux_yesterday"),
        2..=6 => "%a",
        _ if now.year() == then.year() => "%-d %b",
        _ => "%-d %b %Y",
    };
    then.format(pattern).map(String::from).unwrap_or_default()
}

fn thumbnail_icon(name: &str, files: u64) -> gio::Icon {
    if files > 1 {
        return gio::ThemedIcon::new("folder").upcast();
    }
    let (content_type, _) = gio::content_type_guess(Some(name), None);
    gio::content_type_get_icon(&content_type)
}

impl App {
    pub(super) fn connect_sidebar(self: &Rc<Self>) {
        self.navigation
            .replace(Some(Navigation::new(&self.sidebar)));
        let weak = Rc::downgrade(self);
        self.sidebar.connect_activated(move |_, index| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            match index {
                TRANSFERS => {
                    app.selected.replace(None);
                    app.show_transfers();
                }
                DEVICES => {
                    app.show_devices();
                    if let Some(view) = app.devices.borrow().clone() {
                        view.show_overview(&app, false);
                    }
                }
                _ => {}
            }
            app.split.set_show_content(true);
        });
    }

    pub(super) fn render_sidebar(self: &Rc<Self>, snapshot: &Snapshot) {
        let pending: Vec<_> = {
            let mut pending: Vec<_> = snapshot
                .requests
                .iter()
                .filter(|request| request.delivery == ReceiverStatus::Requested)
                .collect();
            pending.sort_by_key(|request| (request.requested_at, &request.id));
            pending
        };
        let requests = self.object::<adw::Banner>("requests");
        if let Some(first) = pending.first() {
            let device = first
                .receiver_name
                .as_deref()
                .or(first.receiver_device_name.as_deref())
                .map(str::to_owned)
                .unwrap_or_else(|| text("approval_nearby_device"));
            let who = if pending.len() == 1 {
                device
            } else {
                format(
                    "approval_requesters_summary",
                    &[
                        ("device", &device),
                        ("count", &(pending.len() - 1).to_string()),
                    ],
                )
            };
            requests.set_title(&format(
                "format_separated_pair",
                &[
                    (
                        "first",
                        &format(
                            "linux_transfer_attention",
                            &[("count", &pending.len().to_string())],
                        ),
                    ),
                    ("second", &who),
                ],
            ));
        }
        requests.set_revealed(!pending.is_empty());

        let devices = snapshot.devices.list(glib::real_time() / 1000);
        let attention =
            devices.iter().filter(|d| d.needs_attention()).count() + snapshot.offers.len();
        let (mut active, mut earlier) = (Vec::new(), Vec::new());
        for transfer in &snapshot.transfers {
            let key = (transfer.transfer_id, transfer.direction.clone());
            if presentation::is_active(transfer) {
                active.push(key);
            } else {
                earlier.push(key);
            }
        }
        if let Some(navigation) = self.navigation.borrow().as_ref() {
            let shown = |count: usize| {
                if count == 0 {
                    String::new()
                } else {
                    count.to_string()
                }
            };
            navigation.transfers_count.set_label(&shown(active.len()));
            navigation.devices_count.set_label(&shown(attention));
        }
        let layout = serde_json::to_string(&(&active, &earlier)).unwrap();
        if *self.sidebar_layout.borrow() != layout {
            self.sidebar_layout.replace(layout);
            self.rebuild_list(&active, &earlier);
        }

        let transfers: HashMap<_, _> = snapshot
            .transfers
            .iter()
            .map(|t| ((t.transfer_id, t.direction.clone()), t))
            .collect();
        for row in self.rows.borrow().iter() {
            let Some(transfer) = transfers.get(&row.key) else {
                continue;
            };
            let title = transfer
                .transfer_name
                .clone()
                .unwrap_or_else(|| text("receive_unknown_transfer"));
            row.title.set_label(&title);
            let preview = (row.key.1 == "send")
                .then(|| self.previews.borrow().get(&row.key.0).cloned())
                .flatten();
            while let Some(child) = row.thumbnail.first_child() {
                row.thumbnail.remove(&child);
            }
            if let Some(texture) = preview {
                let picture = gtk::Picture::for_paintable(&texture);
                picture.set_content_fit(gtk::ContentFit::Cover);
                picture.set_hexpand(true);
                row.thumbnail.append(&picture);
            } else {
                let image = gtk::Image::from_gicon(&thumbnail_icon(&title, transfer.file_count));
                image.set_pixel_size(32);
                image.set_hexpand(true);
                row.thumbnail.append(&image);
            }
            let live = progress::for_transfer(&snapshot.events, transfer).or_else(|| {
                (transfer.role == InvitationDirection::Send
                    && transfer.lifecycle == InvitationStatus::Sharing)
                    .then(|| {
                        snapshot
                            .requests
                            .iter()
                            .filter(|request| request.transfer_id == transfer.transfer_id)
                            .find_map(|request| {
                                progress::for_receiver(
                                    &snapshot.events,
                                    request,
                                    transfer.total_size,
                                )
                            })
                    })
                    .flatten()
            });
            let status = text(
                live.as_ref()
                    .map(|progress| progress.label)
                    .unwrap_or_else(|| presentation::status_key(transfer.lifecycle)),
            );
            row.subtitle.set_label(&format(
                "format_separated_pair",
                &[
                    ("first", &status),
                    ("second", &glib::format_size(transfer.total_size)),
                ],
            ));
            if transfer.lifecycle == InvitationStatus::Failed {
                row.subtitle.add_css_class("error");
                row.subtitle.remove_css_class("dim-label");
            } else {
                row.subtitle.remove_css_class("error");
                row.subtitle.add_css_class("dim-label");
            }
            let fraction = live.as_ref().and_then(progress::Progress::fraction);
            row.percent.set_visible(fraction.is_some());
            if let Some(fraction) = fraction {
                row.percent.set_label(&format(
                    "format_percent",
                    &[("percent", &((fraction * 100.0).floor() as u32).to_string())],
                ));
            }
            let active = presentation::is_active(transfer);
            row.bar.set_visible(active);
            row.bar.set_fraction(fraction.unwrap_or(0.0));
            row.date.set_visible(!active);
            row.date.set_label(&short_date(transfer.updated_at));
        }
    }

    fn rebuild_list(self: &Rc<Self>, active: &[(u64, String)], earlier: &[(u64, String)]) {
        let mut rows = self.rows.borrow_mut();
        rows.clear();
        while let Some(child) = self.transfer_list.first_child() {
            self.transfer_list.remove(&child);
        }
        for (title, keys) in [
            ("linux_section_in_progress", active),
            ("linux_section_recent", earlier),
        ] {
            if keys.is_empty() {
                continue;
            }
            let heading = gtk::Label::builder()
                .label(text(title))
                .xalign(0.0)
                .margin_top(if self.transfer_list.first_child().is_some() {
                    24
                } else {
                    12
                })
                .margin_bottom(12)
                .build();
            heading.add_css_class("heading");
            self.transfer_list.append(&heading);
            let list = gtk::ListBox::builder()
                .selection_mode(gtk::SelectionMode::None)
                .build();
            list.add_css_class("boxed-list");
            for key in keys {
                let row = transfer_row(key.clone());
                list.append(&row.row);
                rows.push(row);
            }
            let (weak, keys) = (Rc::downgrade(self), keys.to_vec());
            list.connect_row_activated(move |_, activated| {
                let key = usize::try_from(activated.index())
                    .ok()
                    .and_then(|index| keys.get(index))
                    .cloned();
                if let (Some(key), Some(app)) = (key, weak.upgrade()) {
                    app.selected.replace(Some(key));
                    app.show_transfers();
                }
            });
            self.transfer_list.append(&list);
        }
    }

    pub(super) fn sync_sidebar_selection(&self) {
        let index = if self.showing_devices.get() {
            DEVICES
        } else {
            TRANSFERS
        };
        if self.sidebar.selected() != index {
            self.sidebar.set_selected(index);
        }
    }
}
