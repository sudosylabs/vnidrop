use std::{rc::Rc, sync::Arc};

use adw::prelude::*;
use gtk::{gio, glib};
use vnidrop::ShareMetadataInput;
use vnidrop_gnome::{
    composer::{SelectionMode, Submission, TransferDraft},
    devices::Device,
    draft::{self, Preparation},
};

use super::{
    i18n::{format, text},
    App,
};

/// The share being prepared from the last pick, so its page can cancel the import.
pub(super) struct Composer {
    pub(super) preparation: Arc<Preparation>,
}

fn multiple_files_name(count: usize) -> String {
    format(
        "send_default_transfer_name",
        &[("count", &count.to_string())],
    )
}

fn is_invitation(file: &gio::File) -> bool {
    file.path()
        .and_then(|path| path.extension().map(|e| e.eq_ignore_ascii_case("vnd")))
        .unwrap_or(false)
}

/// The dialog owns the draft. Only its confirmation button can submit it.
pub(super) struct Review {
    dialog: glib::WeakRef<adw::Dialog>,
    draft: std::cell::RefCell<TransferDraft>,
    name: adw::EntryRow,
    list: gtk::ListBox,
    files: gtk::Button,
    folder: gtk::Button,
    confirm: gtk::Button,
    error: gtk::Label,
}

impl Review {
    pub(super) fn open(
        app: &Rc<App>,
        target: Option<Device>,
        initial: Vec<gio::File>,
        pick_folder: bool,
    ) {
        let (dialog, rows, header) = super::dialogs::content("linux_new_transfer");
        let cancel = gtk::Button::with_label(&text("button_cancel"));
        let confirm = gtk::Button::with_label(&text(if target.is_some() {
            "send_title"
        } else {
            "linux_create_invitation"
        }));
        confirm.add_css_class("suggested-action");
        header.set_show_end_title_buttons(false);
        header.set_show_start_title_buttons(false);
        header.pack_start(&cancel);
        header.pack_end(&confirm);
        if let Some(device) = &target {
            let recipient = adw::PreferencesGroup::new();
            recipient.add(&super::dialogs::fact(
                "linux_targeted_recipient",
                &super::devices::device_name(device),
            ));
            rows.append(&recipient);
        }
        let files = gtk::Button::with_label(&text("linux_choose_files_ellipsis"));
        let folder = gtk::Button::with_label(&text("linux_choose_folder_ellipsis"));
        let pickers = gtk::Box::new(gtk::Orientation::Vertical, 8);
        pickers.append(&files);
        pickers.append(&folder);
        let list = gtk::ListBox::new();
        list.add_css_class("boxed-list");
        list.set_selection_mode(gtk::SelectionMode::None);
        rows.append(&list);
        rows.append(&pickers);
        let name = adw::EntryRow::builder()
            .title(text("field_transfer_name"))
            .build();
        let details = adw::PreferencesGroup::new();
        details.add(&name);
        rows.append(&details);
        let ask = adw::SwitchRow::builder()
            .title(text("linux_ask_each_receiver"))
            .active(true)
            .build();
        if target.is_none() {
            details.add(&ask);
            let warning = gtk::Label::builder()
                .label(text("send_access_anyone_warning"))
                .wrap(true)
                .xalign(0.0)
                .build();
            warning.add_css_class("warning");
            ask.bind_property("active", &warning, "visible")
                .invert_boolean()
                .sync_create()
                .build();
            rows.append(&warning);
        }
        let error = gtk::Label::builder().wrap(true).visible(false).build();
        error.add_css_class("error");
        rows.append(&error);
        let review = Rc::new(Self {
            dialog: dialog.downgrade(),
            draft: std::cell::RefCell::new(TransferDraft::new(
                app.preferences.borrow().username.clone(),
            )),
            name,
            list,
            files,
            folder,
            confirm,
            error,
        });
        let weak = Rc::downgrade(&review);
        review
            .name
            .connect_notify_local(Some("text"), move |entry, _| {
                if let Some(review) = weak.upgrade() {
                    let mut draft = review.draft.borrow_mut();
                    if draft.transfer_name() != entry.text().as_str() {
                        draft.change_transfer_name(entry.text().into());
                    }
                    review.confirm.set_sensitive(draft.can_submit());
                }
            });
        for (button, folder) in [(&review.files, false), (&review.folder, true)] {
            let weak = Rc::downgrade(&review);
            let window = app.window.downgrade();
            button.connect_clicked(move |_| {
                if let (Some(review), Some(window)) = (weak.upgrade(), window.upgrade()) {
                    review.pick(&window, folder, vec![]);
                }
            });
        }
        let weak = Rc::downgrade(&review);
        let owner = Rc::downgrade(app);
        review.confirm.connect_clicked(move |_| {
            let (Some(review), Some(app)) = (weak.upgrade(), owner.upgrade()) else {
                return;
            };
            if app.closing.get() {
                return;
            }
            let mut draft = review.draft.borrow_mut();
            if target.is_none() && !ask.is_active() {
                draft.change_access_mode(vnidrop::TransferAccessMode::Public);
            }
            let Some(submission) = draft.begin_submission() else {
                return;
            };
            drop(draft);
            if let Some(dialog) = review.dialog.upgrade() {
                dialog.force_close();
            }
            match target.clone() {
                Some(device) => app.submit_targeted(device, submission),
                None => app.submit(submission),
            }
        });
        let weak = dialog.downgrade();
        cancel.connect_clicked(move |_| {
            if let Some(dialog) = weak.upgrade() {
                dialog.close();
            }
        });
        let state = review.clone();
        dialog.connect_closed(move |_| {
            state.draft.borrow_mut().dismiss();
        });
        review.render();
        super::dialogs::present(&dialog, &app.window);
        if pick_folder || !initial.is_empty() {
            review.pick(&app.window, pick_folder, initial);
        }
    }

