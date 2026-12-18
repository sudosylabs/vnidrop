//! Saved devices tell each other what they are after a direct transfer.
//!
//! Direct transfers carry no device details, so without this a saved device
//! keeps the platform and shape from the invitation transfer that paired it,
//! or none at all if that build was too old to send them. A separate protocol
//! keeps the direct-transfer wire unchanged: older builds simply do not serve
//! it, and the call fails without effect.

use std::{fmt, sync::Arc};

use iroh::{
    endpoint::Connection,
    protocol::{AcceptError, ProtocolHandler},
    Endpoint, EndpointAddr,
};
use irpc::{channel::oneshot, rpc::read_request, rpc_requests, Client, WithChannels};
use serde::{Deserialize, Serialize};

use super::DeviceRelationshipService;
use crate::api::{DeviceFormFactor, DeviceKind, DevicePlatform, LocalPlatform};

/// One device's platform and shape. `postcard` encoded (positional): frozen,
/// a new field is a new ALPN.
#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
pub(crate) struct DeviceDescription {
    platform: DevicePlatform,
    form_factor: DeviceFormFactor,
}

impl From<DeviceKind> for DeviceDescription {
    fn from(kind: DeviceKind) -> Self {
        Self {
            platform: kind.platform,
            form_factor: kind.form_factor,
        }
    }
}

impl From<DeviceDescription> for DeviceKind {
    fn from(description: DeviceDescription) -> Self {
        DeviceKind::new(description.platform, description.form_factor)
    }
}

#[rpc_requests(message = DescriptionMessage)]
#[derive(Debug, Serialize, Deserialize)]
enum DescriptionMessages {
    #[rpc(tx = oneshot::Sender<DeviceDescription>)]
    Describe(DeviceDescription),
}

/// Answers a peer's description with this device's own. Only a saved peer's
/// record changes: the store ignores everyone else, and the peer is the
/// endpoint id of the connection, never anything it claims.
#[derive(Clone)]
pub(crate) struct DescriptionProtocol {
    relationships: Arc<DeviceRelationshipService>,
    local: LocalPlatform,
}

impl fmt::Debug for DescriptionProtocol {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter.write_str("DescriptionProtocol")
    }
}

impl DescriptionProtocol {
    pub(crate) const ALPN: &'static [u8] = b"/vnidrop/device-description/1";

    pub(crate) fn new(relationships: Arc<DeviceRelationshipService>, local: LocalPlatform) -> Self {
        Self {
            relationships,
            local,
        }
    }

    /// Sends this device's description to a peer and saves the one it
    /// returns. Fails, changing nothing, against a build without this protocol.
    pub(crate) async fn exchange(
        endpoint: &Endpoint,
        addr: EndpointAddr,
        local: DeviceKind,
        relationships: &DeviceRelationshipService,
    ) -> anyhow::Result<()> {
        let connection = endpoint.connect(addr, Self::ALPN).await?;
        let peer = connection.remote_id().to_string();
        let client = Client::<DescriptionMessages>::boxed(connection.clone());
        let description = client.rpc(DeviceDescription::from(local)).await?;
        connection.close(0u32.into(), b"done");
        relationships
            .record_seen_as(&peer, description.into())
            .await?;
        Ok(())
    }
}

impl ProtocolHandler for DescriptionProtocol {
    async fn accept(&self, connection: Connection) -> Result<(), AcceptError> {
        let peer = connection.remote_id().to_string();
        while let Some(message) = read_request::<DescriptionMessages>(&connection).await? {
            match message {
                DescriptionMessage::Describe(message) => {
                    let WithChannels { inner, tx, .. } = message;
                    if let Err(error) = self.relationships.record_seen_as(&peer, inner.into()).await
                    {
                        tracing::debug!(%error, "could not save a peer's description");
                    }
                    let _ = tx.send(DeviceDescription::from(self.local.kind())).await;
                }
            }
        }
        connection.closed().await;
        Ok(())
    }
}
