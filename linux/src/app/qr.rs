use vnidrop_gnome::presentation::InvitationDirection;

use std::rc::Rc;

use adw::prelude::*;
use gtk::{gio, glib};
use vnidrop_gnome::{invitation, presentation, qr::InvitationQr, session::Snapshot};

use super::{dialogs::content, i18n::text, App};

pub(super) struct QrDialog {
    pub dialog: adw::Dialog,
    transfer_id: u64,
    ticket: String,
    pub ready: std::cell::Cell<bool>,
}

impl App {
    pub(super) fn show_qr(self: &Rc<Self>, transfer_id: u64) {
        if self.window.visible_dialog().is_some() {
            return;
        }
        let found = self.snapshot.borrow().as_ref().and_then(|snapshot| {
            snapshot
                .transfers
                .iter()
                .find(|t| t.transfer_id == transfer_id && t.role == InvitationDirection::Send)
                .and_then(|t| {
                    presentation::invitation(t).map(|ticket| {
                        (
                            ticket.to_owned(),
                            t.transfer_name
                                .clone()
                                .unwrap_or_else(|| text("receive_unknown_transfer")),
                        )
                    })
                })
        });
        let Some((ticket, name)) = found else {
            return;
        };
        let (dialog, rows, _) = content("linux_scan_to_receive");
        dialog.set_content_width(460);
        dialog.set_content_height(560);
        rows.set_spacing(14);
        rows.set_margin_top(8);
        let spinner = adw::Spinner::builder()
            .width_request(32)
            .height_request(32)
            .build();
        rows.append(&spinner);
        let title = gtk::Label::builder()
            .label(name.as_str())
            .wrap(true)
            .justify(gtk::Justification::Center)
            .build();
        title.add_css_class("heading");
        rows.append(&title);
        let caption = gtk::Label::builder()
            .label(text("linux_scan_hint"))
            .wrap(true)
            .justify(gtk::Justification::Center)
            .build();
        caption.add_css_class("caption");
        caption.add_css_class("dim-label");
        rows.append(&caption);
        let save = gtk::Button::builder()
            .label(text("linux_save_invitation"))
            .halign(gtk::Align::Center)
            .build();
        let weak = Rc::downgrade(self);
        let (saved_ticket, file_name) = (ticket.clone(), invitation::file_name(&name));
        save.connect_clicked(move |_| {
            if let Some(app) = weak.upgrade() {
                app.save_invitation(saved_ticket.clone(), file_name.clone());
            }
        });
        rows.append(&save);
        let state = Rc::new(QrDialog {
            dialog,
            transfer_id,
            ticket: ticket.clone(),
            ready: std::cell::Cell::new(false),
        });
        let weak = Rc::downgrade(self);
        state.dialog.connect_closed(move |_| {
            if let Some(app) = weak.upgrade() {
                app.qr.borrow_mut().take();
            }
        });
        self.qr.replace(Some(state.clone()));
        super::dialogs::present(&state.dialog, &self.window);
        let weak = Rc::downgrade(&state);
        glib::spawn_future_local(async move {
            let result = gio::spawn_blocking(move || InvitationQr::encode(&ticket)).await;
            let Some(state) = weak.upgrade() else {
                return;
            };
            rows.remove(&spinner);
            match result {
                Ok(Ok(code)) => {
                    let drawing = drawing(code);
                    drawing.set_hexpand(true);
                    drawing.set_content_height(280);
                    rows.prepend(&drawing);
                }
                Ok(Err(_)) | Err(_) => caption.set_label(&text("linux_qr_unavailable")),
            }
            state.ready.set(true);
        });
    }
}

fn drawing(code: InvitationQr) -> gtk::DrawingArea {
    let drawing = gtk::DrawingArea::new();
    drawing.update_property(&[gtk::accessible::Property::Label(&text(
        "transfer_qr_accessibility",
    ))]);
    drawing.set_draw_func(move |_, context, width, height| {
        let scale = (f64::from(width.min(height)) / code.width as f64)
            .floor()
            .max(1.0);
        let x0 = ((f64::from(width) - code.width as f64 * scale) / 2.0).floor();
        let y0 = ((f64::from(height) - code.width as f64 * scale) / 2.0).floor();
        context.set_antialias(gtk::cairo::Antialias::None);
        context.set_source_rgb(1.0, 1.0, 1.0);
        context.rectangle(x0, y0, code.width as f64 * scale, code.width as f64 * scale);
        let _ = context.fill();
        context.set_source_rgb(0.0, 0.0, 0.0);
        for (index, pixel) in code.pixels.iter().enumerate() {
            if *pixel == 0 {
                context.rectangle(
                    x0 + (index % code.width) as f64 * scale,
                    y0 + (index / code.width) as f64 * scale,
                    scale,
                    scale,
                );
            }
        }
        let _ = context.fill();
    });
    drawing
}

/// The transfer page's QR: whole pixels per module on a white tile; a click opens the large one.
pub(super) fn inline(app: &Rc<App>, transfer_id: u64, ticket: &str) -> gtk::Button {
    let tile = gtk::Button::builder()
        .valign(gtk::Align::Center)
        .tooltip_text(text("linux_show_qr"))
        .build();
    tile.add_css_class("qr-tile");
    let spinner = adw::Spinner::builder()
        .width_request(32)
        .height_request(32)
        .build();
    tile.set_child(Some(&spinner));
    let weak = Rc::downgrade(app);
    tile.connect_clicked(move |_| {
        if let Some(app) = weak.upgrade() {
            app.show_qr(transfer_id);
        }
    });
    let (ticket, target) = (ticket.to_owned(), tile.downgrade());
    glib::spawn_future_local(async move {
        let result = gio::spawn_blocking(move || InvitationQr::encode(&ticket)).await;
        let Some(tile) = target.upgrade() else {
            return;
        };
        match result {
            Ok(Ok(code)) => {
                let side = code.width as i32 * (212 / code.width as i32).max(1);
                let drawing = drawing(code);
                drawing.set_content_width(side);
                drawing.set_content_height(side);
                tile.set_child(Some(&drawing));
            }
            Ok(Err(_)) | Err(_) => {
                tile.set_child(Some(&gtk::Image::from_icon_name("image-missing-symbolic")));
                tile.set_tooltip_text(Some(&text("linux_qr_unavailable")));
            }
        }
    });
    tile
}

impl QrDialog {
    pub fn refresh(&self, snapshot: &Snapshot) {
        let current = snapshot
            .transfers
            .iter()
            .find(|t| t.transfer_id == self.transfer_id && t.role == InvitationDirection::Send)
            .and_then(presentation::invitation);
        if current != Some(self.ticket.as_str()) {
            self.dialog.close();
        }
    }
}
