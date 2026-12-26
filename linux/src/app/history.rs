use std::rc::Rc;

use adw::prelude::*;
use vnidrop_gnome::{presentation, session::Snapshot};

use super::{
    i18n::text,
    sidebar::{boxed_list, transfer_row},
    App,
};

impl App {
    /// History sits one level above Home, so Back always returns there.
    pub(super) fn show_history(self: &Rc<Self>) {
        if self.window.visible_dialog().is_some()
            || self
                .content_nav
                .visible_page()
                .is_some_and(|page| page.tag().as_deref() == Some("history"))
        {
            return;
        }
        self.content_nav.pop_to_tag("home");
        self.content_nav.push_by_tag("history");
        self.render();
    }

    /// Finished invitation transfers, newest first, each led by its direction arrow (red when it
    /// failed). A row opens the transfer, whose menu holds Remove from History.
    pub(super) fn render_history(self: &Rc<Self>, snapshot: &Snapshot) {
        let finished = presentation::history(&snapshot.transfers);
        let keys: Vec<_> = finished
            .iter()
            .map(|t| (t.transfer_id, t.direction.clone()))
            .collect();
        self.object::<gtk::Stack>("history_stack")
            .set_visible_child_name(if keys.is_empty() { "empty" } else { "list" });
        let layout = std::format!("{keys:?}");
        if *self.history_layout.borrow() != layout {
            self.history_layout.replace(layout);
            let container = self.object::<gtk::Box>("history_list");
            while let Some(child) = container.first_child() {
                container.remove(&child);
            }
            let mut rows = self.history_rows.borrow_mut();
            rows.clear();
            if !keys.is_empty() {
                let list = boxed_list();
                for key in &keys {
                    let row = transfer_row(key.clone());
                    row.arrow.set_visible(true);
                    row.arrow.set_icon_name(Some(if key.1 == "send" {
                        "vnidrop-arrow-up-symbolic"
                    } else {
                        "vnidrop-arrow-down-symbolic"
                    }));
                    list.append(&row.row);
                    rows.push(row);
                }
                let (weak, opened) = (Rc::downgrade(self), keys.clone());
                list.connect_row_activated(move |_, activated| {
                    let key = usize::try_from(activated.index())
                        .ok()
                        .and_then(|index| opened.get(index))
                        .cloned();
                    if let (Some(key), Some(app)) = (key, weak.upgrade()) {
                        app.selected.replace(Some(key));
                        app.show_transfers();
                    }
                });
                container.append(&list);
                let footer = gtk::Label::builder()
                    .label(text("linux_history_footer"))
                    .xalign(0.0)
                    .wrap(true)
                    .build();
                footer.add_css_class("dim-label");
                footer.add_css_class("caption");
                container.append(&footer);
            }
        }
        for (row, transfer) in self.history_rows.borrow().iter().zip(&finished) {
            self.update_transfer_row(row, transfer, snapshot);
            if transfer.lifecycle == presentation::InvitationStatus::Failed {
                row.arrow.add_css_class("error");
                row.arrow.remove_css_class("dim-label");
            } else {
                row.arrow.remove_css_class("error");
                row.arrow.add_css_class("dim-label");
            }
        }
    }
}
