//! What VniDrop does while its window is closed: the answers its notifications can carry, and
//! the progress the dock shows.

use crate::{
    presentation::{InvitationDirection, InvitationStatus, ReceiverStatus},
    progress,
    session::Snapshot,
};
use serde::{Deserialize, Serialize};
use vnidrop::{DeviceRelationshipState, TargetedTransferRole, TargetedTransferState};

/// A question a notification can ask with two buttons.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Question {
    /// A device asks to receive a share.
    Receiver(String),
    /// A saved device offers files.
    Offer(String),
    /// A device asks to be remembered.
    Pairing(String),
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Answer {
    pub question: Question,
    pub accepted: bool,
}

impl Question {
    pub fn accept_key(&self) -> &'static str {
        match self {
            Self::Receiver(_) => "button_approve",
            Self::Offer(_) => "button_receive",
            Self::Pairing(_) => "pairing_accept",
        }
    }

    /// A notification can outlive its question, so the current state decides whether it counts.
    pub fn is_pending(&self, snapshot: &Snapshot) -> bool {
        match self {
            Self::Receiver(id) => snapshot
                .requests
                .iter()
                .any(|r| r.id == *id && r.delivery == ReceiverStatus::Requested),
            Self::Offer(id) => snapshot.offers.iter().any(|o| o.transfer_id == *id),
            Self::Pairing(peer) => snapshot.devices.relationships.iter().any(|r| {
                r.remote_endpoint_id == *peer && r.state == DeviceRelationshipState::PendingIncoming
            }),
        }
    }
}

/// The share of all running receives that has arrived, weighed by size. Sending has no known
/// total and docks cannot show activity without one, so it shows nothing.
pub fn dock_fraction(snapshot: &Snapshot) -> Option<f64> {
    let invitations = snapshot
        .transfers
        .iter()
        .filter(|t| {
            t.role == InvitationDirection::Receive && t.lifecycle == InvitationStatus::Receiving
        })
        .filter_map(|t| {
            let live = progress::for_transfer(&snapshot.events, t)?;
            // Saving counts each file from zero again, after every byte has arrived.
            let fraction = match live.label {
                "progress_downloading" => live.fraction()?,
                "progress_saving" => 1.0,
                _ => return None,
            };
            Some((fraction, t.total_size as f64))
        });
    let direct = snapshot
        .targeted
        .iter()
        .filter(|t| {
            t.role == TargetedTransferRole::Receiver
                && t.state == TargetedTransferState::Transferring
        })
        .filter(|t| t.total_size > 0)
        .map(|t| {
            let total = t.total_size as f64;
            ((t.verified_bytes as f64 / total).min(1.0), total)
        });
    let (done, total) = invitations
        .chain(direct)
        .fold((0.0, 0.0), |(done, total), (fraction, size)| {
            (done + fraction * size, total + size)
        });
    (total > 0.0).then(|| (done / total).clamp(0.0, 1.0))
}

/// Transfers that keep running without the window, for the desktop's list of background apps.
pub fn active_count(snapshot: &Snapshot) -> usize {
    let invitations = snapshot
        .transfers
        .iter()
        .filter(|t| crate::presentation::is_active(t))
        .count();
    let direct = snapshot
        .targeted
        .iter()
        .filter(|t| match t.state {
            TargetedTransferState::Preparing
            | TargetedTransferState::Offering
            | TargetedTransferState::AwaitingApproval
            | TargetedTransferState::Approved
            | TargetedTransferState::Connecting
            | TargetedTransferState::Transferring => true,
            TargetedTransferState::Interrupted
            | TargetedTransferState::Completed
            | TargetedTransferState::Declined
            | TargetedTransferState::Cancelled
            | TargetedTransferState::Failed
            | TargetedTransferState::Deleted => false,
        })
        .count();
    invitations + direct
}

#[cfg(test)]
#[path = "background_tests.rs"]
mod tests;
