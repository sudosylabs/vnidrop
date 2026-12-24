use adw::prelude::*;
use gtk::glib;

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

/// Live progress in one of two layouts: the original stacked one, or a row whose subtitle
/// carries the phase and percentage.
pub(super) struct ProgressView {
    pub root: gtk::Box,
    label: gtk::Label,
    bar: gtk::ProgressBar,
    spinner: gtk::Spinner,
    statistics: gtk::Label,
    rate: std::cell::RefCell<vnidrop_gnome::progress::Rate>,
    row: Option<adw::ActionRow>,
    idle: std::cell::RefCell<Idle>,
}

/// What a status block or row shows while nothing is moving.
#[derive(Default)]
pub(super) struct Idle {
    pub heading: String,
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
            row: None,
            idle: Default::default(),
        }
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
        if self.row.is_some() {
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
        animate_fraction(&self.bar, fraction.unwrap_or(0.0));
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
        }
    }
}

/// Toasts parse markup by default; names and file names come from other devices.
pub(super) fn plain_toast(title: &str) -> adw::Toast {
    adw::Toast::builder().title(title).use_markup(false).build()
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

/// A status page inside a scrolled page: icon, title, one sentence, then `child`.
pub(super) fn status(
    icon: &impl IsA<gtk::Widget>,
    title: &str,
    description: &str,
    child: Option<&gtk::Widget>,
) -> gtk::Box {
    let root = gtk::Box::builder()
        .orientation(gtk::Orientation::Vertical)
        .valign(gtk::Align::Center)
        .vexpand(true)
        .margin_top(24)
        .margin_bottom(24)
        .build();
    root.add_css_class("status");
    icon.set_halign(gtk::Align::Center);
    icon.set_margin_bottom(24);
    root.append(icon);
    let heading = gtk::Label::builder()
        .label(title)
        .wrap(true)
        .justify(gtk::Justification::Center)
        .margin_bottom(12)
        .build();
    heading.add_css_class("title-1");
    heading.set_accessible_role(gtk::AccessibleRole::Heading);
    root.append(&heading);
    if !description.is_empty() {
        let body = gtk::Label::builder()
            .label(description)
            .wrap(true)
            .justify(gtk::Justification::Center)
            .max_width_chars(40)
            .build();
        root.append(&body);
    }
    if let Some(child) = child {
        root.append(child);
    }
    root
}

thread_local! {
    /// The glide each bar is running, so a newer value takes over from it
    /// instead of two animations fighting over one bar.
    static FRACTION_ANIMATIONS: std::cell::RefCell<std::collections::HashMap<usize, adw::TimedAnimation>> =
        Default::default();
}

/// Moves a bar to its new value over a short ease-out, so byte counts that arrive
/// in bursts read as steady progress. Libadwaita jumps straight there when the
/// desktop turns animations off.
pub(super) fn animate_fraction(bar: &gtk::ProgressBar, target: f64) {
    let key = bar.as_ptr() as usize;
    if let Some(running) = FRACTION_ANIMATIONS.with_borrow_mut(|map| map.remove(&key)) {
        running.pause();
    }
    let from = bar.fraction();
    if (target - from).abs() < f64::EPSILON || target < from {
        bar.set_fraction(target);
        return;
    }
    let animation = adw::TimedAnimation::new(
        bar,
        from,
        target,
        350,
        adw::PropertyAnimationTarget::new(bar, "fraction"),
    );
    animation.set_easing(adw::Easing::EaseOutCubic);
    animation.connect_done(move |_| {
        FRACTION_ANIMATIONS.with_borrow_mut(|map| map.remove(&key));
    });
    FRACTION_ANIMATIONS.with_borrow_mut(|map| map.insert(key, animation.clone()));
    animation.play();
}

pub(super) fn status_icon(name: &str) -> gtk::Image {
    gtk::Image::builder().icon_name(name).pixel_size(64).build()
}

pub(super) fn pill(key: &str, suggested: bool) -> gtk::Button {
    let button = gtk::Button::builder()
        .label(text(key))
        .width_request(150)
        .build();
    button.add_css_class("pill");
    if suggested {
        button.add_css_class("suggested-action");
    }
    button
}

pub(super) fn pills(buttons: &[&gtk::Button]) -> gtk::Widget {
    let column = gtk::Box::builder()
        .orientation(gtk::Orientation::Vertical)
        .spacing(12)
        .halign(gtk::Align::Center)
        .margin_top(24)
        .build();
    for button in buttons {
        column.append(*button);
    }
    column.upcast()
}

/// One bar with bytes on the left and time left on the right, under a status page.
pub(super) struct StatusProgress {
    pub root: gtk::Box,
    bar: gtk::ProgressBar,
    bytes: gtk::Label,
    left: gtk::Label,
    rate: std::cell::RefCell<vnidrop_gnome::progress::Rate>,
}

impl StatusProgress {
    pub fn new() -> Self {
        let root = gtk::Box::builder()
            .orientation(gtk::Orientation::Vertical)
            .spacing(6)
            .margin_top(24)
            .build();
        let bar = gtk::ProgressBar::new();
        bar.add_css_class("status-bar");
        root.append(&bar);
        let meta = gtk::Box::new(gtk::Orientation::Horizontal, 12);
        let bytes = gtk::Label::builder().xalign(0.0).hexpand(true).build();
        let left = gtk::Label::builder().xalign(1.0).build();
        for label in [&bytes, &left] {
            label.add_css_class("caption-text");
            label.add_css_class("dim-label");
            label.add_css_class("numeric");
            meta.append(label);
        }
        root.append(&meta);
        Self {
            root,
            bar,
            bytes,
            left,
            rate: Default::default(),
        }
    }

    pub fn update(&self, progress: Option<&vnidrop_gnome::progress::Progress>) {
        let rate = self
            .rate
            .borrow_mut()
            .update(gtk::glib::monotonic_time() as u64 / 1000, progress);
        let fraction = progress.and_then(vnidrop_gnome::progress::Progress::fraction);
        match fraction {
            Some(fraction) => animate_fraction(&self.bar, fraction),
            None => self.bar.set_fraction(0.0),
        }
        if fraction.is_none() {
            self.bar.pulse();
        }
        self.bytes
            .set_label(&match progress.and_then(|p| p.bytes.zip(p.total)) {
                Some((bytes, total)) => super::i18n::format(
                    "saved_devices_transfer_progress",
                    &[
                        ("verified", &gtk::glib::format_size(bytes.min(total))),
                        ("total", &gtk::glib::format_size(total)),
                    ],
                ),
                None => String::new(),
            });
        let left = rate.and_then(|(_, seconds)| seconds).map(|seconds| {
            super::i18n::format(
                "mac_time_left",
                &[(
                    "time",
                    &vnidrop_gnome::receiving::duration(seconds as i64 * 1000),
                )],
            )
        });
        self.left.set_label(left.as_deref().unwrap_or_default());
        self.bar
            .update_property(&[gtk::accessible::Property::Label(&self.bytes.label())]);
    }
}

/// Shows the bare mark for the current light or dark style. The app icon's name would
/// show the installed package's icon, which can be another version's.
pub(super) fn follow_brand_mark(target: &impl IsA<glib::Object>, icon_property: &str) {
    adw::StyleManager::default()
        .bind_property("dark", target, icon_property)
        .transform_to(|_, dark: bool| {
            Some(if dark {
                "vnidrop-mark-dark"
            } else {
                "vnidrop-mark"
            })
        })
        .sync_create()
        .build();
}
