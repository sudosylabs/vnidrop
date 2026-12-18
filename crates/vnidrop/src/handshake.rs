use std::{fmt, sync::Arc};

use anyhow::{Context, Result};
use iroh::{
    endpoint::{ConnectOptions, Connection},
    protocol::{AcceptError, ProtocolHandler},
    Endpoint, EndpointAddr,
};
use irpc::rpc::read_request;
use irpc::{channel::oneshot, rpc_requests, Client, WithChannels};
use serde::{Deserialize, Serialize};
use tokio::sync::Mutex;

use crate::api::{DeviceFormFactor, DeviceKind, DevicePlatform, TransferMetadata};

/// Which handshake wire format a connection speaks. Messages are `postcard`
/// encoded (positional), so a new field is a new version, never an optional
/// field on the old one.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum HandshakeVersion {
    /// Carries each side's platform and form factor.
    Current,
    /// Builds from before form factors: platform only.
    Platform,
    /// Builds from before platforms; still served so they can transfer.
    Legacy,
}

#[derive(Clone)]
pub(crate) struct HandshakeService {
    approval: crate::approval::ApprovalService,
    version: HandshakeVersion,
}

impl fmt::Debug for HandshakeService {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("HandshakeService")
    }
}

impl HandshakeService {
    pub(crate) const ALPN: &'static [u8] = b"/vnidrop/handshake/4";
    pub(crate) const PLATFORM_ALPN: &'static [u8] = b"/vnidrop/handshake/3";
    pub(crate) const LEGACY_ALPN: &'static [u8] = b"/vnidrop/handshake/2";

    pub(crate) fn new(approval: crate::approval::ApprovalService) -> Self {
        Self {
            approval,
            version: HandshakeVersion::Current,
        }
    }

    /// The same service, answering peers that only speak [`Self::PLATFORM_ALPN`].
    pub(crate) fn platform_only(&self) -> Self {
        Self {
            approval: self.approval.clone(),
            version: HandshakeVersion::Platform,
        }
    }

    /// The same service, answering peers that only speak [`Self::LEGACY_ALPN`].
    pub(crate) fn legacy(&self) -> Self {
        Self {
            approval: self.approval.clone(),
            version: HandshakeVersion::Legacy,
        }
    }

    pub(crate) fn client(endpoint: Endpoint, addr: EndpointAddr) -> HandshakeClient {
        HandshakeClient {
            endpoint,
            addr,
            connection: Arc::new(Mutex::new(None)),
        }
    }

    async fn handle_request(
        &self,
        remote_endpoint_id: String,
        request: RequestTransfer,
        connection: &Connection,
    ) -> HandshakeResponse {
        // A receiver that cancels or quits while waiting for approval closes
        // its connection; that withdraws the request so the prompt goes away.
        self.approval
            .request_transfer(remote_endpoint_id, request, async {
                connection.closed().await;
            })
            .await
    }

    async fn accept_current(&self, connection: &Connection) -> Result<(), AcceptError> {
        let remote_endpoint_id = connection.remote_id().to_string();
        while let Some(message) = read_request::<HandshakeProtocol>(connection).await? {
            match message {
                HandshakeMessage::RequestTransfer(message) => {
                    let WithChannels { inner, tx, .. } = message;
                    // The receiver-provided name and platform are display data.
                    // The trusted identity is the endpoint id from the connection.
                    let response = self
                        .handle_request(remote_endpoint_id.clone(), inner, connection)
                        .await;
                    let _ = tx.send(response).await;
                }
                HandshakeMessage::ReportDelivery(message) => {
                    let WithChannels { inner, tx, .. } = message;
                    let response = self
                        .approval
                        .complete_delivery(remote_endpoint_id.clone(), inner)
                        .await;
                    let _ = tx.send(response).await;
                }
                HandshakeMessage::ReportDeliveryFailure(message) => {
                    let WithChannels { inner, tx, .. } = message;
                    let response = self
                        .approval
                        .fail_delivery(remote_endpoint_id.clone(), inner)
                        .await;
                    let _ = tx.send(response).await;
                }
            }
        }
        Ok(())
    }

