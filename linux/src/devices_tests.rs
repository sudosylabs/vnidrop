use super::*;

#[test]
fn consent_state_overrides_eligibility_and_names_never_fall_back_to_identity() {
    let eligibility = PairingEligibilitySummary {
        peer_endpoint_id: "peer".into(),
        remote_display_name: Some(" Remote ".into()),
        remote_platform: vnidrop::DevicePlatform::Unknown,
        remote_form_factor: vnidrop::DeviceFormFactor::Unknown,
        session_id: "session".into(),
        protocol_version: 2,
        created_at: 1,
        expires_at: 100,
    };
    let mut data = Devices {
        eligible: vec![eligibility],
        ..Default::default()
    };
    assert!(data.list(100).is_empty());
    assert_eq!(data.list(2)[0].name.as_deref(), Some("Remote"));
    data.relationships.push(DeviceRelationship {
        remote_endpoint_id: "peer".into(),
        state: DeviceRelationshipState::PendingOutgoing,
        generation: 3,
        minimum_protocol_version: 2,
        created_at: 1,
        updated_at: 2,
        remote_display_name: None,
        remote_platform: vnidrop::DevicePlatform::Unknown,
        remote_form_factor: vnidrop::DeviceFormFactor::Unknown,
    });
    assert_eq!(
        data.list(2)[0].state,
        DeviceState::Outgoing {
            generation: 3,
            can_retry: true
        }
    );
    assert_eq!(
        data.list(100)[0].state,
        DeviceState::Outgoing {
            generation: 3,
            can_retry: false
        }
    );
    assert!(!data.list(2)[0].needs_attention());
    data.relationships[0].state = DeviceRelationshipState::PendingIncoming;
    assert!(data.list(2)[0].needs_attention());
    data.relationships[0].state = DeviceRelationshipState::Saved;
    data.saved.push(SavedDevice {
        endpoint_id: "peer".into(),
        local_label: Some(" My laptop ".into()),
        remote_display_name: Some("Remote".into()),
        remote_platform: vnidrop::DevicePlatform::Unknown,
        remote_form_factor: vnidrop::DeviceFormFactor::Unknown,
        created_at: 1,
        last_authenticated_at: None,
    });
    assert_eq!(data.list(2)[0].name.as_deref(), Some("My laptop"));
    data.saved[0].local_label = Some(" ".into());
    assert_eq!(data.list(2)[0].name.as_deref(), Some("Remote"));
    data.blocked.push("peer".into());
    assert_eq!(data.list(2)[0].state, DeviceState::Blocked);
    data.saved.clear();
    data.eligible.clear();
    assert_eq!(data.list(2)[0].name, None);
    data.blocked.clear();
    data.relationships[0].state = DeviceRelationshipState::Revoked;
    assert!(data.list(2).is_empty());
}

#[test]
fn pending_request_keeps_the_peer_name_after_eligibility_expires() {
    let data = Devices {
        relationships: vec![DeviceRelationship {
            remote_endpoint_id: "peer".into(),
            state: DeviceRelationshipState::PendingOutgoing,
            generation: 1,
            minimum_protocol_version: 2,
            created_at: 1,
            updated_at: 2,
            remote_display_name: Some("Site laptop".into()),
            remote_platform: vnidrop::DevicePlatform::Linux,
            remote_form_factor: vnidrop::DeviceFormFactor::Unknown,
        }],
        ..Default::default()
    };

    assert_eq!(data.list(2)[0].name.as_deref(), Some("Site laptop"));
}

#[test]
fn devices_show_their_platform_and_a_saved_one_reads_as_saved() {
    let mut data = Devices {
        relationships: vec![DeviceRelationship {
            remote_endpoint_id: "peer".into(),
            state: DeviceRelationshipState::Saved,
            generation: 1,
            minimum_protocol_version: 2,
            created_at: 1,
            updated_at: 2,
            remote_display_name: Some("Site phone".into()),
            remote_platform: vnidrop::DevicePlatform::Unknown,
            remote_form_factor: vnidrop::DeviceFormFactor::Unknown,
        }],
        saved: vec![SavedDevice {
            endpoint_id: "peer".into(),
            local_label: None,
            remote_display_name: Some("Site phone".into()),
            remote_platform: vnidrop::DevicePlatform::Android,
            remote_form_factor: vnidrop::DeviceFormFactor::Unknown,
            created_at: 1,
            last_authenticated_at: None,
        }],
        ..Default::default()
    };
    let device = &data.list(2)[0];
    assert_eq!(device.platform, vnidrop::DevicePlatform::Android);
    assert_eq!(device.icon_name(), "phone-symbolic");
    assert_eq!(device.status_key(), "saved_devices_section_saved");
    data.saved[0].remote_platform = vnidrop::DevicePlatform::Macos;
    assert_eq!(data.list(2)[0].icon_name(), "computer-symbolic");
    data.blocked.push("peer".into());
    assert_eq!(data.list(2)[0].icon_name(), "action-unavailable-symbolic");
}
