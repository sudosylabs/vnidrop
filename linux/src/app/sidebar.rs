use std::{
    collections::{BTreeSet, HashMap},
    rc::Rc,
};

use adw::prelude::*;
use gtk::{gio, glib};
use vnidrop_gnome::{
    devices::{Device, DeviceState},
    presentation::{self, InvitationDirection, InvitationStatus, ReceiverStatus},
    progress,
    session::Snapshot,
    targeted,
};

use super::{
    devices::{decisions, device_name},
    i18n::{format, text},
    widgets::follow_brand_mark,
    App,
};

pub(super) struct TransferRow<Key = (u64, String)> {
    pub key: Key,
    pub row: gtk::ListBoxRow,
    /// History's direction arrow; hidden on Home, where the section already says what runs.
    pub arrow: gtk::Image,
    thumbnail: gtk::Box,
    pub title: gtk::Label,
    percent: gtk::Label,
    pub subtitle: gtk::Label,
    date: gtk::Label,
    pub bar: gtk::ProgressBar,
}

/// An incoming direct transfer on Home, keyed by its id. Resume stays in the row while the
/// transfer is interrupted, so the same row shows what resuming did.
pub(super) struct DirectRow {
    pub row: TransferRow<String>,
    pub resume: gtk::Button,
}

impl<Key> TransferRow<Key> {
    fn set_file_icon(&self, name: &str, files: u64) {
        let image = gtk::Image::from_gicon(&thumbnail_icon(name, files));
        image.set_pixel_size(32);
        image.set_hexpand(true);
        self.thumbnail.append(&image);
    }

    /// An empty bar would read as 0% where the amount is unknown, as for a share.
    fn set_fraction(&self, fraction: Option<f64>) {
        self.percent.set_visible(fraction.is_some());
        if let Some(fraction) = fraction {
            self.percent.set_label(&format(
                "format_percent",
                &[("percent", &((fraction * 100.0).floor() as u32).to_string())],
            ));
        }
        self.bar.set_visible(fraction.is_some());
        super::widgets::animate_fraction(&self.bar, fraction.unwrap_or(0.0));
    }
}

fn plain_label(css: &[&str]) -> gtk::Label {
    let label = gtk::Label::builder().xalign(0.0).build();
    for class in css {
        label.add_css_class(class);
    }
    label
}

