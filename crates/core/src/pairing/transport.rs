use std::fs::File;
use std::io::BufReader;
use std::sync::mpsc;
use std::thread;

use futures_util::{SinkExt, StreamExt};
use protocol::{ProtocolMessage, parse_message_json};
use thiserror::Error;
use tokio::io::{AsyncRead, AsyncWrite};
use tokio::net::{TcpListener, TcpStream};
use tokio::runtime::Builder;
use tokio::sync::oneshot;
use tokio_rustls::TlsAcceptor;
use tokio_rustls::rustls::ServerConfig;
use tokio_tungstenite::WebSocketStream;
use tokio_tungstenite::accept_hdr_async;
use tokio_tungstenite::tungstenite::Error as WebSocketError;
use tokio_tungstenite::tungstenite::Message;
use tokio_tungstenite::tungstenite::handshake::server::{ErrorResponse, Request, Response};
use tokio_tungstenite::tungstenite::http::{Response as HttpResponse, StatusCode};
use tokio_tungstenite::tungstenite::protocol::CloseFrame;
use tokio_tungstenite::tungstenite::protocol::frame::coding::CloseCode;

use super::{
    PAIRING_ENDPOINT_PATH, PAIRING_ENDPOINT_PORT, PairRequestOutcome, PairingCore,
    current_time_millis,
};

#[derive(Debug, Error)]
pub enum PairingTransportError {
    #[error("failed to build desktop pairing runtime: {0}")]
    Runtime(String),
    #[error("failed to load desktop TLS server config: {0}")]
    ServerConfig(String),
}

pub struct PairingTransport {
    shutdown_tx: Option<oneshot::Sender<()>>,
    join_handle: Option<thread::JoinHandle<()>>,
}

impl PairingTransport {
    pub fn start(core: PairingCore) -> Result<Self, PairingTransportError> {
        let (ready_tx, ready_rx) = mpsc::channel();
        let (shutdown_tx, shutdown_rx) = oneshot::channel();

        let join_handle = thread::Builder::new()
            .name("voiceinput-pairing-runtime".to_owned())
            .spawn(move || {
                let runtime = match Builder::new_multi_thread().enable_all().build() {
                    Ok(runtime) => runtime,
                    Err(error) => {
                        let _ =
                            ready_tx.send(Err(PairingTransportError::Runtime(error.to_string())));
                        return;
                    }
                };

                runtime.block_on(async move {
                    let tls_acceptor = match load_tls_acceptor(&core) {
                        Ok(acceptor) => acceptor,
                        Err(error) => {
                            let _ = ready_tx.send(Err(error));
                            return;
                        }
                    };

                    let listener = match TcpListener::bind(("0.0.0.0", PAIRING_ENDPOINT_PORT)).await
                    {
                        Ok(listener) => listener,
                        Err(error) => {
                            let _ = ready_tx
                                .send(Err(PairingTransportError::Runtime(error.to_string())));
                            return;
                        }
                    };

                    let _ = ready_tx.send(Ok(()));
                    accept_loop(listener, tls_acceptor, core, shutdown_rx).await;
                });
            })
            .map_err(|error| PairingTransportError::Runtime(error.to_string()))?;

        match ready_rx.recv() {
            Ok(Ok(())) => Ok(Self {
                shutdown_tx: Some(shutdown_tx),
                join_handle: Some(join_handle),
            }),
            Ok(Err(error)) => {
                let _ = shutdown_tx.send(());
                let _ = join_handle.join();
                Err(error)
            }
            Err(error) => {
                let _ = shutdown_tx.send(());
                let _ = join_handle.join();
                Err(PairingTransportError::Runtime(error.to_string()))
            }
        }
    }
}

impl Drop for PairingTransport {
    fn drop(&mut self) {
        if let Some(shutdown_tx) = self.shutdown_tx.take() {
            let _ = shutdown_tx.send(());
        }
        if let Some(join_handle) = self.join_handle.take() {
            let _ = join_handle.join();
        }
    }
}