    fn render(self: &Rc<Self>) {
        let draft = self.draft.borrow();
        let empty = draft.sources().is_empty();
        self.folder.set_visible(empty);
        self.files
            .set_visible(!draft.sources().iter().any(|item| item.source.is_directory));
        self.files.set_label(&text(if empty {
            "linux_choose_files_ellipsis"
        } else {
            "linux_add_files"
        }));
        self.list.set_visible(!empty);
        self.list.remove_all();
        for item in draft.sources() {
            let row = adw::ActionRow::builder()
                .use_markup(false)
                .title(
                    item.source
                        .display_name
                        .as_deref()
                        .unwrap_or(&item.source.value),
                )
                .build();
            row.add_prefix(&gtk::Image::from_icon_name(if item.source.is_directory {
                "folder-symbolic"
            } else {
                "text-x-generic-symbolic"
            }));
            let remove = gtk::Button::builder()
                .icon_name("list-remove-symbolic")
                .tooltip_text(text("button_remove_file"))
                .valign(gtk::Align::Center)
                .build();
            remove.add_css_class("flat");
            let id = item.id;
            let weak = Rc::downgrade(self);
            remove.connect_clicked(move |_| {
                if let Some(review) = weak.upgrade() {
                    review
                        .draft
                        .borrow_mut()
                        .remove_source(id, multiple_files_name);
                    review.render();
                }
            });
            row.add_suffix(&remove);
            self.list.append(&row);
        }
        self.confirm.set_sensitive(draft.can_submit());
        let name = draft.transfer_name().to_owned();
        drop(draft);
        if self.name.text().as_str() != name {
            self.name.set_text(&name);
        }
    }

    fn pick(
        self: &Rc<Self>,
        window: &adw::ApplicationWindow,
        folder: bool,
        initial: Vec<gio::File>,
    ) {
        let Some(request) = self.draft.borrow_mut().begin_pick(SelectionMode::Add) else {
            return;
        };
        self.error.set_visible(false);
        self.confirm.set_sensitive(false);
        self.files.set_sensitive(false);
        self.folder.set_sensitive(false);
        self.list.set_sensitive(false);
        self.name.set_sensitive(false);
        let review = self.clone();
        let window = window.clone();
        glib::spawn_future_local(async move {
            let result = Self::sources(&window, folder, initial).await;
            let result =
                review
                    .draft
                    .borrow_mut()
                    .complete_pick(request, result, multiple_files_name);
            if let Err(key) = result {
                review.error.set_label(&text(key));
                review.error.set_visible(true);
            }
            review.files.set_sensitive(true);
            review.folder.set_sensitive(true);
            review.list.set_sensitive(true);
            review.render();
            review.name.set_sensitive(true);
        });
    }