    async fn accept_platform(&self, connection: &Connection) -> Result<(), AcceptError> {
        let remote_endpoint_id = connection.remote_id().to_string();
        while let Some(message) = read_request::<PlatformHandshakeProtocol>(connection).await? {
            match message {
                PlatformHandshakeMessage::RequestTransfer(message) => {
                    let WithChannels { inner, tx, .. } = message;
                    let response = self
                        .handle_request(remote_endpoint_id.clone(), inner.into(), connection)
                        .await;
                    let _ = tx.send(response.into()).await;
                }
                PlatformHandshakeMessage::ReportDelivery(message) => {
                    let WithChannels { inner, tx, .. } = message;
                    let response = self
                        .approval
                        .complete_delivery(remote_endpoint_id.clone(), inner)
                        .await;
                    let _ = tx.send(response).await;
                }
                PlatformHandshakeMessage::ReportDeliveryFailure(message) => {
                    let WithChannels { inner, tx, .. } = message;
                    let response = self
                        .approval
                        .fail_delivery(remote_endpoint_id.clone(), inner)
                        .await;
                    let _ = tx.send(response).await;
                }
            }
        }
        Ok(())
    }

    async fn accept_legacy(&self, connection: &Connection) -> Result<(), AcceptError> {
        let remote_endpoint_id = connection.remote_id().to_string();
        while let Some(message) = read_request::<LegacyHandshakeProtocol>(connection).await? {
            match message {
                LegacyHandshakeMessage::RequestTransfer(message) => {
                    let WithChannels { inner, tx, .. } = message;
                    let response = self
                        .handle_request(remote_endpoint_id.clone(), inner.into(), connection)
                        .await;
                    let _ = tx.send(response.into()).await;
                }
                LegacyHandshakeMessage::ReportDelivery(message) => {
                    let WithChannels { inner, tx, .. } = message;
                    let response = self
                        .approval
                        .complete_delivery(remote_endpoint_id.clone(), inner)
                        .await;
                    let _ = tx.send(response).await;
                }
                LegacyHandshakeMessage::ReportDeliveryFailure(message) => {
                    let WithChannels { inner, tx, .. } = message;
                    let response = self
                        .approval
                        .fail_delivery(remote_endpoint_id.clone(), inner)
                        .await;
                    let _ = tx.send(response).await;
                }
            }
        }
        Ok(())
    }
}

impl ProtocolHandler for HandshakeService {
    async fn accept(&self, connection: Connection) -> Result<(), AcceptError> {
        match self.version {
            HandshakeVersion::Current => self.accept_current(&connection).await?,
            HandshakeVersion::Platform => self.accept_platform(&connection).await?,
            HandshakeVersion::Legacy => self.accept_legacy(&connection).await?,
        }
        connection.closed().await;
        Ok(())
    }
}

/// A handshake client that offers every version on one connection and speaks
/// whichever the sender picks, so an old sender costs no second dial.
#[derive(Debug, Clone)]
pub(crate) struct HandshakeClient {
    endpoint: Endpoint,
    addr: EndpointAddr,
    connection: Arc<Mutex<Option<Connection>>>,
}

enum NegotiatedClient {
    Current(Client<HandshakeProtocol>),
    Platform(Client<PlatformHandshakeProtocol>),
    Legacy(Client<LegacyHandshakeProtocol>),
}

impl HandshakeClient {
    async fn negotiated(&self) -> Result<NegotiatedClient> {
        let mut guard = self.connection.lock().await;
        let reusable = guard
            .as_ref()
            .filter(|connection| connection.close_reason().is_none())
            .cloned();
        let connection = match reusable {
            Some(connection) => connection,
            None => {
                let connection = self
                    .endpoint
                    .connect_with_opts(
                        self.addr.clone(),
                        HandshakeService::ALPN,
                        ConnectOptions::new().with_additional_alpns(vec![
                            HandshakeService::PLATFORM_ALPN.to_vec(),
                            HandshakeService::LEGACY_ALPN.to_vec(),
                        ]),
                    )
                    .await
                    .context("connect to sender")?
                    .await
                    .context("connect to sender")?;
                *guard = Some(connection.clone());
                connection
            }
        };
        drop(guard);
        let alpn = connection.alpn();
        Ok(if alpn == HandshakeService::LEGACY_ALPN {
            NegotiatedClient::Legacy(Client::boxed(connection))
        } else if alpn == HandshakeService::PLATFORM_ALPN {
            NegotiatedClient::Platform(Client::boxed(connection))
        } else {
            NegotiatedClient::Current(Client::boxed(connection))
        })
    }