pub(super) fn transfer_row<Key>(key: Key) -> TransferRow<Key> {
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
    let arrow = gtk::Image::builder()
        .visible(false)
        .valign(gtk::Align::Center)
        .build();
    let content = gtk::Box::new(gtk::Orientation::Horizontal, 12);
    content.add_css_class("transfer-row");
    content.append(&arrow);
    content.append(&thumbnail);
    content.append(&column);
    content.append(&date);
    content.append(&gtk::Image::from_icon_name("go-next-symbolic"));
    let row = gtk::ListBoxRow::builder().child(&content).build();
    TransferRow {
        key,
        row,
        arrow,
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
    pub(super) fn render_home(self: &Rc<Self>, snapshot: &Snapshot) {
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

        // Home is task-first: what is running, what needs a decision, then saved devices.
        // Past transfers stay with each device.
        let devices = self.named_devices();
        let attention: Vec<_> = devices
            .iter()
            .filter(|d| d.needs_attention())
            .cloned()
            .collect();
        let offers: Vec<_> = snapshot
            .offers
            .iter()
            .map(|offer| {
                let sender = devices
                    .iter()
                    .find(|d| d.peer == offer.sender_endpoint_id)
                    .cloned();
                (offer.clone(), sender)
            })
            .collect();
        let mut direct: Vec<_> = snapshot
            .targeted
            .iter()
            .filter(|t| targeted::shows_progress(t))
            .filter_map(|t| {
                let device = devices.iter().find(|d| d.peer == targeted::peer(t))?;
                Some((t, device.clone()))
            })
            .collect();
        direct.sort_by_key(|(t, _)| std::cmp::Reverse(t.created_at));
        let saved: Vec<_> = devices
            .into_iter()
            .filter(|d| {
                matches!(
                    d.state,
                    DeviceState::Saved { .. }
                        | DeviceState::Outgoing { .. }
                        | DeviceState::Unavailable
                )
            })
            .map(|device| {
                let seen = snapshot
                    .devices
                    .saved
                    .iter()
                    .find(|s| s.endpoint_id == device.peer)
                    .and_then(|s| s.last_authenticated_at);
                (device, seen)
            })
            .collect();
        let active: Vec<_> = snapshot
            .transfers
            .iter()
            .filter(|t| presentation::is_active(t))
            .map(|t| (t.transfer_id, t.direction.clone()))
            .collect();
        let busy = self.device_busy.borrow().clone();
        let layout = std::format!(
            "{:?}",
            (
                &active,
                direct.iter().map(|(t, d)| (&t.id, d)).collect::<Vec<_>>(),
                &attention,
                offers
                    .iter()
                    .map(|(o, d)| (
                        &o.transfer_id,
                        &o.transfer_name,
                        d.as_ref().map(device_name)
                    ))
                    .collect::<Vec<_>>(),
                &saved,
                &busy,
            )
        );
        if *self.sidebar_layout.borrow() != layout {
            self.sidebar_layout.replace(layout);
            self.rebuild_home(&active, &direct, &attention, &offers, &saved, &busy);
        }

        let transfers: HashMap<_, _> = snapshot
            .transfers
            .iter()
            .map(|t| ((t.transfer_id, t.direction.clone()), t))
            .collect();
        for row in self.rows.borrow().iter() {
            if let Some(transfer) = transfers.get(&row.key) {
                self.update_transfer_row(row, transfer, snapshot);
            }
        }
        for row in self.direct_rows.borrow().iter() {
            if let Some((transfer, _)) = direct.iter().find(|(t, _)| t.id == row.row.key) {
                self.update_direct_row(row, transfer);
            }
        }
    }

    fn update_direct_row(&self, row: &DirectRow, transfer: &vnidrop::TargetedTransfer) {
        let line = &row.row;
        line.title.set_label(&transfer.transfer_name);
        if line.thumbnail.first_child().is_none() {
            line.set_file_icon(&transfer.transfer_name, transfer.file_count);
        }
        line.subtitle.set_label(&format(
            "format_separated_pair",
            &[
                ("first", &text(targeted::status_key(transfer.state))),
                ("second", &glib::format_size(transfer.total_size)),
            ],
        ));
        let progress = progress::Progress {
            label: targeted::status_key(transfer.state),
            bytes: Some(transfer.verified_bytes),
            total: Some(transfer.total_size),
        };
        line.set_fraction(progress.fraction());
        line.date.set_visible(false);
        row.resume
            .set_visible(targeted::actions(transfer).contains(&targeted::Action::Resume));
        row.resume
            .set_sensitive(!self.targeted_busy.borrow().contains(&transfer.id));
    }

    /// Fills a Home or History row from its transfer: name, thumbnail, status, progress and date.
    pub(super) fn update_transfer_row(
        &self,
        row: &TransferRow,
        transfer: &presentation::InvitationTransfer,
        snapshot: &Snapshot,
    ) {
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
            row.set_file_icon(&title, transfer.file_count);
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
                            progress::for_receiver(&snapshot.sender_progress, request)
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
        row.set_fraction(live.as_ref().and_then(progress::Progress::fraction));
        let active = presentation::is_active(transfer);
        row.date.set_visible(!active);
        row.date.set_label(&short_date(transfer.updated_at));
    }

    fn rebuild_home(
        self: &Rc<Self>,
        active: &[(u64, String)],
        direct: &[(&vnidrop::TargetedTransfer, Device)],
        attention: &[Device],
        offers: &[(vnidrop::PendingTargetedOffer, Option<Device>)],
        saved: &[(Device, Option<i64>)],
        busy: &BTreeSet<String>,
    ) {
        let mut rows = self.rows.borrow_mut();
        rows.clear();
        let mut direct_rows = self.direct_rows.borrow_mut();
        direct_rows.clear();
        while let Some(child) = self.transfer_list.first_child() {
            self.transfer_list.remove(&child);
        }
        // Decisions and live transfers must stay above the fold in a compact window.
        let compact =
            !active.is_empty() || !direct.is_empty() || !attention.is_empty() || !offers.is_empty();
        self.transfer_list.append(&self.home_hero(compact));
        if !active.is_empty() || !direct.is_empty() {
            self.transfer_list
                .append(&section_title("transfers_section_active"));
            let list = boxed_list();
            for (transfer, _) in direct {
                let row = self.direct_row(transfer.id.clone());
                list.append(&row.row.row);
                direct_rows.push(row);
            }
            for key in active {
                let row = transfer_row(key.clone());
                list.append(&row.row);
                rows.push(row);
            }
            let (weak, keys) = (Rc::downgrade(self), active.to_vec());
            let devices: Vec<_> = direct.iter().map(|(_, device)| device.clone()).collect();
            list.connect_row_activated(move |_, activated| {
                let (Ok(index), Some(app)) = (usize::try_from(activated.index()), weak.upgrade())
                else {
                    return;
                };
                if let Some(device) = devices.get(index) {
                    app.open_device(device);
                } else if let Some(key) = keys.get(index - devices.len()).cloned() {
                    app.selected.replace(Some(key));
                    app.show_transfers();
                }
            });
            self.transfer_list.append(&list);
        }
        if !attention.is_empty() || !offers.is_empty() {
            self.transfer_list
                .append(&section_title("linux_needs_attention"));
            self.transfer_list
                .append(&self.attention_list(attention, offers, busy));
        }
        self.transfer_list
            .append(&section_title("linux_saved_devices"));
        let list = boxed_list();
        if saved.is_empty() {
            list.append(&super::send_details::placeholder(
                "linux_no_saved_devices",
                "linux_no_saved_devices_body",
            ));
        }
        for (device, seen) in saved {
            let row = adw::ActionRow::builder()
                .title(glib::markup_escape_text(&device_name(device)))
                .activatable(true)
                .build();
            if matches!(device.state, DeviceState::Outgoing { .. }) {
                row.set_subtitle(&text("saved_devices_pending_outgoing"));
            } else if let Some(seen) = seen {
                row.set_subtitle(&format(
                    "saved_devices_last_seen",
                    &[("time", &last_seen_day(*seen))],
                ));
            }
            row.add_prefix(&gtk::Image::from_icon_name(device.icon_name()));
            row.add_suffix(&gtk::Image::from_icon_name("go-next-symbolic"));
            let (weak, target) = (Rc::downgrade(self), device.clone());
            row.connect_activated(move |_| {
                if let Some(app) = weak.upgrade() {
                    app.open_device(&target);
                }
            });
            list.append(&row);
        }
        self.transfer_list.append(&list);
    }

    fn direct_row(self: &Rc<Self>, id: String) -> DirectRow {
        let row = transfer_row(id.clone());
        let resume = gtk::Button::builder()
            .label(text("saved_devices_transfer_resume"))
            .valign(gtk::Align::Center)
            .build();
        let weak = Rc::downgrade(self);
        resume.connect_clicked(move |_| {
            if let Some(app) = weak.upgrade() {
                app.resume_direct(id.clone());
            }
        });
        if let Some(content) = row.row.child().and_downcast::<gtk::Box>() {
            content.insert_child_after(&resume, Some(&row.date));
        }
        DirectRow { row, resume }
    }

    /// Pairing decisions answer in place. Offers open their device, where Receive and
    /// Decline live with that device's other transfers.
    fn attention_list(
        self: &Rc<Self>,
        attention: &[Device],
        offers: &[(vnidrop::PendingTargetedOffer, Option<Device>)],
        busy: &BTreeSet<String>,
    ) -> gtk::ListBox {
        let list = boxed_list();
        for (offer, sender) in offers {
            let sender_name = sender
                .as_ref()
                .map(device_name)
                .unwrap_or_else(|| text("transfer_nearby_device"));
            let row = adw::ActionRow::builder()
                .title(glib::markup_escape_text(&offer.transfer_name))
                .subtitle(glib::markup_escape_text(&format(
                    "saved_devices_transfer_direction_incoming",
                    &[("device", &sender_name)],
                )))
                .activatable(sender.is_some())
                .build();
            row.add_prefix(&gtk::Image::from_icon_name("folder-download-symbolic"));
            if let Some(sender) = sender.clone() {
                row.add_suffix(&gtk::Image::from_icon_name("go-next-symbolic"));
                let weak = Rc::downgrade(self);
                row.connect_activated(move |_| {
                    if let Some(app) = weak.upgrade() {
                        app.open_device(&sender);
                    }
                });
            }
            list.append(&row);
        }
        for device in attention {
            let row = adw::ActionRow::builder()
                .title(glib::markup_escape_text(&device_name(device)))
                .subtitle(text(match device.state {
                    DeviceState::Incoming { .. } => "saved_devices_pending_incoming",
                    _ => "saved_devices_eligibility_title",
                }))
                .build();
            row.add_prefix(&gtk::Image::from_icon_name(device.icon_name()));
            let buttons = gtk::Box::builder()
                .spacing(6)
                .valign(gtk::Align::Center)
                .sensitive(!busy.contains(&device.peer))
                .build();
            for (key, action, suggested) in decisions(&device.state) {
                let button = gtk::Button::with_label(&text(key));
                if suggested {
                    button.add_css_class("suggested-action");
                }
                let (weak, target) = (Rc::downgrade(self), device.clone());
                button.connect_clicked(move |_| {
                    if let Some(app) = weak.upgrade() {
                        app.device_action(target.clone(), action.clone());
                    }
                });
                buttons.append(&button);
            }
            row.add_suffix(&buttons);
            list.append(&row);
        }
        list
    }

    /// The mark, “Send or Receive Files” and the two actions, as a status page head.
    /// Compact keeps only the two actions, side by side, so what follows stays in view.
    fn home_hero(&self, compact: bool) -> gtk::Box {
        let hero = gtk::Box::builder()
            .orientation(gtk::Orientation::Vertical)
            .spacing(12)
            .margin_top(if compact { 12 } else { 24 })
            .margin_bottom(if compact { 0 } else { 12 })
            .halign(gtk::Align::Center)
            .name("home_hero")
            .build();
        if compact {
            hero.add_css_class("compact");
        } else {
            let mark = gtk::Image::new();
            follow_brand_mark(&mark, "icon-name");
            mark.set_pixel_size(72);
            mark.set_margin_bottom(12);
            hero.append(&mark);
            let title = gtk::Label::builder()
                .label(text("mac_home_title"))
                .wrap(true)
                .justify(gtk::Justification::Center)
                .build();
            title.add_css_class("title-1");
            hero.append(&title);
            let body = gtk::Label::builder()
                .label(text("linux_home_body"))
                .wrap(true)
                .justify(gtk::Justification::Center)
                .max_width_chars(36)
                .build();
            body.add_css_class("dim-label");
            hero.append(&body);
        }
        let actions = gtk::Box::builder()
            .orientation(if compact {
                gtk::Orientation::Horizontal
            } else {
                gtk::Orientation::Vertical
            })
            .spacing(12)
            .halign(gtk::Align::Center)
            .margin_top(if compact { 0 } else { 12 })
            .build();
        for (key, action, suggested, id) in [
            ("linux_send_files_ellipsis", "app.send", true, "home_send"),
            ("linux_receive_ellipsis", "app.open", false, "home_receive"),
        ] {
            let button = gtk::Button::builder()
                .label(text(key))
                .action_name(action)
                .name(id)
                .build();
            button.set_width_request(150);
            button.add_css_class("pill");
            if suggested {
                button.add_css_class("suggested-action");
            }
            actions.append(&button);
        }
        hero.append(&actions);
        hero
    }
}

fn section_title(key: &str) -> gtk::Label {
    let label = gtk::Label::builder()
        .label(text(key))
        .xalign(0.0)
        .margin_top(24)
        .margin_bottom(12)
        .build();
    label.add_css_class("heading");
    label
}

pub(super) fn boxed_list() -> gtk::ListBox {
    let list = gtk::ListBox::builder()
        .selection_mode(gtk::SelectionMode::None)
        .build();
    list.add_css_class("boxed-list");
    list
}

/// “today”, “Yesterday”, a weekday or a date, for “Last seen …”.
pub(super) fn last_seen_day(milliseconds: i64) -> String {
    let (Ok(then), Ok(now)) = (
        glib::DateTime::from_unix_local(milliseconds / 1000),
        glib::DateTime::now_local(),
    ) else {
        return String::new();
    };
    if now.year() == then.year() && now.day_of_year() == then.day_of_year() {
        text("linux_today")
    } else {
        short_date(milliseconds)
    }
}
