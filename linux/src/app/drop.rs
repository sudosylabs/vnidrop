use std::rc::Rc;

use adw::prelude::*;
use gtk::{gio, glib};
use vnidrop_gnome::devices::{Device, DeviceState};

use super::{devices::device_name, sidebar::boxed_list, App};

fn file_target() -> gtk::DropTarget {
    gtk::DropTarget::new(
        gtk::gdk::FileList::static_type(),
        gtk::gdk::DragAction::COPY,
    )
}

fn files(value: &glib::Value) -> Option<Vec<gio::File>> {
    value
        .get::<gtk::gdk::FileList>()
        .ok()
        .map(|list| list.files())
}

impl App {
    /// Files dropped anywhere start a new share. On a saved device, or on its page, they go to it.
    pub(super) fn connect_drops(self: &Rc<Self>) {
        let target = file_target();
        let weak = Rc::downgrade(self);
        target.connect_enter(move |_, _, _| {
            let Some(app) = weak.upgrade().filter(|app| app.session.borrow().is_some()) else {
                return gtk::gdk::DragAction::empty();
            };
            app.set_dropping(true);
            gtk::gdk::DragAction::COPY
        });
        let weak = Rc::downgrade(self);
        target.connect_leave(move |_| {
            if let Some(app) = weak.upgrade() {
                app.set_dropping(false);
            }
        });
        let weak = Rc::downgrade(self);
        target.connect_drop(move |_, value, _, _| {
            let (Some(app), Some(files)) = (weak.upgrade(), files(value)) else {
                return false;
            };
            let device = app.device_on_page();
            app.drop_files(files, device)
        });
        self.window.add_controller(target);
    }

    fn drop_files(self: &Rc<Self>, files: Vec<gio::File>, device: Option<Device>) -> bool {
        self.set_dropping(false);
        if self.session.borrow().is_none() {
            return false;
        }
        match device {
            Some(device) => self.compose_for_device(device, files),
            None => self.compose(files),
        }
        true
    }

    /// The saved device whose page is open.
    pub(super) fn device_on_page(&self) -> Option<Device> {
        if !self.showing_devices.get() {
            return None;
        }
        let peer = self
            .devices
            .borrow()
            .as_ref()
            .and_then(|view| view.selected.borrow().clone())?;
        self.saved_devices().into_iter().find(|d| d.peer == peer)
    }

    fn saved_devices(&self) -> Vec<Device> {
        self.named_devices()
            .into_iter()
            .filter(|d| matches!(d.state, DeviceState::Saved { .. }))
            .collect()
    }

    /// Saved devices under the drop message, each a place to drop.
    pub(super) fn fill_drop_devices(self: &Rc<Self>) {
        let slot = self.object::<gtk::Box>("drop_devices");
        while let Some(child) = slot.first_child() {
            slot.remove(&child);
        }
        let devices = self.saved_devices();
        slot.set_visible(!devices.is_empty());
        if devices.is_empty() {
            return;
        }
        let list = boxed_list();
        for device in devices {
            let row = adw::ActionRow::builder()
                .title(glib::markup_escape_text(&device_name(&device)))
                .build();
            row.add_css_class("drop-device");
            row.add_prefix(&gtk::Image::from_icon_name(device.icon_name()));
            let target = file_target();
            let weak = Rc::downgrade(self);
            target.connect_drop(move |_, value, _, _| {
                let (Some(app), Some(files)) = (weak.upgrade(), files(value)) else {
                    return false;
                };
                app.drop_files(files, Some(device.clone()))
            });
            row.add_controller(target);
            list.append(&row);
        }
        slot.append(&list);
    }
}
