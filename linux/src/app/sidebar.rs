use std::{collections::HashMap, rc::Rc};

use adw::prelude::*;
use gtk::glib;
use vnidrop_gnome::{
    devices::{Device, DeviceState},
    presentation::{self, InvitationDirection, InvitationStatus, ReceiverStatus},
    progress,
    session::Snapshot,
};

use super::{
    devices::device_name,
    i18n::{format, text},
    App,
};

pub(super) struct TransferRow {
    pub key: (u64, String),
    pub item: adw::SidebarItem,
}

#[derive(Clone)]
pub(super) enum Entry {
    Transfer((u64, String)),
    ReviewDevices,
    Blocked,
    Device(Device),
}

fn item(title: &str, icon: &str) -> adw::SidebarItem {
    // Files dragged over the window start a send; they must not switch the selection.
    adw::SidebarItem::builder()
        .title(title)
        .icon_name(icon)
        .drag_motion_activate(false)
        .build()
}

impl App {
    pub(super) fn connect_sidebar(self: &Rc<Self>) {
        let weak = Rc::downgrade(self);
        self.sidebar.connect_activated(move |_, index| {
            let Some(app) = weak.upgrade() else {
                return;
            };
            let entry = app
                .sidebar_entries
                .borrow()
                .iter()
                .find(|(item, _)| item.index() == index)
                .map(|(_, entry)| entry.clone());
            match entry {
                Some(Entry::Transfer(key)) => {
                    app.selected.replace(Some(key));
                    app.show_transfers();
                    app.split.set_show_content(true);
                }
                Some(entry @ (Entry::ReviewDevices | Entry::Blocked | Entry::Device(_))) => {
                    app.show_devices();
                    let view = app.devices.borrow().clone();
                    match (view, entry) {
                        (Some(view), Entry::Device(device)) => view.show_device(&app, device),
                        (Some(view), Entry::Blocked) => view.show_overview(&app, true),
                        (Some(view), _) => view.show_overview(&app, false),
                        (None, _) => {}
                    }
                }
                None => {}
            }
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
        if let Some(first) = pending.first() {
            let device = first
                .receiver_name
                .as_deref()
                .or(first.receiver_device_name.as_deref())
                .map(str::to_owned)
                .unwrap_or_else(|| text("approval_nearby_device"));
            let count = pending.len().to_string();
            self.object::<gtk::Label>("requests_count")
                .set_label(&count);
            self.object::<gtk::Label>("requests_title")
                .set_label(&format("linux_transfer_attention", &[("count", &count)]));
            self.object::<gtk::Label>("requests_subtitle")
                .set_label(&if pending.len() == 1 {
                    device
                } else {
                    format(
                        "approval_requesters_summary",
                        &[
                            ("device", &device),
                            ("count", &(pending.len() - 1).to_string()),
                        ],
                    )
                });
        }
        self.object::<gtk::Revealer>("requests")
            .set_reveal_child(!pending.is_empty());

        let devices = snapshot.devices.list(glib::real_time() / 1000);
        let attention =
            devices.iter().filter(|d| d.needs_attention()).count() + snapshot.offers.len();
        let busy = self.device_busy.borrow().clone();
        let (mut active, mut earlier) = (Vec::new(), Vec::new());
        for transfer in &snapshot.transfers {
            let key = (transfer.transfer_id, transfer.direction.clone());
            if presentation::is_active(transfer) {
                active.push(key);
            } else {
                earlier.push(key);
            }
        }
        let layout = serde_json::to_string(&(
            &active,
            &earlier,
            attention,
            devices
                .iter()
                .map(|d| {
                    (
                        &d.peer,
                        device_name(d),
                        d.status_key(),
                        busy.contains(&d.peer),
                    )
                })
                .collect::<Vec<_>>(),
        ))
        .unwrap();
        if *self.sidebar_layout.borrow() != layout {
            self.sidebar_layout.replace(layout);
            self.rebuild_sidebar(&active, &earlier, attention, &devices, &busy);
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
            let preview = (row.key.1 == "send")
                .then(|| self.previews.borrow().get(&row.key.0).cloned())
                .flatten();
            if let Some(texture) = preview {
                row.item.set_icon_name(None);
                row.item.set_icon_paintable(Some(&texture));
            } else {
                row.item.set_icon_paintable(None::<&gtk::gdk::Paintable>);
                row.item.set_icon_name(Some(if row.key.1 == "send" {
                    "go-up-symbolic"
                } else {
                    "go-down-symbolic"
                }));
            }
            let title = transfer
                .transfer_name
                .clone()
                .unwrap_or_else(|| text("receive_unknown_transfer"));
            row.item.set_title(Some(&title));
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
            // Sidebar items cannot host a progress bar: page mode re-parents suffix widgets.
            let status = match live.as_ref().and_then(progress::Progress::fraction) {
                Some(fraction) => format(
                    "format_separated_pair",
                    &[
                        (
                            "first",
                            &format(
                                "format_percent",
                                &[("percent", &((fraction * 100.0).floor() as u32).to_string())],
                            ),
                        ),
                        ("second", &status),
                    ],
                ),
                None => status,
            };
            row.item.set_subtitle(Some(&std::format!(
                "{} · {} · {}",
                status,
                format(
                    "transfer_file_count",
                    &[("count", &transfer.file_count.to_string())]
                ),
                glib::format_size(transfer.total_size)
            )));
        }
        self.sync_sidebar_selection();
    }

    fn rebuild_sidebar(
        &self,
        active: &[(u64, String)],
        earlier: &[(u64, String)],
        attention: usize,
        devices: &[Device],
        busy: &std::collections::BTreeSet<String>,
    ) {
        let mut rows = self.rows.borrow_mut();
        let mut entries = self.sidebar_entries.borrow_mut();
        rows.clear();
        entries.clear();
        self.sidebar.remove_all();
        for (title, keys) in [
            ("transfers_section_active", active),
            ("transfers_section_earlier", earlier),
        ] {
            if keys.is_empty() {
                continue;
            }
            let section = adw::SidebarSection::new();
            section.set_title(Some(&text(title)));
            for key in keys {
                let row = item(
                    "",
                    if key.1 == "send" {
                        "go-up-symbolic"
                    } else {
                        "go-down-symbolic"
                    },
                );
                section.append(row.clone());
                entries.push((row.clone(), Entry::Transfer(key.clone())));
                rows.push(TransferRow {
                    key: key.clone(),
                    item: row,
                });
            }
            self.sidebar.append(section);
        }
        if attention == 0 && devices.is_empty() {
            return;
        }
        let section = adw::SidebarSection::new();
        section.set_title(Some(&text("nav_saved_devices")));
        if attention != 0 {
            let review = item(
                &format(
                    "linux_device_attention",
                    &[("count", &attention.to_string())],
                ),
                "dialog-question-symbolic",
            );
            section.append(review.clone());
            entries.push((review, Entry::ReviewDevices));
        }
        let mut blocked = 0;
        for device in devices {
            if matches!(device.state, DeviceState::Blocked) {
                blocked += 1;
                continue;
            }
            let row = item(&device_name(device), "computer-symbolic");
            row.set_subtitle(Some(&text(device.status_key())));
            row.set_enabled(!busy.contains(&device.peer));
            section.append(row.clone());
            entries.push((row, Entry::Device(device.clone())));
        }
        if blocked != 0 {
            let row = item(
                &text("linux_blocked_devices"),
                "action-unavailable-symbolic",
            );
            row.set_subtitle(Some(&format(
                "blocked_devices_count",
                &[("count", &blocked.to_string())],
            )));
            section.append(row.clone());
            entries.push((row, Entry::Blocked));
        }
        self.sidebar.append(section);
    }

    pub(super) fn sync_sidebar_selection(&self) {
        let selected = self.selected.borrow();
        let devices = self
            .devices
            .borrow()
            .clone()
            .filter(|_| self.showing_devices.get());
        let index = if let Some(view) = devices {
            let peer = view.selected.borrow().clone();
            let blocked = view.blocked.get();
            self.sidebar_entries
                .borrow()
                .iter()
                .find(|(_, entry)| match (entry, &peer) {
                    (Entry::Device(device), Some(peer)) => device.peer == *peer,
                    (Entry::Blocked, None) => blocked,
                    (Entry::ReviewDevices, None) => !blocked,
                    _ => false,
                })
                .map(|(item, _)| item.index())
        } else {
            self.rows
                .borrow()
                .iter()
                .find(|row| Some(&row.key) == selected.as_ref())
                .map(|row| row.item.index())
        };
        let index = index.unwrap_or(gtk::INVALID_LIST_POSITION);
        if self.sidebar.selected() != index {
            self.sidebar.set_selected(index);
        }
    }
}