fn load_tls_acceptor(core: &PairingCore) -> Result<TlsAcceptor, PairingTransportError> {
    let inner = core
        .lock()
        .map_err(|error| PairingTransportError::ServerConfig(error.to_string()))?;

    let cert_path = inner.tls_store.paths().certs_dir().join("desktop-cert.pem");
    let key_path = inner.tls_store.paths().certs_dir().join("desktop-key.pem");

    let mut cert_reader = BufReader::new(
        File::open(&cert_path)
            .map_err(|error| PairingTransportError::ServerConfig(error.to_string()))?,
    );
    let mut key_reader = BufReader::new(
        File::open(&key_path)
            .map_err(|error| PairingTransportError::ServerConfig(error.to_string()))?,
    );

    let cert_chain = rustls_pemfile::certs(&mut cert_reader)
        .collect::<Result<Vec<_>, _>>()
        .map_err(|error| PairingTransportError::ServerConfig(error.to_string()))?;
    let Some(private_key) = rustls_pemfile::private_key(&mut key_reader)
        .map_err(|error| PairingTransportError::ServerConfig(error.to_string()))?
    else {
        return Err(PairingTransportError::ServerConfig(
            "desktop private key is missing".to_owned(),
        ));
    };

    let server_config = ServerConfig::builder()
        .with_no_client_auth()
        .with_single_cert(cert_chain, private_key)
        .map_err(|error| PairingTransportError::ServerConfig(error.to_string()))?;

    Ok(TlsAcceptor::from(std::sync::Arc::new(server_config)))
}

async fn accept_loop(
    listener: TcpListener,
    tls_acceptor: TlsAcceptor,
    core: PairingCore,
    mut shutdown_rx: oneshot::Receiver<()>,
) {
    loop {
        tokio::select! {
            _ = &mut shutdown_rx => {
                break;
            }
            accepted = listener.accept() => {
                let Ok((stream, _)) = accepted else {
                    continue;
                };
                let acceptor = tls_acceptor.clone();
                let service_core = core.clone();
                tokio::spawn(async move {
                    let _ = handle_connection(stream, acceptor, service_core).await;
                });
            }
        }
    }
}

async fn handle_connection(
    stream: TcpStream,
    tls_acceptor: TlsAcceptor,
    core: PairingCore,
) -> Result<(), ()> {
    let tls_stream = tls_acceptor.accept(stream).await.map_err(|_| ())?;
    let websocket = accept_pairing_websocket(tls_stream).await.map_err(|_| ())?;
    let mut websocket = websocket;

    let Some(message_result) = websocket.next().await else {
        return Ok(());
    };
    let raw_message = match message_result {
        Ok(Message::Text(text)) => text.to_string(),
        Ok(_) => {
            let error_json = core
                .build_transport_error_message(
                    None,
                    "Desktop websocket expects a text protocol frame as the first message.",
                    current_time_millis(),
                )
                .map_err(|_| ())?;
            let _ = websocket.send(Message::Text(error_json)).await;
            let _ = websocket.close(None).await;
            return Ok(());
        }
        Err(_) => {
            let _ = websocket.close(None).await;
            return Ok(());
        }
    };

    match parse_message_json(&raw_message) {
        Ok(ProtocolMessage::PairRequest(_)) => {
            let outcome = core
                .register_pair_request_at(&raw_message, current_time_millis())
                .map_err(|_| ())?;
            let response_json = match outcome {
                PairRequestOutcome::Immediate(response_json) => response_json,
                PairRequestOutcome::Pending { response_rx, .. } => match response_rx.await {
                    Ok(response_json) => response_json,
                    Err(_) => {
                        let _ = websocket
                            .close(Some(close_frame(
                                CloseCode::Error,
                                "desktop decision unavailable",
                            )))
                            .await;
                        return Ok(());
                    }
                },
            };

            let _ = websocket.send(Message::Text(response_json)).await;
            let _ = websocket.close(None).await;
            Ok(())
        }
        Ok(ProtocolMessage::Hello(message)) => {
            let session_id = message.session_id;
            let response = core
                .establish_session_from_hello_at(message, current_time_millis())
                .map_err(|_| ())?;
            if websocket
                .send(Message::Text(response.response_json.clone()))
                .await
                .is_err()
            {
                let _ = core.mark_session_closed_at(
                    session_id,
                    "Desktop could not deliver hello_ack to the phone.",
                    current_time_millis(),
                );
                let _ = websocket.close(None).await;
                return Ok(());
            }
            if response.close_after_send {
                let _ = websocket.close(None).await;
                return Ok(());
            }

            handle_session_loop(websocket, core, session_id).await
        }
        Ok(other) => {
            let error_json = core
                .build_transport_error_message(
                    Some(other.metadata().device_id),
                    "Desktop pairing only accepts pair_request or hello as the first websocket message.",
                    current_time_millis(),
                )
                .map_err(|_| ())?;
            let _ = websocket.send(Message::Text(error_json)).await;
            let _ = websocket.close(None).await;
            Ok(())
        }
        Err(error) => {
            let error_json = core
                .build_transport_protocol_error_message(
                    None,
                    &error,
                    "Desktop pairing rejected the message",
                    current_time_millis(),
                )
                .map_err(|_| ())?;
            let _ = websocket.send(Message::Text(error_json)).await;
            let _ = websocket.close(None).await;
            Ok(())
        }
    }
}

