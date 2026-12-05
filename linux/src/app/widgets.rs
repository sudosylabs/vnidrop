use adw::prelude::*;

use super::i18n::text;

pub(super) fn protect_selection(widget: &impl IsA<gtk::Widget>) {
    let widget = widget.as_ref();
    if let Some(label) = widget.downcast_ref::<gtk::Label>() {
        if label.is_selectable() {
            // GTK 4.14 can retain a clipboard provider pointing to a disposed label.
            label.connect_destroy(|label| label.set_selectable(false));
        }
    }
    let mut child = widget.first_child();
    while let Some(widget) = child {
        protect_selection(&widget);
        child = widget.next_sibling();
    }
}

/// Live progress in one of three layouts: the original stacked one, the transfer page's status
/// block, or a row whose subtitle carries the phase and percentage.
pub(super) struct ProgressView {
    pub root: gtk::Box,
    label: gtk::Label,
    bar: gtk::ProgressBar,
    spinner: gtk::Spinner,
    statistics: gtk::Label,
    rate: std::cell::RefCell<vnidrop_gnome::progress::Rate>,
    headline: Option<Headline>,
    row: Option<adw::ActionRow>,
    idle: std::cell::RefCell<Idle>,
}

struct Headline {
    pub line: gtk::Box,
    bytes: gtk::Label,
    percent: gtk::Label,
}

/// What a status block or row shows while nothing is moving.
#[derive(Default)]
pub(super) struct Idle {
    pub heading: String,
    pub detail: String,
    pub hint: String,
}

impl ProgressView {
    pub fn new() -> Self {
        let root = gtk::Box::new(gtk::Orientation::Vertical, 6);
        let line = gtk::Box::new(gtk::Orientation::Horizontal, 8);
        let label = gtk::Label::builder()
            .xalign(0.0)
            .wrap(true)
            .hexpand(true)
            .build();
        let spinner = gtk::Spinner::new();
        line.append(&label);
        line.append(&spinner);
        let bar = gtk::ProgressBar::new();
        root.append(&line);
        root.append(&bar);
        let statistics = gtk::Label::builder().xalign(0.0).wrap(true).build();
        statistics.add_css_class("dim-label");
        root.append(&statistics);
        Self {
            root,
            label,
            bar,
            spinner,
            statistics,
            rate: Default::default(),
            headline: None,
            row: None,
            idle: Default::default(),
        }
    }

    /// Heading and bytes, a `.title-1` percentage, the bar, then rate and time left.
    pub fn headline(idle: Idle) -> Self {
        let mut view = Self::new();
        while let Some(child) = view.root.first_child() {
            view.root.remove(&child);
        }
        let line = gtk::Box::new(gtk::Orientation::Horizontal, 12);
        view.label.set_wrap(true);
        view.label.add_css_class("heading");
        view.label.set_valign(gtk::Align::Center);
        let bytes = gtk::Label::new(None);
        bytes.add_css_class("dim-label");
        bytes.add_css_class("numeric");
        bytes.add_css_class("caption-text");
        bytes.set_valign(gtk::Align::Center);
        line.append(&view.label);
        line.append(&view.spinner);
        line.append(&bytes);
        let percent = gtk::Label::builder().xalign(0.0).build();
        percent.add_css_class("title-1");
        percent.add_css_class("numeric");
        view.root.append(&line);
        view.root.append(&percent);
        view.bar.add_css_class("status-bar");
        view.root.append(&view.bar);
        view.statistics.add_css_class("caption-text");
        view.root.append(&view.statistics);
        view.headline = Some(Headline {
            line,
            bytes,
            percent,
        });
        view.idle.replace(idle);
        view
    }

    /// Writes the phase and percentage into `row`'s subtitle; `root` holds only the spinner.
    pub fn row(row: &adw::ActionRow, idle: Idle) -> Self {
        let mut view = Self::new();
        while let Some(child) = view.root.first_child() {
            view.root.remove(&child);
        }
        view.root.set_valign(gtk::Align::Center);
        view.root.append(&view.spinner);
        view.row = Some(row.clone());
        view.idle.replace(idle);
        view
    }

    /// The status block's top line, for a trailing action such as Open Folder.
    pub fn line(&self) -> Option<&gtk::Box> {
        self.headline.as_ref().map(|headline| &headline.line)
    }

    pub fn update(&self, progress: Option<&vnidrop_gnome::progress::Progress>) {
        self.update_titled(progress, None);
    }

