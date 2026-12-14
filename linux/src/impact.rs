use vnidrop::CoreEvent;

use crate::{
    localization::{format, text},
    presentation::{InvitationDirection, InvitationReceiver, InvitationStatus, ReceiverStatus},
    progress,
    session::Snapshot,
};

/// The name a sender sees for a receiving device.
pub fn receiver_name(request: &InvitationReceiver) -> String {
    request
        .receiver_name
        .as_deref()
        .or(request.receiver_device_name.as_deref())
        .map(str::to_owned)
        .unwrap_or_else(|| text("approval_nearby_device"))
}

fn percent(events: &[CoreEvent], request: &InvitationReceiver, total: u64) -> Option<String> {
    progress::for_receiver(events, request, total)
        .and_then(|progress| progress.fraction())
        .map(|fraction| ((fraction * 100.0).floor() as u32).to_string())
}

/// Who a Stop Sharing confirmation affects: devices mid-download, then pending requests.
pub fn stop_sharing(snapshot: &Snapshot, transfer_id: u64, total: u64) -> Vec<String> {
    let requests: Vec<_> = snapshot
        .requests
        .iter()
        .filter(|request| request.transfer_id == transfer_id)
        .collect();
    let receiving = requests.iter().filter_map(|request| {
        percent(&snapshot.events, request, total).map(|percent| {
            format(
                "stop_sharing_receiver_impact",
                &[("device", &receiver_name(request)), ("percent", &percent)],
            )
        })
    });
    let refused = requests
        .iter()
        .filter(|request| request.delivery == ReceiverStatus::Requested)
        .map(|request| {
            format(
                "stop_sharing_request_impact",
                &[("device", &receiver_name(request))],
            )
        });
    receiving.chain(refused).collect()
}

/// Devices still downloading from a share, for the Quit confirmation.
pub fn quit(snapshot: &Snapshot) -> Vec<String> {
    snapshot
        .transfers
        .iter()
        .filter(|transfer| {
            transfer.role == InvitationDirection::Send
                && transfer.lifecycle == InvitationStatus::Sharing
        })
        .flat_map(|transfer| {
            snapshot
                .requests
                .iter()
                .filter(move |request| request.transfer_id == transfer.transfer_id)
                .filter_map(move |request| {
                    percent(&snapshot.events, request, transfer.total_size).map(|percent| {
                        format(
                            "linux_quit_receiver_progress",
                            &[("device", &receiver_name(request)), ("percent", &percent)],
                        )
                    })
                })
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn request(id: &str, status: &str, name: Option<&str>) -> InvitationReceiver {
        vnidrop::ReceiverRequest {
            id: id.into(),
            transfer_id: 7,
            remote_endpoint_id: "peer".into(),
            transfer_name: "Notes".into(),
            receiver_name: name.map(Into::into),
            receiver_device_name: None,
            receiver_platform: vnidrop::DevicePlatform::Unknown,
            receiver_form_factor: vnidrop::DeviceFormFactor::Unknown,
            app_version: String::new(),
            status: status.into(),
            reason: None,
            requested_at: 0,
            responded_at: None,
            completed_at: None,
        }
        .into()
    }

    #[test]
    fn stop_sharing_names_pending_requests() {
        let snapshot = Snapshot {
            requests: vec![
                request("a", "requested", Some("Lena")),
                request("b", "completed", Some("Pixel")),
                request("c", "requested", None),
            ],
            ..Default::default()
        };
        assert_eq!(
            stop_sharing(&snapshot, 7, 10),
            vec![
                "Lena’s request will be refused.".to_owned(),
                std::format!(
                    "{}’s request will be refused.",
                    text("approval_nearby_device")
                ),
            ]
        );
        assert!(stop_sharing(&snapshot, 8, 10).is_empty());
        assert!(quit(&snapshot).is_empty());
    }
}