async fn handle_session_loop<S>(
    mut websocket: WebSocketStream<S>,
    core: PairingCore,
    session_id: protocol::CanonicalUuid,
) -> Result<(), ()>
where
    S: AsyncRead + AsyncWrite + Unpin,
{
    loop {
        let next_message = websocket.next().await;
        let Some(message_result) = next_message else {
            let _ = core.mark_session_closed_at(
                session_id,
                "Trusted session disconnected before the bridge finished or reused the probe path.",
                current_time_millis(),
            );
            return Ok(());
        };

        let raw_message = match message_result {
            Ok(Message::Text(text)) => text.to_string(),
            Ok(Message::Close(_)) => {
                let _ = core.mark_session_closed_at(
                    session_id,
                    "Trusted session closed on the mobile side. Reconnect to verify the bridge again.",
                    current_time_millis(),
                );
                return Ok(());
            }
            Ok(_) => {
                let error_json = core
                    .build_transport_error_message(
                        None,
                        "Trusted sessions only accept text protocol frames.",
                        current_time_millis(),
                    )
                    .map_err(|_| ())?;
                let _ = websocket.send(Message::Text(error_json)).await;
                let _ = websocket.close(None).await;
                let _ = core.mark_session_closed_at(
                    session_id,
                    "Trusted session received a non-text frame and was closed by the desktop.",
                    current_time_millis(),
                );
                return Ok(());
            }
            Err(_) => {
                let _ = core.mark_session_closed_at(
                    session_id,
                    "Trusted session dropped while the desktop was reading the socket.",
                    current_time_millis(),
                );
                return Ok(());
            }
        };

        let response = core
            .handle_session_frame_at(&raw_message, current_time_millis())
            .map_err(|_| ())?;
        if websocket
            .send(Message::Text(response.response_json.clone()))
            .await
            .is_err()
        {
            let _ = core.mark_session_closed_at(
                session_id,
                "Desktop could not deliver the reusable-session response to the phone.",
                current_time_millis(),
            );
            return Ok(());
        }
        if response.close_after_send {
            let _ = websocket.close(None).await;
            let _ = core.mark_session_closed_at(
                session_id,
                "Desktop closed the reusable session after an invalid or stale message.",
                current_time_millis(),
            );
            return Ok(());
        }
    }
}

#[allow(clippy::result_large_err)]
async fn accept_pairing_websocket<S>(stream: S) -> Result<WebSocketStream<S>, WebSocketError>
where
    S: AsyncRead + AsyncWrite + Unpin,
{
    accept_hdr_async(stream, |request: &Request, response: Response| {
        if request.uri().path() == PAIRING_ENDPOINT_PATH {
            Ok(response)
        } else {
            Err(pairing_endpoint_not_found())
        }
    })
    .await
}

#[allow(clippy::result_large_err)]
fn pairing_endpoint_not_found() -> ErrorResponse {
    HttpResponse::builder()
        .status(StatusCode::NOT_FOUND)
        .body(Some(
            "VoiceInputBridge pairing only serves websocket requests at /ws".to_owned(),
        ))
        .expect("error response should be constructable")
}

fn close_frame(code: CloseCode, reason: &str) -> CloseFrame<'_> {
    CloseFrame {
        code,
        reason: reason.to_owned().into(),
    }
}