    /// As `update`, with `heading` in place of the phase while progress is shown.
    pub fn update_titled(
        &self,
        progress: Option<&vnidrop_gnome::progress::Progress>,
        heading: Option<String>,
    ) {
        let rate = self
            .rate
            .borrow_mut()
            .update(gtk::glib::monotonic_time() as u64 / 1000, progress);
        self.statistics.set_visible(rate.is_some());
        if let Some((bytes, seconds)) = rate {
            let speed = format!("{}/s", gtk::glib::format_size(bytes));
            let value = seconds
                .map(|seconds| {
                    super::i18n::format(
                        "linux_transfer_rate",
                        &[
                            ("rate", &speed),
                            ("time", &format!("{}:{:02}", seconds / 60, seconds % 60)),
                        ],
                    )
                })
                .unwrap_or(speed);
            self.statistics.set_label(&value);
        }
        if self.headline.is_some() || self.row.is_some() {
            self.update_styled(progress, heading);
            return;
        }
        self.root.set_visible(progress.is_some());
        let Some(progress) = progress else {
            self.spinner.stop();
            return;
        };
        let label = match (progress.bytes, progress.total) {
            (Some(bytes), Some(total)) => format!(
                "{} · {} / {}",
                text(progress.label),
                gtk::glib::format_size(bytes.min(total)),
                gtk::glib::format_size(total)
            ),
            (Some(bytes), None) => format!(
                "{} · {}",
                text(progress.label),
                gtk::glib::format_size(bytes)
            ),
            _ => text(progress.label),
        };
        self.label.set_label(&label);
        let fraction = progress.fraction();
        self.bar.set_visible(fraction.is_some());
        self.bar.set_fraction(fraction.unwrap_or(0.0));
        self.bar
            .update_property(&[gtk::accessible::Property::Label(&label)]);
        let waiting = fraction.is_none() && progress.label != "progress_interrupted";
        self.spinner.set_visible(waiting);
        self.spinner.set_spinning(waiting);
    }

    fn update_styled(
        &self,
        progress: Option<&vnidrop_gnome::progress::Progress>,
        heading: Option<String>,
    ) {
        let idle = self.idle.borrow();
        let fraction = progress.and_then(vnidrop_gnome::progress::Progress::fraction);
        let percent = fraction.map(|fraction| {
            super::i18n::format(
                "format_percent",
                &[("percent", &((fraction * 100.0).floor() as u32).to_string())],
            )
        });
        let waiting =
            progress.is_some_and(|p| fraction.is_none() && p.label != "progress_interrupted");
        self.spinner.set_visible(waiting);
        self.spinner.set_spinning(waiting);
        let heading = match progress {
            Some(p) => heading.unwrap_or_else(|| text(p.label)),
            None => idle.heading.clone(),
        };
        if let Some(row) = &self.row {
            row.set_subtitle(&match &percent {
                Some(percent) => super::i18n::format(
                    "format_separated_pair",
                    &[("first", &heading), ("second", percent)],
                ),
                None => heading,
            });
            return;
        }
        let Some(headline) = &self.headline else {
            return;
        };
        self.label.set_label(&heading);
        headline
            .bytes
            .set_label(&match progress.and_then(|p| p.bytes.zip(p.total)) {
                Some((bytes, total)) => super::i18n::format(
                    "saved_devices_transfer_progress",
                    &[
                        ("verified", &gtk::glib::format_size(bytes.min(total))),
                        ("total", &gtk::glib::format_size(total)),
                    ],
                ),
                None => idle.detail.clone(),
            });
        headline.percent.set_visible(percent.is_some());
        headline
            .percent
            .set_label(percent.as_deref().unwrap_or_default());
        self.bar.set_visible(fraction.is_some());
        self.bar.set_fraction(fraction.unwrap_or(0.0));
        self.bar
            .update_property(&[gtk::accessible::Property::Label(&heading)]);
        if progress.is_none() && !idle.hint.is_empty() {
            self.statistics.set_label(&idle.hint);
            self.statistics.set_visible(true);
        }
    }
}

pub(super) fn icon_button(key: &str, icon: &str) -> gtk::Button {
    let label = text(key);
    let content = adw::ButtonContent::builder()
        .icon_name(icon)
        .label(&label)
        .can_shrink(true)
        .build();
    let button = gtk::Button::builder().child(&content).build();
    button.update_property(&[gtk::accessible::Property::Label(&label)]);
    button
}

pub(super) fn set_icon_button_label(button: &gtk::Button, key: &str) {
    let label = text(key);
    button
        .child()
        .and_downcast::<adw::ButtonContent>()
        .unwrap()
        .set_label(&label);
    button.update_property(&[gtk::accessible::Property::Label(&label)]);
}
