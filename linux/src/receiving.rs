use std::{
    collections::BTreeMap,
    path::{Path, PathBuf},
};

use crate::{
    localization::format,
    presentation::{InvitationDirection, InvitationStatus, InvitationTransfer},
};

/// The four receive steps shown in transfer details, in order.
pub const STEPS: [&str; 4] = [
    "progress_connecting",
    "progress_requesting_access",
    "progress_downloading",
    "progress_saving",
];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Step {
    Done,
    Current,
    Pending,
    Failed,
}

fn step_index(label: Option<&str>) -> Option<usize> {
    match label? {
        "progress_connecting" | "progress_connected" => Some(0),
        "progress_requesting_access" => Some(1),
        "progress_getting_ready" | "progress_downloading" | "progress_interrupted" => Some(2),
        "progress_saving" => Some(3),
        _ => None,
    }
}

/// Maps a receive lifecycle and its latest progress label onto the four steps.
pub fn steps(lifecycle: InvitationStatus, label: Option<&str>) -> [Step; 4] {
    let mut steps = [Step::Pending; 4];
    let reached = step_index(label);
    match lifecycle {
        InvitationStatus::Done => steps = [Step::Done; 4],
        InvitationStatus::Failed | InvitationStatus::Cancelled | InvitationStatus::Stopped => {
            let at = reached.unwrap_or(0);
            steps[..at].fill(Step::Done);
            steps[at] = Step::Failed;
        }
        InvitationStatus::Importing
        | InvitationStatus::Sharing
        | InvitationStatus::Receiving
        | InvitationStatus::Unknown => {
            let at = reached.unwrap_or(0);
            steps[..at].fill(Step::Done);
            steps[at] = Step::Current;
        }
    }
    steps
}

/// A short localized duration such as "1 min 32 s".
pub fn duration(milliseconds: i64) -> String {
    let seconds = (milliseconds.max(0) / 1000) as u64;
    let (minutes, seconds) = (seconds / 60, seconds % 60);
    match (minutes, seconds) {
        (0, seconds) => format("duration_seconds", &[("seconds", &seconds.to_string())]),
        (minutes, 0) => format("duration_minutes", &[("minutes", &minutes.to_string())]),
        (minutes, seconds) => format(
            "duration_minutes_seconds",
            &[
                ("minutes", &minutes.to_string()),
                ("seconds", &seconds.to_string()),
            ],
        ),
    }
}

/// What a transfer holds: just the size for one file, else the file count and size.
pub fn contents(file_count: u64, size: &str) -> String {
    if file_count == 1 {
        return size.to_owned();
    }
    format(
        "format_separated_pair",
        &[
            (
                "first",
                &format("transfer_file_count", &[("count", &file_count.to_string())]),
            ),
            ("second", size),
        ],
    )
}

/// A folder as people read it: inside the home folder it starts with "~".
pub fn display_folder(folder: &Path, home: &Path) -> String {
    match folder.strip_prefix(home) {
        Ok(inside) if inside.as_os_str().is_empty() => "~".into(),
        Ok(inside) => Path::new("~").join(inside).display().to_string(),
        Err(_) => folder.display().to_string(),
    }
}

/// The folder a received file was published into, recovered from its locator.
pub fn destination(locator: &str, relative_path: &str) -> Option<PathBuf> {
    let depth = Path::new(relative_path).components().count();
    Path::new(locator)
        .ancestors()
        .nth(depth)
        .filter(|folder| !folder.as_os_str().is_empty())
        .map(Path::to_path_buf)
}

/// Reports receives that finished since the previous snapshot; the first snapshot is a baseline.
#[derive(Default)]
pub struct Completions {
    previous: Option<BTreeMap<u64, InvitationStatus>>,
}

impl Completions {
    pub fn update(&mut self, transfers: &[InvitationTransfer]) -> Vec<u64> {
        let current: BTreeMap<_, _> = transfers
            .iter()
            .filter(|t| t.role == InvitationDirection::Receive)
            .map(|t| (t.transfer_id, t.lifecycle))
            .collect();
        let finished = match &self.previous {
            Some(previous) => current
                .iter()
                .filter(|(id, status)| {
                    **status == InvitationStatus::Done
                        && previous
                            .get(id)
                            .is_some_and(|before| *before != InvitationStatus::Done)
                })
                .map(|(id, _)| *id)
                .collect(),
            None => Vec::new(),
        };
        self.previous = Some(current);
        finished
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use vnidrop::{StoredTransfer, TransferAccessMode};

    fn transfer(id: u64, direction: &str, status: &str) -> InvitationTransfer {
        StoredTransfer {
            local_id: id.to_string(),
            transfer_id: id,
            peer_id: None,
            direction: direction.into(),
            status: status.into(),
            transfer_name: None,
            content_hash: None,
            ticket: None,
            file_count: 1,
            total_size: 1,
            access_mode: TransferAccessMode::ApprovalRequired,
            created_at: 0,
            updated_at: 0,
        }
        .into()
    }

    #[test]
    fn steps_follow_the_latest_label() {
        use Step::*;
        assert_eq!(
            steps(InvitationStatus::Receiving, None),
            [Current, Pending, Pending, Pending]
        );
        assert_eq!(
            steps(InvitationStatus::Receiving, Some("progress_downloading")),
            [Done, Done, Current, Pending]
        );
        assert_eq!(
            steps(InvitationStatus::Failed, Some("progress_downloading")),
            [Done, Done, Failed, Pending]
        );
        assert_eq!(steps(InvitationStatus::Done, None), [Done; 4]);
    }

    #[test]
    fn durations_omit_zero_parts() {
        assert_eq!(duration(32_000), "32 s");
        assert_eq!(duration(120_000), "2 min");
        assert_eq!(duration(92_400), "1 min 32 s");
    }

    #[test]
    fn one_file_is_described_by_its_size_alone() {
        assert_eq!(contents(1, "27 bytes"), "27 bytes");
        assert_eq!(contents(2, "175 bytes"), "2 files · 175 bytes");
    }

    #[test]
    fn folders_inside_home_start_with_a_tilde() {
        let home = Path::new("/home/a");
        assert_eq!(
            display_folder(Path::new("/home/a/Downloads"), home),
            "~/Downloads"
        );
        assert_eq!(display_folder(home, home), "~");
        assert_eq!(display_folder(Path::new("/home/ab/x"), home), "/home/ab/x");
        assert_eq!(display_folder(Path::new("/media/usb"), home), "/media/usb");
    }

    #[test]
    fn destination_strips_the_relative_path() {
        assert_eq!(
            destination("/home/a/Downloads/Album/b.png", "Album/b.png"),
            Some(PathBuf::from("/home/a/Downloads"))
        );
        assert_eq!(destination("b.png", "b.png"), None);
    }

    #[test]
    fn completions_report_only_new_receive_finishes() {
        let mut completions = Completions::default();
        assert!(completions
            .update(&[
                transfer(1, "receive", "done"),
                transfer(2, "receive", "receiving")
            ])
            .is_empty());
        assert_eq!(
            completions.update(&[
                transfer(1, "receive", "done"),
                transfer(2, "receive", "done"),
                transfer(3, "send", "done"),
            ]),
            vec![2]
        );
        assert!(completions
            .update(&[transfer(2, "receive", "done")])
            .is_empty());
    }
}
