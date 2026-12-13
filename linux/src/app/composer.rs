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

impl App {
    /// Send Files…: picks files, then shares them at once and opens the Send page.
    pub(super) fn compose(self: &Rc<Self>, files: Vec<gio::File>) {
        if !self.can_compose() {
            return;
        }
        if files.len() == 1 && is_invitation(&files[0]) {
            self.enqueue_invitation(files[0].clone());
            return;
        }
        if files.is_empty() {
            self.pick_sources(false, None);
        } else {
            self.share_files(files, None);
        }
    }

    pub(super) fn compose_folder(self: &Rc<Self>) {
        if self.can_compose() {
            self.pick_sources(true, None);
        }
    }

    pub(super) fn compose_for_device(self: &Rc<Self>, target: Device) {
        if self.can_compose() {
            self.pick_sources(false, Some(target));
        }
    }

    fn can_compose(&self) -> bool {
        self.session.borrow().is_some()
            && !self.closing.get()
            && self.composer.borrow().is_none()
            && self.window.visible_dialog().is_none()
    }

    fn pick_sources(self: &Rc<Self>, folder: bool, target: Option<Device>) {
        let app = self.clone();
        glib::spawn_future_local(async move {
            let picker = gtk::FileDialog::builder()
                .title(text(if folder {
                    "button_choose_folder"
                } else {
                    "button_choose_files"
                }))
                .build();
            let result = if folder {
                picker
                    .select_folder_future(Some(&app.window))
                    .await
                    .map(|file| vec![file])
            } else {
                picker
                    .open_multiple_future(Some(&app.window))
                    .await
                    .map(|files| {
                        (0..files.n_items())
                            .filter_map(|i| files.item(i).and_downcast::<gio::File>())
                            .collect()
                    })
            };
            match result {
                Ok(files) => app.share_files(files, target),
                Err(error) if error.matches(gtk::DialogError::Dismissed) => (),
                Err(_) => app.error("error_selection_failed"),
            }
        });
    }

    /// Reads the picked paths into one share named after its contents, then starts it.
    pub(super) fn share_files(self: &Rc<Self>, files: Vec<gio::File>, target: Option<Device>) {
        let paths: Option<Vec<_>> = files.iter().map(gio::File::path).collect();
        let Some(paths) = paths.filter(|paths| !paths.is_empty()) else {
            self.error("linux_local_files_only");
            return;
        };
        let app = self.clone();
        glib::spawn_future_local(async move {
            let sources = gio::spawn_blocking(move || draft::sources(paths))
                .await
                .unwrap_or(Err("error_generic"));
            let mut state = TransferDraft::new(app.preferences.borrow().username.clone());
            let Some(request) = state.begin_pick(SelectionMode::Replace) else {
                return;
            };
            if let Err(key) = state.complete_pick(request, sources, multiple_files_name) {
                app.error(key);
                return;
            }
            let Some(submission) = state.begin_submission() else {
                return;
            };
            match target {
                Some(target) => app.submit_targeted(target, submission),
                None => app.submit(submission),
            }
        });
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