    pub(crate) async fn request_transfer(
        &self,
        metadata: &TransferMetadata,
        receiver_name: Option<&str>,
        receiver: DeviceKind,
    ) -> Result<HandshakeResponse> {
        let request = RequestTransfer {
            transfer_id: metadata.transfer_id,
            transfer_hash: metadata.content_hash.clone(),
            transfer_name: metadata.transfer_name.clone(),
            receiver_name: receiver_name.map(ToOwned::to_owned),
            receiver_device_name: None,
            receiver_platform: receiver.platform,
            app_version: env!("VNIDROP_PRODUCT_VERSION").to_string(),
            receiver_form_factor: receiver.form_factor,
        };
        Ok(match self.negotiated().await? {
            NegotiatedClient::Current(client) => client.rpc(request).await?,
            NegotiatedClient::Platform(client) => client
                .rpc(PlatformRequestTransfer::from(request))
                .await?
                .into(),
            NegotiatedClient::Legacy(client) => client
                .rpc(LegacyRequestTransfer::from(request))
                .await?
                .into(),
        })
    }

    pub(crate) async fn report_delivery(
        &self,
        receipt: DeliveryReceipt,
    ) -> Result<DeliveryReceiptResponse> {
        Ok(match self.negotiated().await? {
            NegotiatedClient::Current(client) => client.rpc(receipt).await?,
            NegotiatedClient::Platform(client) => client.rpc(receipt).await?,
            NegotiatedClient::Legacy(client) => client.rpc(receipt).await?,
        })
    }