    async fn sources(
        window: &adw::ApplicationWindow,
        folder: bool,
        initial: Vec<gio::File>,
    ) -> Result<Vec<vnidrop::ShareSource>, &'static str> {
        let files = if initial.is_empty() {
            let picker = gtk::FileDialog::builder()
                .title(text(if folder {
                    "button_choose_folder"
                } else {
                    "button_choose_files"
                }))
                .build();
            let picked = if folder {
                picker
                    .select_folder_future(Some(window))
                    .await
                    .map(|file| vec![file])
            } else {
                picker
                    .open_multiple_future(Some(window))
                    .await
                    .and_then(|files| {
                        files
                            .iter::<gio::File>()
                            .collect::<Result<Vec<_>, _>>()
                            .map_err(|_| {
                                glib::Error::new(gtk::DialogError::Failed, "Invalid file selection")
                            })
                    })
            };
            match picked {
                Ok(files) => files,
                Err(error) if error.matches(gtk::DialogError::Dismissed) => return Ok(vec![]),
                Err(_) => return Err("error_selection_failed"),
            }
        } else {
            initial
        };
        let paths = files
            .iter()
            .map(gio::File::path)
            .collect::<Option<Vec<_>>>()
            .ok_or("linux_local_files_only")?;
        gio::spawn_blocking(move || draft::sources(paths))
            .await
            .unwrap_or(Err("error_generic"))
    }
}

impl App {
    pub(super) fn compose(self: &Rc<Self>, files: Vec<gio::File>) {
        if !self.can_compose() {
            return;
        }
        if files.len() == 1 && is_invitation(&files[0]) {
            self.enqueue_invitation(files[0].clone());
            return;
        }
        Review::open(self, None, files, false);
    }

    pub(super) fn compose_folder(self: &Rc<Self>) {
        if self.can_compose() {
            Review::open(self, None, vec![], true);
        }
    }

    pub(super) fn compose_for_device(self: &Rc<Self>, target: Device, files: Vec<gio::File>) {
        if self.can_compose() {
            Review::open(self, Some(target), files, false);
        }
    }

    fn can_compose(&self) -> bool {
        self.session.borrow().is_some()
            && !self.closing.get()
            && self.composer.borrow().is_none()
            && self.window.visible_dialog().is_none()
    }

    fn submit(self: &Rc<Self>, submission: Submission) {
        if self.closing.get() || self.composer.borrow().is_some() {
            return;
        }
        let preview_source = (submission.sources.len() == 1 && !submission.sources[0].is_directory)
            .then(|| std::path::PathBuf::from(&submission.sources[0].value));
        let preparation = Preparation::new();
        let metadata = ShareMetadataInput {
            transfer_id: preparation.id,
            transfer_name: Some(submission.transfer_name),
            sender_name: Some(submission.sender_name),
            access_mode: submission.access_mode,
        };
        self.composer.replace(Some(Rc::new(Composer {
            preparation: preparation.clone(),
        })));
        // The import is recorded under this id, so its page opens while files are prepared.
        self.selected.replace(Some((preparation.id, "send".into())));
        self.show_transfers();
        let completion = preparation.clone();
        self.dispatch_background(
            true,
            move |session| preparation.run(&session, submission.sources, metadata),
            move |app, result| {
                app.composer.borrow_mut().take();
                let result = if completion.is_cancelled() {
                    Err("progress_cancelled")
                } else {
                    result
                };
                match result {
                    Ok(share) => {
                        if let Some(source) = preview_source {
                            app.save_preview(share.transfer_id, source);
                        }
                        app.selected
                            .replace(Some((share.transfer_id, "send".into())));
                        app.show_transfers();
                    }
                    Err(key) => {
                        if key != "progress_cancelled" {
                            app.error(key);
                        }
                    }
                }
                app.refresh();
            },
        );
    }

    fn submit_targeted(self: &Rc<Self>, target: Device, submission: Submission) {
        let preparation = vnidrop_gnome::targeted::Preparation::new();
        self.dispatch_background(
            true,
            move |session| preparation.run(&session, &target, submission),
            move |app, result| {
                match result {
                    Ok(_) => app.error("saved_devices_send_started"),
                    Err(key) if key != "progress_cancelled" => app.error(key),
                    Err(_) => {}
                }
                app.refresh();
            },
        );
    }

    /// Cancel on a page still preparing files: stops this session's import, else the transfer.
    pub(super) fn cancel_preparation(self: &Rc<Self>, transfer_id: u64) -> bool {
        let Some(preparation) = self
            .composer
            .borrow()
            .as_ref()
            .map(|c| c.preparation.clone())
            .filter(|p| p.id == transfer_id)
        else {
            return false;
        };
        preparation.request_cancel();
        self.dispatch(
            move |session| {
                preparation.cancel(&session);
                Ok(())
            },
            |app, _| app.refresh(),
        );
        true
    }
}