    pub(crate) async fn report_delivery_failure(
        &self,
        receipt: DeliveryFailureReceipt,
    ) -> Result<DeliveryReceiptResponse> {
        Ok(match self.negotiated().await? {
            NegotiatedClient::Current(client) => client.rpc(receipt).await?,
            NegotiatedClient::Platform(client) => client.rpc(receipt).await?,
            NegotiatedClient::Legacy(client) => client.rpc(receipt).await?,
        })
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub(crate) struct RequestTransfer {
    pub(crate) transfer_id: u64,
    pub(crate) transfer_hash: String,
    pub(crate) transfer_name: String,
    pub(crate) receiver_name: Option<String>,
    pub(crate) receiver_device_name: Option<String>,
    pub(crate) receiver_platform: DevicePlatform,
    pub(crate) app_version: String,
    pub(crate) receiver_form_factor: DeviceFormFactor,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub(crate) enum HandshakeResponse {
    Approved {
        request_id: String,
        token: String,
        expires_at: i64,
        sender_name: Option<String>,
        sender_platform: DevicePlatform,
        sender_form_factor: DeviceFormFactor,
    },
    Denied {
        reason: String,
    },
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub(crate) struct DeliveryReceipt {
    pub(crate) request_id: String,
    pub(crate) transfer_id: u64,
    pub(crate) token: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub(crate) struct DeliveryFailureReceipt {
    pub(crate) request_id: String,
    pub(crate) transfer_id: u64,
    pub(crate) token: String,
    pub(crate) reason: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub(crate) enum DeliveryReceiptResponse {
    Recorded,
    Rejected { reason: String },
}

#[rpc_requests(message = HandshakeMessage)]
#[derive(Debug, Serialize, Deserialize)]
enum HandshakeProtocol {
    #[rpc(tx=oneshot::Sender<HandshakeResponse>)]
    RequestTransfer(RequestTransfer),
    #[rpc(tx=oneshot::Sender<DeliveryReceiptResponse>)]
    ReportDelivery(DeliveryReceipt),
    #[rpc(tx=oneshot::Sender<DeliveryReceiptResponse>)]
    ReportDeliveryFailure(DeliveryFailureReceipt),
}

/// `/vnidrop/handshake/2` request: [`RequestTransfer`] without the platform.
/// Frozen: it must match what shipped builds send, byte for byte.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub(crate) struct LegacyRequestTransfer {
    pub(crate) transfer_id: u64,
    pub(crate) transfer_hash: String,
    pub(crate) transfer_name: String,
    pub(crate) receiver_name: Option<String>,
    pub(crate) receiver_device_name: Option<String>,
    pub(crate) app_version: String,
}

/// `/vnidrop/handshake/2` reply: [`HandshakeResponse`] without the platform.
/// Frozen, like [`LegacyRequestTransfer`].
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub(crate) enum LegacyHandshakeResponse {
    Approved {
        request_id: String,
        token: String,
        expires_at: i64,
        sender_name: Option<String>,
    },
    Denied {
        reason: String,
    },
}

impl From<LegacyRequestTransfer> for RequestTransfer {
    fn from(request: LegacyRequestTransfer) -> Self {
        Self {
            transfer_id: request.transfer_id,
            transfer_hash: request.transfer_hash,
            transfer_name: request.transfer_name,
            receiver_name: request.receiver_name,
            receiver_device_name: request.receiver_device_name,
            receiver_platform: DevicePlatform::Unknown,
            app_version: request.app_version,
            receiver_form_factor: DeviceFormFactor::Unknown,
        }
    }
}

impl From<RequestTransfer> for LegacyRequestTransfer {
    fn from(request: RequestTransfer) -> Self {
        Self {
            transfer_id: request.transfer_id,
            transfer_hash: request.transfer_hash,
            transfer_name: request.transfer_name,
            receiver_name: request.receiver_name,
            receiver_device_name: request.receiver_device_name,
            app_version: request.app_version,
        }
    }
}

impl From<HandshakeResponse> for LegacyHandshakeResponse {
    fn from(response: HandshakeResponse) -> Self {
        match response {
            HandshakeResponse::Approved {
                request_id,
                token,
                expires_at,
                sender_name,
                sender_platform: _,
                sender_form_factor: _,
            } => Self::Approved {
                request_id,
                token,
                expires_at,
                sender_name,
            },
            HandshakeResponse::Denied { reason } => Self::Denied { reason },
        }
    }
}

impl From<LegacyHandshakeResponse> for HandshakeResponse {
    fn from(response: LegacyHandshakeResponse) -> Self {
        match response {
            LegacyHandshakeResponse::Approved {
                request_id,
                token,
                expires_at,
                sender_name,
            } => Self::Approved {
                request_id,
                token,
                expires_at,
                sender_name,
                sender_platform: DevicePlatform::Unknown,
                sender_form_factor: DeviceFormFactor::Unknown,
            },
            LegacyHandshakeResponse::Denied { reason } => Self::Denied { reason },
        }
    }
}

/// `/vnidrop/handshake/3` request: [`RequestTransfer`] without the form
/// factor. Frozen: it must match what shipped builds send, byte for byte.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub(crate) struct PlatformRequestTransfer {
    pub(crate) transfer_id: u64,
    pub(crate) transfer_hash: String,
    pub(crate) transfer_name: String,
    pub(crate) receiver_name: Option<String>,
    pub(crate) receiver_device_name: Option<String>,
    pub(crate) receiver_platform: DevicePlatform,
    pub(crate) app_version: String,
}

/// `/vnidrop/handshake/3` reply: [`HandshakeResponse`] without the form
/// factor. Frozen, like [`PlatformRequestTransfer`].
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub(crate) enum PlatformHandshakeResponse {
    Approved {
        request_id: String,
        token: String,
        expires_at: i64,
        sender_name: Option<String>,
        sender_platform: DevicePlatform,
    },
    Denied {
        reason: String,
    },
}

impl From<PlatformRequestTransfer> for RequestTransfer {
    fn from(request: PlatformRequestTransfer) -> Self {
        Self {
            transfer_id: request.transfer_id,
            transfer_hash: request.transfer_hash,
            transfer_name: request.transfer_name,
            receiver_name: request.receiver_name,
            receiver_device_name: request.receiver_device_name,
            receiver_platform: request.receiver_platform,
            app_version: request.app_version,
            receiver_form_factor: DeviceFormFactor::Unknown,
        }
    }
}

impl From<RequestTransfer> for PlatformRequestTransfer {
    fn from(request: RequestTransfer) -> Self {
        Self {
            transfer_id: request.transfer_id,
            transfer_hash: request.transfer_hash,
            transfer_name: request.transfer_name,
            receiver_name: request.receiver_name,
            receiver_device_name: request.receiver_device_name,
            receiver_platform: request.receiver_platform,
            app_version: request.app_version,
        }
    }
}

impl From<HandshakeResponse> for PlatformHandshakeResponse {
    fn from(response: HandshakeResponse) -> Self {
        match response {
            HandshakeResponse::Approved {
                request_id,
                token,
                expires_at,
                sender_name,
                sender_platform,
                sender_form_factor: _,
            } => Self::Approved {
                request_id,
                token,
                expires_at,
                sender_name,
                sender_platform,
            },
            HandshakeResponse::Denied { reason } => Self::Denied { reason },
        }
    }
}

impl From<PlatformHandshakeResponse> for HandshakeResponse {
    fn from(response: PlatformHandshakeResponse) -> Self {
        match response {
            PlatformHandshakeResponse::Approved {
                request_id,
                token,
                expires_at,
                sender_name,
                sender_platform,
            } => Self::Approved {
                request_id,
                token,
                expires_at,
                sender_name,
                sender_platform,
                sender_form_factor: DeviceFormFactor::Unknown,
            },
            PlatformHandshakeResponse::Denied { reason } => Self::Denied { reason },
        }
    }
}

#[rpc_requests(message = PlatformHandshakeMessage)]
#[derive(Debug, Serialize, Deserialize)]
enum PlatformHandshakeProtocol {
    #[rpc(tx=oneshot::Sender<PlatformHandshakeResponse>)]
    RequestTransfer(PlatformRequestTransfer),
    #[rpc(tx=oneshot::Sender<DeliveryReceiptResponse>)]
    ReportDelivery(DeliveryReceipt),
    #[rpc(tx=oneshot::Sender<DeliveryReceiptResponse>)]
    ReportDeliveryFailure(DeliveryFailureReceipt),
}

#[rpc_requests(message = LegacyHandshakeMessage)]
#[derive(Debug, Serialize, Deserialize)]
enum LegacyHandshakeProtocol {
    #[rpc(tx=oneshot::Sender<LegacyHandshakeResponse>)]
    RequestTransfer(LegacyRequestTransfer),
    #[rpc(tx=oneshot::Sender<DeliveryReceiptResponse>)]
    ReportDelivery(DeliveryReceipt),
    #[rpc(tx=oneshot::Sender<DeliveryReceiptResponse>)]
    ReportDeliveryFailure(DeliveryFailureReceipt),
}

/// Speaks only `/vnidrop/handshake/2`, as a build from before platforms does.
#[cfg(test)]
pub(crate) async fn legacy_request_for_test(
    endpoint: &Endpoint,
    addr: EndpointAddr,
    request: LegacyRequestTransfer,
) -> Result<LegacyHandshakeResponse> {
    let connection = endpoint
        .connect(addr, HandshakeService::LEGACY_ALPN)
        .await?;
    let client = Client::<LegacyHandshakeProtocol>::boxed(connection);
    Ok(client.rpc(request).await?)
}

/// Speaks only `/vnidrop/handshake/3`, as a build from before form factors does.
#[cfg(test)]
pub(crate) async fn platform_request_for_test(
    endpoint: &Endpoint,
    addr: EndpointAddr,
    request: PlatformRequestTransfer,
) -> Result<PlatformHandshakeResponse> {
    let connection = endpoint
        .connect(addr, HandshakeService::PLATFORM_ALPN)
        .await?;
    let client = Client::<PlatformHandshakeProtocol>::boxed(connection);
    Ok(client.rpc(request).await?)
}
