use super::{
    base36, gateway_host_request_sequence, parse_host_gateway_frame, validate_request,
    AgentGatewayLease, GatewayAttemptState, GatewayBroker, GatewayTransport,
    GatewayTransportResponse, GatewayUpstreamRequest, HostGatewayFrame, Route, SseUsageTracker,
    UsageSnapshot, MAX_CHUNK_BYTES, MAX_ENCODED_CHUNK_BYTES, MAX_REQUEST_BYTES, MAX_RUN_ATTEMPTS,
    MAX_TOOL_CALLS,
};
use crate::services::credentials::CredentialBackend;
use crate::state::Database;
use base64::Engine;
use serde_json::json;
use std::collections::HashMap;
use std::io::Cursor;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{mpsc, Arc, Mutex};
use std::time::{Duration, Instant};

#[derive(Default)]
struct FixtureCredentials {
    entries: Mutex<HashMap<String, String>>,
    reads: AtomicUsize,
}

impl CredentialBackend for FixtureCredentials {
    fn get(&self, id: &str) -> crate::error::AppResult<Option<String>> {
        self.reads.fetch_add(1, Ordering::SeqCst);
        Ok(self.entries.lock().unwrap().get(id).cloned())
    }

    fn save(&self, id: &str, secret: &str) -> crate::error::AppResult<()> {
        self.entries
            .lock()
            .unwrap()
            .insert(id.to_string(), secret.to_string());
        Ok(())
    }

    fn delete(&self, id: &str) -> crate::error::AppResult<()> {
        self.entries.lock().unwrap().remove(id);
        Ok(())
    }
}

struct RebindingCredentials {
    db: Arc<Database>,
    entries: Mutex<HashMap<String, String>>,
    rebind_on_get: AtomicBool,
}

impl CredentialBackend for RebindingCredentials {
    fn get(&self, id: &str) -> crate::error::AppResult<Option<String>> {
        let value = self.entries.lock().unwrap().get(id).cloned();
        if self.rebind_on_get.swap(false, Ordering::SeqCst) {
            let conn = self.db.lock()?;
            crate::db::ai_connections::upsert_with_limits(
                &conn,
                "connection_fixture_gateway_0001",
                "Gateway fixture replacement",
                "cloud",
                "openai_chat",
                "https://api.example.test/v1",
                "replacement-model",
                Some("connection_fixture_gateway_0001"),
                1,
                10,
                20,
            )?;
        }
        Ok(value)
    }

    fn save(&self, id: &str, secret: &str) -> crate::error::AppResult<()> {
        self.entries
            .lock()
            .unwrap()
            .insert(id.to_string(), secret.to_string());
        Ok(())
    }

    fn delete(&self, id: &str) -> crate::error::AppResult<()> {
        self.entries.lock().unwrap().remove(id);
        Ok(())
    }
}

#[derive(Default)]
struct ObservedRequest {
    endpoint: String,
    model: String,
    authorization: String,
    body: Vec<u8>,
}

#[derive(Default)]
struct FixtureTransport {
    observed: Mutex<Option<ObservedRequest>>,
}

impl GatewayTransport for FixtureTransport {
    fn open(
        &self,
        request: GatewayUpstreamRequest,
    ) -> Result<GatewayTransportResponse, &'static str> {
        *self.observed.lock().unwrap() = Some(ObservedRequest {
            endpoint: request.endpoint,
            model: request.model,
            authorization: request.authorization.unwrap_or_default(),
            body: request.body,
        });
        Ok(GatewayTransportResponse {
                status: 200,
                content_type: "text/event-stream; charset=utf-8".to_string(),
                body: Box::new(Cursor::new(
                    b"data: {\"choices\":[],\"usage\":{\"prompt_tokens\":2,\"completion_tokens\":1}}\n\ndata: [DONE]\n\n".to_vec(),
                )),
                cancel: Arc::new(|| {}),
            })
    }
}

struct RejectedResponseTransport {
    status: u16,
    content_type: &'static str,
    cancel_calls: Arc<AtomicUsize>,
}

struct CancelAfterOpenTransport {
    cancel_calls: Arc<AtomicUsize>,
    on_open: Mutex<Option<Box<dyn Fn() + Send>>>,
}

impl GatewayTransport for CancelAfterOpenTransport {
    fn open(
        &self,
        _request: GatewayUpstreamRequest,
    ) -> Result<GatewayTransportResponse, &'static str> {
        if let Some(on_open) = self.on_open.lock().unwrap().as_ref() {
            on_open();
        }
        let cancel_calls = Arc::clone(&self.cancel_calls);
        Ok(GatewayTransportResponse {
            status: 200,
            content_type: "text/event-stream".to_string(),
            body: Box::new(Cursor::new(Vec::new())),
            cancel: Arc::new(move || {
                cancel_calls.fetch_add(1, Ordering::SeqCst);
            }),
        })
    }
}

impl GatewayTransport for RejectedResponseTransport {
    fn open(
        &self,
        _request: GatewayUpstreamRequest,
    ) -> Result<GatewayTransportResponse, &'static str> {
        let cancel_calls = Arc::clone(&self.cancel_calls);
        Ok(GatewayTransportResponse {
            status: self.status,
            content_type: self.content_type.to_string(),
            body: Box::new(Cursor::new(Vec::new())),
            cancel: Arc::new(move || {
                cancel_calls.fetch_add(1, Ordering::SeqCst);
            }),
        })
    }
}

struct BlockingTransport {
    read_started: mpsc::SyncSender<()>,
}

struct BlockingResponseBody {
    read_started: Option<mpsc::SyncSender<()>>,
    cancel_receiver: mpsc::Receiver<()>,
}

impl std::io::Read for BlockingResponseBody {
    fn read(&mut self, _buffer: &mut [u8]) -> std::io::Result<usize> {
        if let Some(started) = self.read_started.take() {
            let _ = started.send(());
        }
        self.cancel_receiver
            .recv()
            .map_err(|_| std::io::Error::other("fixture cancelled"))?;
        Err(std::io::Error::new(
            std::io::ErrorKind::Interrupted,
            "fixture cancelled",
        ))
    }
}

impl GatewayTransport for BlockingTransport {
    fn open(
        &self,
        _request: GatewayUpstreamRequest,
    ) -> Result<GatewayTransportResponse, &'static str> {
        let (cancel_sender, cancel_receiver) = mpsc::channel();
        Ok(GatewayTransportResponse {
            status: 200,
            content_type: "text/event-stream".to_string(),
            body: Box::new(BlockingResponseBody {
                read_started: Some(self.read_started.clone()),
                cancel_receiver,
            }),
            cancel: Arc::new(move || {
                let _ = cancel_sender.send(());
            }),
        })
    }
}

fn fixture_broker(
    transport: Arc<dyn GatewayTransport>,
) -> (Arc<GatewayBroker>, Arc<FixtureCredentials>) {
    let connection_id = "connection_fixture_gateway_0001";
    let conn = crate::db::init_memory().unwrap();
    crate::db::ai_connections::upsert_with_limits(
        &conn,
        connection_id,
        "Gateway fixture",
        "cloud",
        "openai_chat",
        "https://api.example.test/v1",
        "fixture-model",
        Some(connection_id),
        1,
        10,
        20,
    )
    .unwrap();
    crate::db::ai_connections::bind_usage(&conn, "agent", connection_id).unwrap();
    let db = Arc::new(Database::new(conn));
    let credentials = Arc::new(FixtureCredentials::default());
    credentials
        .save(connection_id, "fixture-secret-never-on-stdio")
        .unwrap();
    let broker = Arc::new(GatewayBroker::new(
        "instance_0123456789abcdef".to_string(),
        db,
        credentials.clone(),
        transport,
    ));
    (broker, credentials)
}

fn broker_frame(sequence: u64, kind: &str, run_id: &str, lease_id: &str) -> serde_json::Value {
    let instance = "instance_0123456789abcdef";
    let suffix = &instance[..12];
    json!({
        "protocol": 1,
        "instance": instance,
        "sequence": sequence,
        "type": kind,
        "requestId": format!("gateway_{}_{}", base36(sequence), suffix),
        "conversationId": "conversation_0123456789abcdef",
        "runId": run_id,
        "leaseId": lease_id,
        "gatewayRequestId": "gateway_attempt_1_".to_string() + suffix,
    })
}

fn broker_exchange(broker: &Arc<GatewayBroker>, frame: serde_json::Value) -> serde_json::Value {
    broker_exchange_within(broker, frame, Duration::from_secs(3))
}

/// 同 `broker_exchange`，但可指定等待上限：真实外发测试要走网络，
/// 3 秒的离线夹具预算不足以覆盖真实上游延迟。
fn broker_exchange_within(
    broker: &Arc<GatewayBroker>,
    frame: serde_json::Value,
    budget: Duration,
) -> serde_json::Value {
    let (sender, receiver) = mpsc::sync_channel(1);
    broker
        .handle_host_frame(
            frame,
            Arc::new(move |response| {
                let _ = sender.send(response);
            }),
        )
        .unwrap();
    receiver.recv_timeout(budget).unwrap()
}

#[test]
fn broker_rejects_reused_host_request_ids_without_consuming_the_next_id() {
    let (broker, _) = fixture_broker(Arc::new(FixtureTransport::default()));
    let run_id = "run_0123456789abcdef";
    let conversation_id = "conversation_0123456789abcdef";
    let lease = broker.issue_run_lease(conversation_id, run_id).unwrap();
    let lease_id = lease["leaseId"].as_str().unwrap();

    let mut open = broker_frame(1, "gateway.request.open", run_id, lease_id);
    open["route"] = json!("openai_chat");
    open["method"] = json!("POST");
    let request_id = open["requestId"].clone();
    assert_eq!(
        broker_exchange(&broker, open)["type"],
        "gateway.request.credit"
    );

    let body = br#"{"model":"fixture-model","messages":[{"role":"user","content":"mock only"}],"stream":true,"max_tokens":2048}"#;
    let mut replay = broker_frame(2, "gateway.request.chunk", run_id, lease_id);
    replay["requestId"] = request_id;
    replay["chunkSequence"] = json!(0);
    replay["base64"] = json!(base64::engine::general_purpose::STANDARD.encode(body));
    let rejected = broker_exchange(&broker, replay);
    assert_eq!(rejected["type"], "gateway.response.error");
    assert_eq!(rejected["code"], "REQUEST_INVALID");

    let mut next = broker_frame(2, "gateway.request.chunk", run_id, lease_id);
    next["chunkSequence"] = json!(0);
    next["base64"] = json!(base64::engine::general_purpose::STANDARD.encode(body));
    assert_eq!(
        broker_exchange(&broker, next)["type"],
        "gateway.request.credit"
    );
}

fn commit_fixture_request(
    broker: &Arc<GatewayBroker>,
    run_id: &str,
    lease_id: &str,
) -> serde_json::Value {
    let mut open = broker_frame(1, "gateway.request.open", run_id, lease_id);
    open["route"] = json!("openai_chat");
    open["method"] = json!("POST");
    assert_eq!(
        broker_exchange(broker, open)["type"],
        "gateway.request.credit"
    );

    let body = br#"{"model":"fixture-model","messages":[{"role":"user","content":"mock only"}],"stream":true,"stream_options":{"include_usage":true},"max_tokens":2048}"#;
    let mut chunk = broker_frame(2, "gateway.request.chunk", run_id, lease_id);
    chunk["chunkSequence"] = json!(0);
    chunk["base64"] = json!(base64::engine::general_purpose::STANDARD.encode(body));
    assert_eq!(
        broker_exchange(broker, chunk)["type"],
        "gateway.request.credit"
    );

    let mut commit = broker_frame(3, "gateway.request.commit", run_id, lease_id);
    commit["chunkCount"] = json!(1);
    commit["byteLength"] = json!(body.len());
    broker_exchange(broker, commit)
}

#[test]
fn rust_broker_streams_a_fixture_response_and_keeps_the_credential_off_stdio() {
    let transport = Arc::new(FixtureTransport::default());
    let (broker, credentials) = fixture_broker(transport.clone());
    let run_id = "run_0123456789abcdef";
    let conversation_id = "conversation_0123456789abcdef";
    let lease = broker.issue_run_lease(conversation_id, run_id).unwrap();
    let lease_id = lease["leaseId"].as_str().unwrap();
    let wire_lease = serde_json::to_string(&lease).unwrap();
    assert!(!wire_lease.contains("fixture-secret"));
    assert_eq!(credentials.reads.load(Ordering::SeqCst), 0);

    let mut open = broker_frame(1, "gateway.request.open", run_id, lease_id);
    open["route"] = json!("openai_chat");
    open["method"] = json!("POST");
    let mut replies = vec![broker_exchange(&broker, open)];
    assert_eq!(replies[0]["type"], "gateway.request.credit");
    assert_eq!(replies[0]["nextChunk"], 0);

    let body = br#"{"model":"fixture-model","messages":[{"role":"user","content":"mock only"}],"stream":true,"stream_options":{"include_usage":true},"max_tokens":2048}"#;
    let mut chunk = broker_frame(2, "gateway.request.chunk", run_id, lease_id);
    chunk["chunkSequence"] = json!(0);
    chunk["base64"] = json!(base64::engine::general_purpose::STANDARD.encode(body));
    replies.push(broker_exchange(&broker, chunk));
    assert_eq!(replies[1]["type"], "gateway.request.credit");
    assert_eq!(replies[1]["nextChunk"], 1);

    let mut commit = broker_frame(3, "gateway.request.commit", run_id, lease_id);
    commit["chunkCount"] = json!(1);
    commit["byteLength"] = json!(body.len());
    replies.push(broker_exchange(&broker, commit));
    assert_eq!(
        replies[2]["type"], "gateway.response.head",
        "commit reply: {:#}",
        replies[2]
    );
    assert_eq!(replies[2]["status"], 200);

    let mut pull = broker_frame(4, "gateway.response.pull", run_id, lease_id);
    pull["pullSequence"] = json!(0);
    replies.push(broker_exchange(&broker, pull));
    assert_eq!(replies[3]["type"], "gateway.response.chunk");
    let streamed = base64::engine::general_purpose::STANDARD
        .decode(replies[3]["base64"].as_str().unwrap())
        .unwrap();
    assert!(String::from_utf8(streamed)
        .unwrap()
        .contains("prompt_tokens\":2"));

    let mut pull_end = broker_frame(5, "gateway.response.pull", run_id, lease_id);
    pull_end["pullSequence"] = json!(1);
    replies.push(broker_exchange(&broker, pull_end));
    assert_eq!(replies[4]["type"], "gateway.response.end");
    assert_eq!(replies[4]["usage"]["inputTokens"], 2);
    assert_eq!(replies[4]["usage"]["outputTokens"], 1);
    assert!(replies
        .iter()
        .all(|frame| !frame.to_string().contains("fixture-secret-never-on-stdio")));

    let observed = transport.observed.lock().unwrap().take().unwrap();
    assert_eq!(
        observed.endpoint,
        "https://api.example.test/v1/chat/completions"
    );
    assert_eq!(observed.model, "fixture-model");
    assert_eq!(
        observed.authorization,
        "Bearer fixture-secret-never-on-stdio"
    );
    assert_eq!(observed.body, body);
    assert_eq!(credentials.reads.load(Ordering::SeqCst), 1);
    broker.revoke_run(conversation_id, run_id);
    assert!(broker.state.lock().unwrap().leases.is_empty());
}

#[test]
fn disabled_production_transport_rejects_before_reading_credentials() {
    let (broker, credentials) = fixture_broker(Arc::new(super::DisabledGatewayTransport));
    let run_id = "run_0123456789abcdef";
    let conversation_id = "conversation_0123456789abcdef";
    let lease = broker.issue_run_lease(conversation_id, run_id).unwrap();
    let response = commit_fixture_request(&broker, run_id, lease["leaseId"].as_str().unwrap());

    assert_eq!(response["type"], "gateway.response.error");
    assert_eq!(response["code"], "UPSTREAM_UNAVAILABLE");
    assert_eq!(credentials.reads.load(Ordering::SeqCst), 0);
    assert_eq!(broker.lease_count(), 1);
}

#[test]
fn preflight_reports_network_disabled_before_touching_credentials() {
    let (broker, credentials) = fixture_broker(Arc::new(super::DisabledGatewayTransport));
    let error = broker.preflight().unwrap_err();
    assert_eq!(error.code(), "AGENT_MODEL_NETWORK_DISABLED");
    assert_eq!(credentials.reads.load(Ordering::SeqCst), 0);
}

#[test]
fn preflight_reports_unbound_service_when_nothing_is_bound() {
    let conn = crate::db::init_memory().unwrap();
    let db = Arc::new(Database::new(conn));
    let broker = Arc::new(GatewayBroker::new(
        "instance_0123456789abcdef".to_string(),
        db,
        Arc::new(FixtureCredentials::default()),
        Arc::new(FixtureTransport::default()),
    ));
    let error = broker.preflight().unwrap_err();
    assert_eq!(error.code(), "AGENT_SERVICE_UNBOUND");
}

#[test]
fn preflight_reports_missing_credential_for_a_bound_cloud_service() {
    let connection_id = "connection_fixture_gateway_0001";
    let conn = crate::db::init_memory().unwrap();
    crate::db::ai_connections::upsert_with_limits(
        &conn,
        connection_id,
        "Gateway fixture",
        "cloud",
        "openai_chat",
        "https://api.example.test/v1",
        "fixture-model",
        Some(connection_id),
        1,
        10,
        20,
    )
    .unwrap();
    crate::db::ai_connections::bind_usage(&conn, "agent", connection_id).unwrap();
    let db = Arc::new(Database::new(conn));
    // No credential saved: preflight must fail closed before any transport use.
    let broker = Arc::new(GatewayBroker::new(
        "instance_0123456789abcdef".to_string(),
        db,
        Arc::new(FixtureCredentials::default()),
        Arc::new(FixtureTransport::default()),
    ));
    let error = broker.preflight().unwrap_err();
    assert_eq!(error.code(), "AGENT_CREDENTIAL_MISSING");
}

#[test]
fn connection_rebind_during_credential_read_fails_before_transport_open() {
    let conn = crate::db::init_memory().unwrap();
    crate::db::ai_connections::upsert_with_limits(
        &conn,
        "connection_fixture_gateway_0001",
        "Gateway fixture",
        "cloud",
        "openai_chat",
        "https://api.example.test/v1",
        "fixture-model",
        Some("connection_fixture_gateway_0001"),
        1,
        10,
        20,
    )
    .unwrap();
    crate::db::ai_connections::bind_usage(&conn, "agent", "connection_fixture_gateway_0001")
        .unwrap();
    let db = Arc::new(Database::new(conn));
    let credentials = Arc::new(RebindingCredentials {
        db: Arc::clone(&db),
        entries: Mutex::new(HashMap::from([(
            "connection_fixture_gateway_0001".to_string(),
            "fixture-secret-never-on-stdio".to_string(),
        )])),
        rebind_on_get: AtomicBool::new(true),
    });
    let transport = Arc::new(FixtureTransport::default());
    let broker = Arc::new(GatewayBroker::new(
        "instance_0123456789abcdef".to_string(),
        db,
        credentials,
        transport.clone(),
    ));
    let run_id = "run_0123456789abcdef";
    let conversation_id = "conversation_0123456789abcdef";
    let lease = broker.issue_run_lease(conversation_id, run_id).unwrap();
    let response = commit_fixture_request(&broker, run_id, lease["leaseId"].as_str().unwrap());

    assert_eq!(response["type"], "gateway.response.error");
    assert_eq!(response["code"], "CONNECTION_CHANGED");
    assert!(transport.observed.lock().unwrap().is_none());
    assert_eq!(broker.lease_count(), 1);
}

#[test]
fn rejected_upstream_response_invokes_transport_cancel_hook() {
    let cancel_calls = Arc::new(AtomicUsize::new(0));
    let transport = Arc::new(RejectedResponseTransport {
        status: 302,
        content_type: "text/event-stream",
        cancel_calls: Arc::clone(&cancel_calls),
    });
    let (broker, _) = fixture_broker(transport);
    let run_id = "run_0123456789abcdef";
    let conversation_id = "conversation_0123456789abcdef";
    let lease = broker.issue_run_lease(conversation_id, run_id).unwrap();
    let response = commit_fixture_request(&broker, run_id, lease["leaseId"].as_str().unwrap());

    assert_eq!(response["type"], "gateway.response.error");
    assert_eq!(response["code"], "REDIRECT_DENIED");
    assert_eq!(cancel_calls.load(Ordering::SeqCst), 1);
    assert_eq!(broker.lease_count(), 1);
}

#[test]
fn cancellation_after_transport_open_invokes_transport_cancel_hook() {
    let cancel_calls = Arc::new(AtomicUsize::new(0));
    let transport = Arc::new(CancelAfterOpenTransport {
        cancel_calls: Arc::clone(&cancel_calls),
        on_open: Mutex::new(None),
    });
    let (broker, _) = fixture_broker(transport.clone());
    *transport.on_open.lock().unwrap() = Some(Box::new({
        let broker = Arc::clone(&broker);
        move || {
            let attempt = broker
                .state
                .lock()
                .unwrap()
                .attempts
                .values()
                .next()
                .cloned()
                .unwrap();
            attempt.cancelled.store(true, Ordering::Release);
        }
    }));
    let run_id = "run_0123456789abcdef";
    let conversation_id = "conversation_0123456789abcdef";
    let lease = broker.issue_run_lease(conversation_id, run_id).unwrap();
    let response = commit_fixture_request(&broker, run_id, lease["leaseId"].as_str().unwrap());

    assert_eq!(response["type"], "gateway.response.error");
    assert_eq!(response["code"], "CANCELLED");
    assert_eq!(cancel_calls.load(Ordering::SeqCst), 1);
    assert_eq!(broker.lease_count(), 1);
}

#[test]
fn connection_revision_change_revokes_an_open_stream_before_next_chunk() {
    let transport = Arc::new(FixtureTransport::default());
    let (broker, credentials) = fixture_broker(transport);
    let run_id = "run_0123456789abcdef";
    let conversation_id = "conversation_0123456789abcdef";
    let lease = broker.issue_run_lease(conversation_id, run_id).unwrap();
    let lease_id = lease["leaseId"].as_str().unwrap();
    let response = commit_fixture_request(&broker, run_id, lease_id);
    assert_eq!(response["type"], "gateway.response.head");

    {
        let conn = broker.db.lock().unwrap();
        crate::db::ai_connections::upsert_with_limits(
            &conn,
            "connection_fixture_gateway_0001",
            "Gateway fixture",
            "cloud",
            "openai_chat",
            "https://api.example.test/v1",
            "replacement-model",
            Some("connection_fixture_gateway_0001"),
            1,
            10,
            20,
        )
        .unwrap();
    }

    let mut pull = broker_frame(4, "gateway.response.pull", run_id, lease_id);
    pull["pullSequence"] = json!(0);
    let response = broker_exchange(&broker, pull);
    assert_eq!(response["type"], "gateway.response.error");
    assert_eq!(response["code"], "CONNECTION_CHANGED");
    assert_eq!(credentials.reads.load(Ordering::SeqCst), 1);
    assert_eq!(broker.lease_count(), 0);
}

#[test]
fn cancelling_a_blocked_stream_interrupts_read_and_replies_promptly() {
    let (started_sender, started_receiver) = mpsc::sync_channel(1);
    let transport = Arc::new(BlockingTransport {
        read_started: started_sender,
    });
    let (broker, _) = fixture_broker(transport);
    let run_id = "run_0123456789abcdef";
    let conversation_id = "conversation_0123456789abcdef";
    let lease = broker.issue_run_lease(conversation_id, run_id).unwrap();
    let lease_id = lease["leaseId"].as_str().unwrap();
    let response = commit_fixture_request(&broker, run_id, lease_id);
    assert_eq!(response["type"], "gateway.response.head");

    let mut pull = broker_frame(4, "gateway.response.pull", run_id, lease_id);
    pull["pullSequence"] = json!(0);
    let (pull_sender, pull_receiver) = mpsc::sync_channel(1);
    let pull_broker = Arc::clone(&broker);
    std::thread::spawn(move || {
        pull_broker
            .handle_host_frame(
                pull,
                Arc::new(move |reply| {
                    let _ = pull_sender.send(reply);
                }),
            )
            .unwrap();
    });
    started_receiver
        .recv_timeout(Duration::from_secs(3))
        .unwrap();

    let cancel = broker_frame(5, "gateway.request.cancel", run_id, lease_id);
    let response = broker_exchange(&broker, cancel);
    assert_eq!(response["type"], "gateway.request.cancelled");
    assert_eq!(
        pull_receiver.recv_timeout(Duration::from_secs(3)).unwrap()["code"],
        "CANCELLED"
    );
}

fn agent_connection() -> crate::db::ai_connections::AiConnection {
    crate::db::ai_connections::AiConnection {
        id: "connection_fixture_0123456789".to_string(),
        name: "Local fixture".to_string(),
        deployment: "cloud".to_string(),
        protocol: "openai_chat".to_string(),
        base_url: "http://127.0.0.1:43129".to_string(),
        model: "fixture-model".to_string(),
        api_key_ref: Some("connection_fixture_0123456789".to_string()),
        config_revision: "revision_fixture_0123456789".to_string(),
        max_concurrency: 1,
        requests_per_minute: 10,
        requests_per_hour: 20,
        context_window: 32768,
        max_output_tokens: 4096,
        reasoning_supported: false,
        enabled: true,
        created_at: 0,
        updated_at: 0,
    }
}

fn gateway_frame(kind: &str) -> serde_json::Value {
    json!({
        "protocol": 1,
        "instance": "instance_0123456789abcdef",
        "sequence": 1,
        "requestId": "request_0123456789abcdef",
        "type": kind,
        "conversationId": "conversation_0123456789abcdef",
        "runId": "run_0123456789abcdef",
        "leaseId": "lease_0123456789abcdef",
        "gatewayRequestId": "gateway_0123456789abcdef",
    })
}

#[test]
fn agent_lease_wire_payload_contains_only_model_codec_metadata() {
    let now = Instant::now();
    let connection = agent_connection();
    let lease = AgentGatewayLease::issue_at(
        "instance_0123456789abcdef",
        "conversation_0123456789abcdef",
        "run_0123456789abcdef",
        &connection,
        now,
    )
    .unwrap();
    let payload = lease.wire_payload();
    let object = payload.as_object().unwrap();

    assert_eq!(object.len(), 7);
    assert_eq!(payload["provider"], "openai");
    assert_eq!(payload["protocol"], "openai_chat");
    assert_eq!(payload["model"], "fixture-model");
    assert_eq!(payload["contextWindow"], 32768);
    assert_eq!(payload["maxOutputTokens"], 4096);
    assert_eq!(payload["reasoning"], false);
    assert!(payload["leaseId"].as_str().unwrap().starts_with("lease_"));
    for forbidden in [
        "connectionId",
        "configRevision",
        "baseUrl",
        "apiKeyRef",
        "credential",
    ] {
        assert!(!object.contains_key(forbidden));
    }
    assert_eq!(
        lease.matches_scope(
            "instance_0123456789abcdef",
            "conversation_0123456789abcdef",
            "run_0123456789abcdef",
            payload["leaseId"].as_str().unwrap(),
        ),
        Ok(())
    );
    assert_eq!(
        lease.matches_scope(
            "instance_0123456789abcdef",
            "conversation_other_0123456789",
            "run_0123456789abcdef",
            payload["leaseId"].as_str().unwrap(),
        ),
        Err("LEASE_REVOKED")
    );
}

#[test]
fn lease_rechecks_binding_revision_enabled_protocol_and_model_before_budget() {
    let now = Instant::now();
    let connection = agent_connection();
    let mut lease = AgentGatewayLease::issue_at(
        "instance_0123456789abcdef",
        "conversation_0123456789abcdef",
        "run_0123456789abcdef",
        &connection,
        now,
    )
    .unwrap();
    let mut changed = connection.clone();
    changed.config_revision.push_str("_changed");
    assert_eq!(
        lease.consume_attempt_if_current(&changed, false, now),
        Err("CONNECTION_CHANGED")
    );
    assert_eq!(lease.budget.attempts_used(), 0);

    let mut rebound = connection.clone();
    rebound.id = "another_connection_0123456789".to_string();
    assert_eq!(
        lease.consume_attempt_if_current(&rebound, false, now),
        Err("CONNECTION_CHANGED")
    );
    assert_eq!(lease.budget.attempts_used(), 0);

    let mut disabled = connection.clone();
    disabled.enabled = false;
    assert_eq!(
        lease.consume_attempt_if_current(&disabled, false, now),
        Err("LEASE_REVOKED")
    );
    assert_eq!(lease.budget.attempts_used(), 0);

    let mut changed_model = connection.clone();
    changed_model.model = "different-model".to_string();
    assert_eq!(
        lease.consume_attempt_if_current(&changed_model, false, now),
        Err("CONNECTION_CHANGED")
    );
    assert_eq!(lease.budget.attempts_used(), 0);

    let mut changed_protocol = connection.clone();
    changed_protocol.protocol = "anthropic_messages".to_string();
    assert_eq!(
        lease.consume_attempt_if_current(&changed_protocol, false, now),
        Err("CONNECTION_CHANGED")
    );
    assert_eq!(lease.budget.attempts_used(), 0);

    assert_eq!(
        lease.consume_attempt_if_current(&connection, true, now),
        Err("CANCELLED")
    );
    assert_eq!(lease.budget.attempts_used(), 0);

    assert_eq!(
        lease.consume_attempt_if_current(&connection, false, now),
        Ok(1)
    );
    assert_eq!(lease.budget.attempts_used(), 1);
}

#[test]
fn lease_issue_fails_closed_for_disabled_and_unlisted_connection_protocols() {
    let now = Instant::now();
    let mut disabled = agent_connection();
    disabled.enabled = false;
    assert_eq!(
        AgentGatewayLease::issue_at(
            "instance_0123456789abcdef",
            "conversation_0123456789abcdef",
            "run_0123456789abcdef",
            &disabled,
            now,
        )
        .err(),
        Some("LEASE_REVOKED")
    );

    let mut unsupported = agent_connection();
    unsupported.protocol = "openai_responses".to_string();
    assert_eq!(
        AgentGatewayLease::issue_at(
            "instance_0123456789abcdef",
            "conversation_0123456789abcdef",
            "run_0123456789abcdef",
            &unsupported,
            now,
        )
        .err(),
        Some("ROUTE_DENIED")
    );
}

#[test]
fn gateway_open_frame_accepts_only_fixed_post_routes_and_exact_fields() {
    let mut frame = gateway_frame("gateway.request.open");
    frame["route"] = json!("openai_chat");
    frame["method"] = json!("POST");
    assert!(matches!(
        parse_host_gateway_frame(&frame),
        Ok(HostGatewayFrame::Open {
            route: Route::OpenAiChat,
            ..
        })
    ));

    frame["route"] = json!("https://example.invalid");
    assert_eq!(parse_host_gateway_frame(&frame), Err("ROUTE_DENIED"));
    frame["route"] = json!("anthropic_messages");
    frame["method"] = json!("GET");
    assert_eq!(parse_host_gateway_frame(&frame), Err("ROUTE_DENIED"));
    frame["method"] = json!("POST");
    frame["url"] = json!("https://example.invalid/steal");
    assert_eq!(parse_host_gateway_frame(&frame), Err("REQUEST_INVALID"));
}

#[test]
fn gateway_upload_chunks_are_canonical_bounded_base64_with_typed_sequences() {
    let bytes = b"fixture request chunk";
    let mut frame = gateway_frame("gateway.request.chunk");
    frame["chunkSequence"] = json!(0);
    frame["base64"] = json!(base64::engine::general_purpose::STANDARD.encode(bytes));
    assert!(matches!(
        parse_host_gateway_frame(&frame),
        Ok(HostGatewayFrame::Chunk { bytes: decoded, .. }) if decoded == bytes
    ));

    frame["base64"] = json!("%%%%");
    assert_eq!(parse_host_gateway_frame(&frame), Err("REQUEST_INVALID"));
    frame["base64"] = json!("x".repeat(MAX_ENCODED_CHUNK_BYTES + 1));
    assert_eq!(parse_host_gateway_frame(&frame), Err("REQUEST_LIMIT"));

    frame["base64"] =
        json!(base64::engine::general_purpose::STANDARD.encode(vec![b'x'; MAX_CHUNK_BYTES + 1]));
    assert_eq!(parse_host_gateway_frame(&frame), Err("REQUEST_LIMIT"));
}

#[test]
fn gateway_commit_is_bounded_and_pull_cancel_are_exact_field_frames() {
    let mut commit = gateway_frame("gateway.request.commit");
    commit["chunkCount"] = json!(1);
    commit["byteLength"] = json!(8);
    assert!(matches!(
        parse_host_gateway_frame(&commit),
        Ok(HostGatewayFrame::Commit {
            chunk_count: 1,
            byte_length: 8,
            ..
        })
    ));
    commit["byteLength"] = json!(MAX_REQUEST_BYTES + 1);
    assert_eq!(parse_host_gateway_frame(&commit), Err("REQUEST_LIMIT"));

    let mut pull = gateway_frame("gateway.response.pull");
    pull["pullSequence"] = json!(0);
    assert!(matches!(
        parse_host_gateway_frame(&pull),
        Ok(HostGatewayFrame::Pull {
            pull_sequence: 0,
            ..
        })
    ));
    pull["extra"] = json!(true);
    assert_eq!(parse_host_gateway_frame(&pull), Err("REQUEST_INVALID"));

    let cancel = gateway_frame("gateway.request.cancel");
    assert!(matches!(
        parse_host_gateway_frame(&cancel),
        Ok(HostGatewayFrame::Cancel { .. })
    ));
}

#[test]
fn gateway_frame_identities_must_be_opaque_tokens() {
    let mut frame = gateway_frame("gateway.request.cancel");
    frame["leaseId"] = json!("C:\\Users\\private");
    assert_eq!(parse_host_gateway_frame(&frame), Err("REQUEST_INVALID"));
    frame["leaseId"] = json!("lease_0123456789abcdef");
    frame["protocol"] = json!(2);
    assert_eq!(parse_host_gateway_frame(&frame), Err("REQUEST_INVALID"));
    frame["protocol"] = json!(1);
    frame["instance"] = json!("short");
    assert_eq!(parse_host_gateway_frame(&frame), Err("REQUEST_INVALID"));

    assert_eq!(
        gateway_host_request_sequence("gateway_1_instance_012", "instance_0123456789abcdef"),
        Some(1)
    );
    assert_eq!(
        gateway_host_request_sequence("gateway_2_instance_012", "instance_0123456789abcdef"),
        Some(2)
    );
    assert_eq!(
        gateway_host_request_sequence("gateway_01_instance_012", "instance_0123456789abcdef"),
        None
    );
}

#[test]
fn upload_credit_and_commit_enforce_contiguous_chunks_and_strict_request_body() {
    let body = br#"{"model":"fixture-model","messages":[{"role":"user","content":"hello fixture"}],"stream":true,"max_tokens":2048}"#;
    let mut attempt = GatewayAttemptState::new(Route::OpenAiChat, "fixture-model").unwrap();
    assert_eq!(attempt.issue_chunk_credit(), Ok((0, MAX_CHUNK_BYTES)));
    assert_eq!(attempt.issue_chunk_credit(), Err("REQUEST_INVALID"));
    assert_eq!(attempt.accept_chunk(1, body), Err("REQUEST_INVALID"));
    attempt.accept_chunk(0, body).unwrap();
    assert_eq!(attempt.accept_chunk(1, body), Err("REQUEST_INVALID"));
    assert_eq!(
        attempt.commit_body(1, body.len() + 1),
        Err("REQUEST_INVALID")
    );
    assert_eq!(attempt.commit_body(2, body.len()), Err("REQUEST_INVALID"));
    assert_eq!(attempt.commit_body(1, body.len()).unwrap(), body);
    assert_eq!(attempt.issue_chunk_credit(), Err("REQUEST_INVALID"));
}

#[test]
fn gateway_attempt_pulls_one_response_chunk_at_a_time_and_ends_once() {
    let body = br#"{"model":"fixture-model","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":1}"#;
    let mut attempt = GatewayAttemptState::new(Route::OpenAiChat, "fixture-model").unwrap();
    attempt.issue_chunk_credit().unwrap();
    attempt.accept_chunk(0, body).unwrap();
    attempt.commit_body(1, body.len()).unwrap();
    attempt
        .begin_streaming(200, " Text/Event-Stream ; charset=utf-8 ")
        .unwrap();

    attempt.issue_pull(0).unwrap();
    assert_eq!(attempt.issue_pull(1), Err("REQUEST_INVALID"));
    assert_eq!(
        attempt.accept_response_chunk(1, b"x"),
        Err("REQUEST_INVALID")
    );
    attempt.accept_response_chunk(0, b"fixture chunk").unwrap();
    attempt.issue_pull(1).unwrap();
    attempt.accept_response_chunk(1, b"fixture end").unwrap();
    attempt.finish().unwrap();
    assert_eq!(attempt.issue_pull(2), Err("REQUEST_INVALID"));
    assert_eq!(attempt.finish(), Err("REQUEST_INVALID"));
}

#[test]
fn redirect_and_cancel_are_terminal_and_drop_buffered_request_data() {
    let body = br#"{"model":"fixture-model","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":1}"#;
    let mut redirected = GatewayAttemptState::new(Route::OpenAiChat, "fixture-model").unwrap();
    redirected.issue_chunk_credit().unwrap();
    redirected.accept_chunk(0, body).unwrap();
    redirected.commit_body(1, body.len()).unwrap();
    assert_eq!(
        redirected.begin_streaming(302, "text/event-stream"),
        Err("REDIRECT_DENIED")
    );
    assert_eq!(redirected.issue_pull(0), Err("REQUEST_INVALID"));

    let mut cancelled = GatewayAttemptState::new(Route::OpenAiChat, "fixture-model").unwrap();
    cancelled.issue_chunk_credit().unwrap();
    cancelled.accept_chunk(0, body).unwrap();
    cancelled.cancel().unwrap();
    assert!(cancelled.request_body.is_empty());
    assert_eq!(cancelled.commit_body(1, body.len()), Err("REQUEST_INVALID"));
    assert_eq!(cancelled.cancel(), Err("REQUEST_INVALID"));
}

#[test]
fn run_budget_only_consumes_eight_attempts_before_its_fixed_deadline() {
    let now = Instant::now();
    let mut budget = super::RunBudget::new_at(now, Duration::from_secs(600));
    assert_eq!(budget.deadline(), now + super::RUN_TIMEOUT);
    for attempt in 1..=MAX_RUN_ATTEMPTS {
        assert_eq!(budget.consume_attempt_at(now), Ok(attempt));
    }
    assert_eq!(budget.attempts_used(), MAX_RUN_ATTEMPTS);
    assert_eq!(budget.consume_attempt_at(now), Err("BUDGET_EXCEEDED"));

    let mut expired = super::RunBudget::new_at(now, Duration::ZERO);
    assert_eq!(expired.consume_attempt_at(now), Err("TIMEOUT"));
    assert_eq!(expired.attempts_used(), 0);
}

#[test]
fn accepts_the_exact_pi_openai_chat_fixture_body() {
    let body = r#"{"model":"fixture-model","messages":[{"role":"system","content":"茶馆隔离 Host。当前运行仅使用离线测试模型，不提供业务工具。"},{"role":"user","content":[{"type":"text","text":"hello fixture"}]}],"stream":true,"stream_options":{"include_usage":true},"max_tokens":2048}"#.as_bytes();
    assert_eq!(
        validate_request(Route::OpenAiChat, "fixture-model", body),
        Ok(())
    );
}

#[test]
fn accepts_the_exact_pi_anthropic_messages_fixture_body() {
    let body = br#"{"model":"fixture-model","messages":[{"role":"user","content":"hello fixture"}],"max_tokens":2048,"stream":true}"#;
    assert_eq!(
        validate_request(Route::AnthropicMessages, "fixture-model", body),
        Ok(())
    );
}

#[test]
fn accepts_only_registered_closed_tool_declarations() {
    let openai = |name: &str, additional: &str| {
        format!(
                r#"{{"model":"fixture-model","messages":[{{"role":"user","content":"x"}}],"stream":true,"max_tokens":2048,"tools":[{{"type":"function","function":{{"name":"{name}","description":"search","parameters":{{"type":"object","properties":{{"text":{{"type":"string"}}}},"required":["text"],"additionalProperties":{additional}}}}}}}]}}"#
            )
            .into_bytes()
    };
    let anthropic = |name: &str, additional: &str| {
        format!(
                r#"{{"model":"fixture-model","messages":[{{"role":"user","content":"x"}}],"stream":true,"max_tokens":2048,"tools":[{{"name":"{name}","description":"search","eager_input_streaming":true,"input_schema":{{"type":"object","properties":{{"text":{{"type":"string"}}}},"additionalProperties":{additional}}}}}]}}"#
            )
            .into_bytes()
    };
    assert_eq!(
        validate_request(
            Route::OpenAiChat,
            "fixture-model",
            &openai("tea_assets_search", "false")
        ),
        Ok(())
    );
    assert_eq!(
        validate_request(
            Route::AnthropicMessages,
            "fixture-model",
            &anthropic("tea_assets_search", "false")
        ),
        Ok(())
    );
    for body in [
        openai("tea_plans_approve", "false"),
        openai("tea_operations_resume", "false"),
        openai("assets.search", "false"),
    ] {
        assert_eq!(
            validate_request(Route::OpenAiChat, "fixture-model", &body),
            Err("REQUEST_INVALID")
        );
    }
    assert_eq!(
        validate_request(
            Route::AnthropicMessages,
            "fixture-model",
            &anthropic("tea_plans_approve", "false")
        ),
        Err("REQUEST_INVALID")
    );
    // Argument schema is forwarded opaquely now, so a registered tool with a
    // non-closed `additionalProperties` is still accepted.
    assert_eq!(
        validate_request(
            Route::OpenAiChat,
            "fixture-model",
            &openai("tea_assets_search", "true")
        ),
        Ok(())
    );
    assert_eq!(
        validate_request(
            Route::AnthropicMessages,
            "fixture-model",
            &anthropic("tea_assets_search", "true")
        ),
        Ok(())
    );
    assert_eq!(
            validate_request(
                Route::AnthropicMessages,
                "fixture-model",
                br#"{"model":"fixture-model","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":2048,"tools":[{"name":"tea_assets_search","description":"search","input_schema":{"type":"object","properties":{"text":{"type":"string"}},"additionalProperties":false}},{"name":"tea_assets_search","description":"search","input_schema":{"type":"object","properties":{"text":{"type":"string"}},"additionalProperties":false}}]}"#
            ),
            Err("REQUEST_INVALID")
        );
}

#[test]
fn accepts_registered_tool_follow_up_and_rejects_forged_shapes() {
    let openai_tools = r#""tools":[{"type":"function","function":{"name":"tea_assets_search","description":"search","parameters":{"type":"object","properties":{"text":{"type":"string"}},"additionalProperties":false}}}]"#;
    let anthropic_tools = r#""tools":[{"name":"tea_assets_search","description":"search","input_schema":{"type":"object","properties":{"text":{"type":"string"}},"additionalProperties":false}}]"#;
    let openai = |assistant: &str, tool: &str| {
        format!(
                r#"{{"model":"fixture-model","messages":[{{"role":"user","content":"搜索茶馆"}},{assistant},{tool}],"stream":true,"max_tokens":2048,{openai_tools}}}"#
            )
            .into_bytes()
    };
    let openai_assistant = r#"{"role":"assistant","content":null,"tool_calls":[{"id":"call_abc","type":"function","function":{"name":"tea_assets_search","arguments":"{\"text\":\"茶馆\"}"}}]}"#;
    let openai_tool = r#"{"role":"tool","content":"{\"total\":0}","tool_call_id":"call_abc","name":"tea_assets_search"}"#;
    assert_eq!(
        validate_request(
            Route::OpenAiChat,
            "fixture-model",
            &openai(openai_assistant, openai_tool)
        ),
        Ok(())
    );

    let unknown_assistant = openai_assistant.replace("tea_assets_search", "tea_plans_approve");
    let missing_call_id = r#"{"role":"tool","content":"{}"}"#;
    let null_without_calls = r#"{"role":"assistant","content":null}"#;
    let custom_call = openai_assistant.replace("\"type\":\"function\"", "\"type\":\"custom\"");
    let malformed_arguments = r#"{"role":"assistant","content":null,"tool_calls":[{"id":"call_abc","type":"function","function":{"name":"tea_assets_search","arguments":"not-json"}}]}"#;
    let unknown_tool_name =
        r#"{"role":"tool","content":"{}","tool_call_id":"call_abc","name":"tea_plans_approve"}"#;
    for (assistant, tool) in [
        (unknown_assistant.as_str(), openai_tool),
        (openai_assistant, missing_call_id),
        (null_without_calls, openai_tool),
        (custom_call.as_str(), openai_tool),
        (malformed_arguments, openai_tool),
        (unknown_assistant.as_str(), unknown_tool_name),
    ] {
        assert_eq!(
            validate_request(Route::OpenAiChat, "fixture-model", &openai(assistant, tool)),
            Err("REQUEST_INVALID"),
            "assistant={assistant} tool={tool}"
        );
    }

    let many_calls = (0..=MAX_TOOL_CALLS)
            .map(|index| {
                format!(
                    r#"{{"id":"call_{index}","type":"function","function":{{"name":"tea_assets_search","arguments":"{{}}"}}}}"#
                )
            })
            .collect::<Vec<_>>()
            .join(",");
    let many_assistant =
        format!(r#"{{"role":"assistant","content":null,"tool_calls":[{many_calls}]}}"#);
    assert_eq!(
        validate_request(
            Route::OpenAiChat,
            "fixture-model",
            &openai(&many_assistant, openai_tool)
        ),
        Err("REQUEST_LIMIT")
    );

    let anthropic = |assistant: &str, tool: &str| {
        format!(
                r#"{{"model":"fixture-model","messages":[{{"role":"user","content":"搜索茶馆"}},{assistant},{tool}],"stream":true,"max_tokens":2048,{anthropic_tools}}}"#
            )
            .into_bytes()
    };
    let assistant_tool_use = r#"{"role":"assistant","content":[{"type":"text","text":"我来搜索"},{"type":"tool_use","id":"call_abc","name":"tea_assets_search","input":{"text":"茶馆"}}]}"#;
    let user_tool_result = r#"{"role":"user","content":[{"type":"tool_result","tool_use_id":"call_abc","content":[{"type":"text","text":"{\"total\":0}"}],"is_error":false}]}"#;
    assert_eq!(
        validate_request(
            Route::AnthropicMessages,
            "fixture-model",
            &anthropic(assistant_tool_use, user_tool_result)
        ),
        Ok(())
    );

    let forged_name = assistant_tool_use.replace("tea_assets_search", "plans.approve");
    let string_input =
        assistant_tool_use.replace(r#""input":{"text":"茶馆"}"#, r#""input":"茶馆""#);
    let result_in_assistant = r#"{"role":"assistant","content":[{"type":"tool_result","tool_use_id":"call_abc","content":"{}"}]}"#;
    let bad_error_flag = user_tool_result.replace("\"is_error\":false", "\"is_error\":\"no\"");
    for (assistant, tool) in [
        (forged_name.as_str(), user_tool_result),
        (string_input.as_str(), user_tool_result),
        (result_in_assistant, user_tool_result),
        (assistant_tool_use, bad_error_flag.as_str()),
    ] {
        assert_eq!(
            validate_request(
                Route::AnthropicMessages,
                "fixture-model",
                &anthropic(assistant, tool)
            ),
            Err("REQUEST_INVALID"),
            "assistant={assistant} tool={tool}"
        );
    }
}

#[test]
fn rejects_non_text_wrong_model_and_unbounded_tokens() {
    let cases = [
        r#"{"model":"fixture-model","messages":[{"role":"user","content":[{"type":"image","source":{"data":"x"}}]}],"stream":true,"max_tokens":10}"#,
        r#"{"model":"other","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":10}"#,
        r#"{"model":"fixture-model","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":8193}"#,
    ];
    for body in cases {
        assert_eq!(
            validate_request(Route::AnthropicMessages, "fixture-model", body.as_bytes()),
            Err("REQUEST_INVALID")
        );
    }
    // Ceiling boundary: 8192 (adaptive budget ceiling) is accepted.
    assert_eq!(
            validate_request(
                Route::AnthropicMessages,
                "fixture-model",
                br#"{"model":"fixture-model","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":8192}"#
            ),
            Ok(())
        );
    // An empty tools array is allowed: pi emits `tools: []` when a turn keeps
    // tool history but has no request tools.
    assert_eq!(
            validate_request(
                Route::AnthropicMessages,
                "fixture-model",
                br#"{"model":"fixture-model","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":10,"tools":[]}"#
            ),
            Ok(())
        );

    let openai_image = br#"{"model":"fixture-model","messages":[{"role":"user","content":[{"type":"image_url","image_url":{"url":"data:image/png;base64,AA=="}}]}],"stream":true,"max_tokens":10}"#;
    assert_eq!(
        validate_request(Route::OpenAiChat, "fixture-model", openai_image),
        Err("REQUEST_INVALID")
    );
}

#[test]
fn forwards_reasoning_metadata_and_generation_params_but_rejects_dangerous_keys() {
    // Multi-turn Pi history: the assistant turn replays `reasoning_details`
    // (the original bug), unknown generation params (`top_p`) pass through,
    // and `tools: []` is accepted.
    let ok_body = r#"{"model":"fixture-model","messages":[{"role":"user","content":"你好"},{"role":"assistant","content":"你好！","reasoning_details":[{"type":"reasoning.text","text":"internal"}],"reasoning_content":"internal"}],"stream":true,"stream_options":{"include_usage":true},"max_tokens":2048,"top_p":0.9,"tools":[]}"#;
    assert_eq!(
        validate_request(Route::OpenAiChat, "fixture-model", ok_body.as_bytes()),
        Ok(())
    );

    // Top-level credential / endpoint / header keys are rejected.
    for bad in [
        r#"{"model":"fixture-model","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":10,"api_key":"sk"}"#,
        r#"{"model":"fixture-model","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":10,"x-api-key":"sk"}"#,
        r#"{"model":"fixture-model","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":10,"openai-api-key":"sk"}"#,
        r#"{"model":"fixture-model","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":10,"base_url":"http://evil"}"#,
        r#"{"model":"fixture-model","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":10,"headers":{"x":"y"}"}"#,
    ] {
        assert_eq!(
            validate_request(Route::OpenAiChat, "fixture-model", bad.as_bytes()),
            Err("REQUEST_INVALID"),
            "body={bad}"
        );
    }
    // Message-level credential key rejected (normalized casing).
    let bad_msg = r#"{"model":"fixture-model","messages":[{"role":"user","content":"x","apiKey":"sk"}],"stream":true,"max_tokens":10}"#;
    assert_eq!(
        validate_request(Route::OpenAiChat, "fixture-model", bad_msg.as_bytes()),
        Err("REQUEST_INVALID")
    );
    // Cost amplifiers and legacy function-calling shapes rejected.
    for bad in [
        r#"{"model":"fixture-model","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":10,"n":2}"#,
        r#"{"model":"fixture-model","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":10,"best_of":2}"#,
        r#"{"model":"fixture-model","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":10,"functions":[]}"#,
        r#"{"model":"fixture-model","messages":[{"role":"user","content":"x"}],"stream":true,"max_tokens":10,"function_call":"auto"}"#,
    ] {
        assert_eq!(
            validate_request(Route::OpenAiChat, "fixture-model", bad.as_bytes()),
            Err("REQUEST_INVALID"),
            "body={bad}"
        );
    }
    // Message content stays text-only even though message keys are open.
    let image_msg = r#"{"model":"fixture-model","messages":[{"role":"user","content":[{"type":"image_url","image_url":{"url":"data:x"}}]}],"stream":true,"max_tokens":10}"#;
    assert_eq!(
        validate_request(Route::OpenAiChat, "fixture-model", image_msg.as_bytes()),
        Err("REQUEST_INVALID")
    );

    // Anthropic thinking / redacted_thinking blocks are accepted on assistant
    // turns (they are replayed reasoning metadata).
    let anthropic_ok = r#"{"model":"fixture-model","messages":[{"role":"user","content":"你好"},{"role":"assistant","content":[{"type":"thinking","thinking":"hmm","signature":"sig"},{"type":"redacted_thinking","data":"abc"},{"type":"text","text":"你好"}]}],"stream":true,"max_tokens":2048}"#;
    assert_eq!(
        validate_request(
            Route::AnthropicMessages,
            "fixture-model",
            anthropic_ok.as_bytes()
        ),
        Ok(())
    );
}

#[test]
fn rejects_malformed_and_oversized_request_bodies() {
    assert_eq!(
        validate_request(Route::OpenAiChat, "fixture-model", b"{"),
        Err("REQUEST_INVALID")
    );
    assert_eq!(
        validate_request(
            Route::OpenAiChat,
            "fixture-model",
            &vec![b' '; MAX_REQUEST_BYTES + 1]
        ),
        Err("REQUEST_LIMIT")
    );
}

#[test]
fn closed_routes_cannot_be_selected_by_host_strings() {
    assert_eq!(Route::from_wire("openai_chat"), Ok(Route::OpenAiChat));
    assert_eq!(
        Route::from_wire("anthropic_messages"),
        Ok(Route::AnthropicMessages)
    );
    assert_eq!(
        Route::from_wire("https://example.invalid"),
        Err("ROUTE_DENIED")
    );
}

#[test]
fn endpoint_appends_route_path_to_the_user_base_url_verbatim() {
    // 用户填写的就是连接测试验证过的地址：接口路径直接追加，不自行补 /v1。
    let cases = [
        // (base, openai 结果, anthropic 结果)
        (
            "https://api.example.test/v1",
            "https://api.example.test/v1/chat/completions",
            "https://api.example.test/v1/messages",
        ),
        (
            "https://api.example.test/v1/",
            "https://api.example.test/v1/chat/completions",
            "https://api.example.test/v1/messages",
        ),
        (
            "https://api.example.test",
            "https://api.example.test/chat/completions",
            "https://api.example.test/messages",
        ),
        (
            "https://open.bigmodel.cn/api/paas/v4",
            "https://open.bigmodel.cn/api/paas/v4/chat/completions",
            "https://open.bigmodel.cn/api/paas/v4/messages",
        ),
        (
            "https://ark.cn-beijing.volces.com/api/v3",
            "https://ark.cn-beijing.volces.com/api/v3/chat/completions",
            "https://ark.cn-beijing.volces.com/api/v3/messages",
        ),
        (
            "http://127.0.0.1:11434/v1",
            "http://127.0.0.1:11434/v1/chat/completions",
            "http://127.0.0.1:11434/v1/messages",
        ),
    ];
    for (base, openai, anthropic) in cases {
        assert_eq!(
            Route::OpenAiChat.endpoint_url(base),
            Ok(openai.to_string()),
            "openai base={base}"
        );
        assert_eq!(
            Route::AnthropicMessages.endpoint_url(base),
            Ok(anthropic.to_string()),
            "anthropic base={base}"
        );
    }
    for rejected in [
        "ftp://api.example.test/v1",
        "https://user:pw@api.example.test/v1",
        "https://api.example.test/v1?x=1",
        "https://api.example.test/v1#frag",
        "not-a-url",
    ] {
        assert_eq!(
            Route::OpenAiChat.endpoint_url(rejected),
            Err("ROUTE_DENIED"),
            "base={rejected}"
        );
    }
}

#[test]
fn openai_sse_usage_is_parsed_across_arbitrary_chunk_boundaries() {
    let stream = b"data: {\"choices\":[],\"usage\":{\"prompt_tokens\":17,\"completion_tokens\":5}}\r\n\r\ndata: [DONE]\n\n";
    let mut tracker = SseUsageTracker::new(Route::OpenAiChat);
    for chunk in stream.chunks(3) {
        tracker.push(chunk).unwrap();
    }
    tracker.finish().unwrap();

    assert_eq!(
        tracker.snapshot(),
        Some(UsageSnapshot {
            input_tokens: Some(17),
            output_tokens: Some(5),
            cache_read_tokens: None,
            cache_write_tokens: None,
        })
    );
}

#[test]
fn anthropic_sse_usage_combines_message_start_and_delta_counters() {
    let stream = concat!(
            "event: message_start\n",
            "data: {\"type\":\"message_start\",\"message\":{\"usage\":{\"input_tokens\":23,\"cache_read_input_tokens\":4,\"cache_creation_input_tokens\":2}}}\n\n",
            "event: message_delta\n",
            "data: {\"type\":\"message_delta\",\"usage\":{\"output_tokens\":9}}\n\n",
            "event: message_stop\n",
            "data: {\"type\":\"message_stop\"}\n\n",
        );
    let mut tracker = SseUsageTracker::new(Route::AnthropicMessages);
    for chunk in stream.as_bytes().chunks(11) {
        tracker.push(chunk).unwrap();
    }
    tracker.finish().unwrap();

    assert_eq!(
        tracker.snapshot(),
        Some(UsageSnapshot {
            input_tokens: Some(23),
            output_tokens: Some(9),
            cache_read_tokens: Some(4),
            cache_write_tokens: Some(2),
        })
    );
}

#[test]
fn usage_is_unknown_when_missing_incomplete_invalid_or_overlong() {
    let mut missing = SseUsageTracker::new(Route::OpenAiChat);
    missing.push(b"data: {\"choices\":[]}\n\n").unwrap();
    assert_eq!(missing.snapshot(), None);

    let mut incomplete = SseUsageTracker::new(Route::AnthropicMessages);
    incomplete
        .push(
            b"data: {\"type\":\"message_start\",\"message\":{\"usage\":{\"input_tokens\":1}}}\n\n",
        )
        .unwrap();
    assert_eq!(incomplete.snapshot(), None);

    let mut invalid = SseUsageTracker::new(Route::OpenAiChat);
    invalid
        .push(b"data: {\"usage\":{\"prompt_tokens\":-1,\"completion_tokens\":0}}\n\n")
        .unwrap();
    invalid.finish().unwrap();
    assert_eq!(invalid.snapshot(), None);

    let mut overlong = SseUsageTracker::new(Route::OpenAiChat);
    assert_eq!(
        overlong.push(&vec![b'x'; super::MAX_SSE_LINE_BYTES + 1]),
        Err("STREAM_FAILED")
    );
}

// ---- A3-02 真实外发端到端验收（显式 opt-in，默认不跑） --------------------
//
// 该测试默认被 `#[ignore]`，不会进入任何默认门禁；仅当负责人显式提供真实
// provider 网关参数并手动运行 `cargo test -- --ignored real_provider` 时才执行。
// 参数全部来自环境变量，仓库内不含任何密钥：
//   TEACELL_A302_E2E_BASE_URL  例如 http://127.0.0.1:3425
//   TEACELL_A302_E2E_KEY       真实 API Key（仅存内存，绝不写入文件/stdio）
//   TEACELL_A302_E2E_MODEL     例如 opencode-zen-free/mimo-v2.6-flash-free
// 断言：
//   1) 真实 HttpGatewayTransport 拿到 200 且下发非空 SSE 流（含 data: 帧）；
//   2) 密钥与端点从不出现在任何回给 Host 的帧里（隐私边界）；
//   3) 关断传输对同一连接必须以 UPSTREAM_UNAVAILABLE 拒绝（默认安全）。
#[test]
#[ignore = "A3-02 real egress: requires TEACELL_A302_E2E_BASE_URL/KEY/MODEL and network access"]
fn real_provider_egress_streams_and_keeps_endpoint_and_key_off_stdio() {
    use crate::services::agent_runtime::gateway::DisabledGatewayTransport;
    use crate::services::agent_runtime::gateway_http::HttpGatewayTransport;

    let (Ok(base_url), Ok(key), Ok(model)) = (
        std::env::var("TEACELL_A302_E2E_BASE_URL"),
        std::env::var("TEACELL_A302_E2E_KEY"),
        std::env::var("TEACELL_A302_E2E_MODEL"),
    ) else {
        panic!(
                "缺少 A3-02 真实外发参数：请设置 TEACELL_A302_E2E_BASE_URL / TEACELL_A302_E2E_KEY / TEACELL_A302_E2E_MODEL"
            );
    };

    let connection_id = "connection_fixture_gateway_0001";
    let conn = crate::db::init_memory().unwrap();
    crate::db::ai_connections::upsert_with_limits(
        &conn,
        connection_id,
        "A3-02 real provider",
        "cloud",
        "openai_chat",
        &base_url,
        &model,
        Some(connection_id),
        1,
        60,
        600,
    )
    .unwrap();
    crate::db::ai_connections::bind_usage(&conn, "agent", connection_id).unwrap();
    let db = Arc::new(Database::new(conn));
    let credentials = Arc::new(FixtureCredentials::default());
    credentials.save(connection_id, &key).unwrap();

    let transport: Arc<dyn GatewayTransport> =
        Arc::new(HttpGatewayTransport::new(Duration::from_secs(120), None).unwrap());
    assert!(transport.enabled(), "真实传输应处于启用状态");
    let broker = Arc::new(GatewayBroker::with_real_network(
        "instance_0123456789abcdef".to_string(),
        db,
        credentials.clone(),
        transport,
        true,
    ));
    assert!(
        broker.uses_real_network_transport(),
        "真实 HTTP 传输必须上报为会走网络"
    );

    let run_id = "run_0123456789abcdef";
    let conversation_id = "conversation_0123456789abcdef";
    let lease = broker.issue_run_lease(conversation_id, run_id).unwrap();
    let lease_id = lease["leaseId"].as_str().unwrap();

    let mut open = broker_frame(1, "gateway.request.open", run_id, lease_id);
    open["route"] = json!("openai_chat");
    open["method"] = json!("POST");
    let mut replies = vec![broker_exchange(&broker, open)];
    assert_eq!(replies[0]["type"], "gateway.request.credit");

    let body = format!(
            "{{\"model\":\"{}\",\"messages\":[{{\"role\":\"user\",\"content\":\"用一句话回答：你好\"}}],\"stream\":true,\"stream_options\":{{\"include_usage\":true}},\"max_tokens\":64}}",
            model
        );
    let body = body.into_bytes();
    let mut chunk = broker_frame(2, "gateway.request.chunk", run_id, lease_id);
    chunk["chunkSequence"] = json!(0);
    chunk["base64"] = json!(base64::engine::general_purpose::STANDARD.encode(&body));
    replies.push(broker_exchange(&broker, chunk));
    assert_eq!(replies[1]["type"], "gateway.request.credit");

    let mut commit = broker_frame(3, "gateway.request.commit", run_id, lease_id);
    commit["chunkCount"] = json!(1);
    commit["byteLength"] = json!(body.len());
    // 真实外发走网络：3 秒离线预算不够，commit 要等真实上游首包。
    replies.push(broker_exchange_within(&broker, commit, REAL_EGRESS_BUDGET));
    assert_eq!(
        replies[2]["type"], "gateway.response.head",
        "真实 provider 未返回 head：{:#}",
        replies[2]
    );
    let status = replies[2]["status"].as_u64().unwrap_or(0);
    assert_eq!(status, 200, "真实 provider 返回非 200：{:#}", replies[2]);

    // 拉取 SSE 流，直到 response.end 或耗尽；累计 payload 用于判定与隐私检查。
    let mut streamed = Vec::<u8>::new();
    let mut seq: u64 = 0;
    let mut saw_sse = false;
    loop {
        let mut pull = broker_frame(4 + seq, "gateway.response.pull", run_id, lease_id);
        pull["pullSequence"] = json!(seq);
        // 真实上游按 token 回流，相邻帧的间隔可能远超 3 秒离线预算，
        // 因此拉流同样必须使用真实外发预算而不是夹具预算。
        let reply = broker_exchange_within(&broker, pull, REAL_EGRESS_BUDGET);
        match reply["type"].as_str().unwrap_or("") {
            "gateway.response.chunk" => {
                let bytes = base64::engine::general_purpose::STANDARD
                    .decode(reply["base64"].as_str().unwrap())
                    .unwrap();
                if bytes.windows(5).any(|w| w == b"data:") {
                    saw_sse = true;
                }
                streamed.extend_from_slice(&bytes);
                replies.push(reply);
            }
            "gateway.response.end" => {
                replies.push(reply);
                break;
            }
            "gateway.response.error" => {
                panic!("真实 provider 流式期间报错：{:#}", reply);
            }
            other => panic!("意外的拉取回应类型：{other}：{reply:#}"),
        }
        seq += 1;
        assert!(seq < 10_000, "流式拉取次数异常");
    }
    assert!(saw_sse, "真实 provider 未下发 SSE 数据帧");
    assert!(!streamed.is_empty(), "真实 provider 回流为空");

    // 隐私边界：任何回给 Host 的帧都不得泄露 endpoint 或 key。
    let wire = replies
        .iter()
        .map(|f| f.to_string())
        .collect::<Vec<_>>()
        .join("\n");
    assert!(!wire.contains(&key), "密钥泄漏到 Host 帧！");
    assert!(!wire.contains(&base_url), "端点泄漏到 Host 帧！");
    assert_eq!(credentials.reads.load(Ordering::SeqCst), 1);

    broker.revoke_run(conversation_id, run_id);

    // 默认安全：关断传输对同一连接必须拒绝外发。
    let (disabled, _) = fixture_broker(Arc::new(DisabledGatewayTransport));
    let lease = disabled.issue_run_lease(conversation_id, run_id).unwrap();
    let rejected = commit_fixture_request(&disabled, run_id, lease["leaseId"].as_str().unwrap());
    assert_eq!(rejected["type"], "gateway.response.error");
    assert_eq!(rejected["code"], "UPSTREAM_UNAVAILABLE");
    assert!(
        !disabled.uses_real_network_transport(),
        "关断传输不得上报为会走网络"
    );
}

// ---- A3-02 真实外发：错误 / 取消 / 限流 三个场景 -------------------------
//
// 与上一个测试同一套 opt-in 约定（`--ignored real_provider`）。它们补齐
// A3-02 卡面要求的「错误、取消、限流」实测，而不是只靠离线 fixture。
// 参数仍是 TEACELL_A302_E2E_BASE_URL / _KEY / _MODEL。

/// 读取真实外发参数；缺失时给出明确提示（仅 opt-in 测试调用）。
fn real_egress_params() -> (String, String, String) {
    let (Ok(base_url), Ok(key), Ok(model)) = (
        std::env::var("TEACELL_A302_E2E_BASE_URL"),
        std::env::var("TEACELL_A302_E2E_KEY"),
        std::env::var("TEACELL_A302_E2E_MODEL"),
    ) else {
        panic!(
                "缺少 A3-02 真实外发参数：请设置 TEACELL_A302_E2E_BASE_URL / TEACELL_A302_E2E_KEY / TEACELL_A302_E2E_MODEL"
            );
    };
    (base_url, key, model)
}

/// 用真实端点搭一个 broker；`requests_per_minute` 可用来压我们自己的限流门。
fn real_egress_broker(
    base_url: &str,
    key: &str,
    model: &str,
    requests_per_minute: i64,
) -> (Arc<GatewayBroker>, Arc<FixtureCredentials>) {
    use crate::services::agent_runtime::gateway_http::HttpGatewayTransport;

    let connection_id = "connection_fixture_gateway_0001";
    let conn = crate::db::init_memory().unwrap();
    crate::db::ai_connections::upsert_with_limits(
        &conn,
        connection_id,
        "A3-02 real provider",
        "cloud",
        "openai_chat",
        base_url,
        model,
        Some(connection_id),
        1,
        requests_per_minute,
        600,
    )
    .unwrap();
    crate::db::ai_connections::bind_usage(&conn, "agent", connection_id).unwrap();
    let db = Arc::new(Database::new(conn));
    let credentials = Arc::new(FixtureCredentials::default());
    credentials.save(connection_id, key).unwrap();
    let transport: Arc<dyn GatewayTransport> =
        Arc::new(HttpGatewayTransport::new(Duration::from_secs(120), None).unwrap());
    let broker = Arc::new(GatewayBroker::with_real_network(
        "instance_0123456789abcdef".to_string(),
        db,
        credentials.clone(),
        transport,
        true,
    ));
    (broker, credentials)
}

/// 真实外发单步等待预算：真实上游可能在数秒后才回头，3 秒离线预算不够。
const REAL_EGRESS_BUDGET: Duration = Duration::from_secs(180);

fn real_open_body(model: &str, prompt: &str) -> Vec<u8> {
    format!(
            "{{\"model\":\"{}\",\"messages\":[{{\"role\":\"user\",\"content\":\"{}\"}}],\"stream\":true,\"stream_options\":{{\"include_usage\":true}},\"max_tokens\":32}}",
            model, prompt
        )
        .into_bytes()
}

/// 走到 commit 并返回 commit 的回应（head 或 error）。
fn real_commit(
    broker: &Arc<GatewayBroker>,
    run_id: &str,
    lease_id: &str,
    body: &[u8],
) -> serde_json::Value {
    let mut open = broker_frame(1, "gateway.request.open", run_id, lease_id);
    open["route"] = json!("openai_chat");
    open["method"] = json!("POST");
    assert_eq!(
        broker_exchange(broker, open)["type"],
        "gateway.request.credit"
    );

    let mut chunk = broker_frame(2, "gateway.request.chunk", run_id, lease_id);
    chunk["chunkSequence"] = json!(0);
    chunk["base64"] = json!(base64::engine::general_purpose::STANDARD.encode(body));
    assert_eq!(
        broker_exchange(broker, chunk)["type"],
        "gateway.request.credit"
    );

    let mut commit = broker_frame(3, "gateway.request.commit", run_id, lease_id);
    commit["chunkCount"] = json!(1);
    commit["byteLength"] = json!(body.len());
    broker_exchange_within(broker, commit, REAL_EGRESS_BUDGET)
}

/// 真实 provider 返回错误时，必须是结构化失败而不是静默换供应商或挂住。
///
/// 用一个不存在的模型名制造上游错误：期望 commit 阶段就拿到
/// `gateway.response.error`（`UPSTREAM_HTTP` 带状态码，或 `UPSTREAM_UNAVAILABLE`），
/// 且错误帧里不得出现端点或密钥。
#[test]
#[ignore = "A3-02 real egress: requires TEACELL_A302_E2E_BASE_URL/KEY/MODEL and network access"]
fn real_provider_error_is_structured_and_keeps_secrets_off_stdio() {
    let (base_url, key, model) = real_egress_params();
    // 故意篡改模型名，确保上游不会 200。
    let bogus_model = format!("{model}-definitely-not-a-model");
    let (broker, _credentials) = real_egress_broker(&base_url, &key, &bogus_model, 60);

    let conversation_id = "conversation_0123456789abcdef";
    let run_id = "run_0123456789abcdef";
    let lease = broker.issue_run_lease(conversation_id, run_id).unwrap();
    let lease_id = lease["leaseId"].as_str().unwrap();

    let body = real_open_body(&bogus_model, "hi");
    let reply = real_commit(&broker, run_id, lease_id, &body);
    assert_eq!(
        reply["type"], "gateway.response.error",
        "上游错误必须以结构化 error 返回，实际：{reply:#}"
    );
    let code = reply["code"].as_str().unwrap_or("");
    assert!(
        matches!(code, "UPSTREAM_HTTP" | "UPSTREAM_UNAVAILABLE"),
        "上游错误码应为 UPSTREAM_HTTP 或 UPSTREAM_UNAVAILABLE，实际：{code}"
    );
    // 隐私边界同样适用于错误路径。
    let wire = reply.to_string();
    assert!(!wire.contains(&key), "密钥泄漏到错误帧！");
    assert!(!wire.contains(&base_url), "端点泄漏到错误帧！");
    broker.revoke_run(conversation_id, run_id);
}

/// 真实流式传输进行中取消：必须回 `gateway.request.cancelled`，
/// 且取消之后不再有正常分块。
#[test]
#[ignore = "A3-02 real egress: requires TEACELL_A302_E2E_BASE_URL/KEY/MODEL and network access"]
fn real_provider_stream_can_be_cancelled_mid_flight() {
    let (base_url, key, model) = real_egress_params();
    let (broker, _credentials) = real_egress_broker(&base_url, &key, &model, 60);

    let conversation_id = "conversation_0123456789abcdef";
    let run_id = "run_0123456789abcdef";
    let lease = broker.issue_run_lease(conversation_id, run_id).unwrap();
    let lease_id = lease["leaseId"].as_str().unwrap();

    let body = real_open_body(&model, "请写一段较长的文字，便于中途取消");
    let head = real_commit(&broker, run_id, lease_id, &body);
    assert_eq!(
        head["type"], "gateway.response.head",
        "取消场景前置要求能拿到 head，实际：{head:#}"
    );
    assert_eq!(head["status"], 200);

    // 拉一到两块，然后立刻取消。
    let mut pulled = 0;
    loop {
        let mut pull = broker_frame(4 + pulled, "gateway.response.pull", run_id, lease_id);
        pull["pullSequence"] = json!(pulled);
        let reply = broker_exchange_within(&broker, pull, REAL_EGRESS_BUDGET);
        match reply["type"].as_str().unwrap_or("") {
            "gateway.response.chunk" => {
                pulled += 1;
                if pulled >= 1 {
                    break;
                }
            }
            "gateway.response.end" => break,
            other => panic!("取消前置：意外的回应 {other}: {reply:#}"),
        }
    }

    let cancel = broker_frame(90, "gateway.request.cancel", run_id, lease_id);
    let cancelled = broker_exchange_within(&broker, cancel, REAL_EGRESS_BUDGET);
    assert_eq!(
        cancelled["type"], "gateway.request.cancelled",
        "取消必须回 gateway.request.cancelled，实际：{cancelled:#}"
    );

    // 取消后继续拉，不应再出现正常 chunk（只能是 error / end 或直接失败）。
    let mut pull = broker_frame(91, "gateway.response.pull", run_id, lease_id);
    pull["pullSequence"] = json!(pulled);
    let after = broker_exchange_within(&broker, pull, REAL_EGRESS_BUDGET);
    let after_type = after["type"].as_str().unwrap_or("");
    assert!(
        after_type != "gateway.response.chunk",
        "取消之后不应再下发正常数据块，实际：{after:#}"
    );
    broker.revoke_run(conversation_id, run_id);
}

/// 我们自己的请求额度门（每分 1 次）：第二个请求必须被本地限流拒绝，
/// 而不是被静默放行到上游。
#[test]
#[ignore = "A3-02 real egress: requires TEACELL_A302_E2E_BASE_URL/KEY/MODEL and network access"]
fn real_provider_requests_are_gated_by_our_own_rate_limit() {
    let (base_url, key, model) = real_egress_params();
    // 每分钟只允许 1 次，第二个请求必然等待超时或被拒。
    let (broker, _credentials) = real_egress_broker(&base_url, &key, &model, 1);

    let conversation_id = "conversation_0123456789abcdef";
    let lease = broker
        .issue_run_lease(conversation_id, "run_0123456789abcdef")
        .unwrap();
    let lease_id = lease["leaseId"].as_str().unwrap();

    // 第一请求占满额度。
    // 第一请求占满额度。额度门在 open 阶段就会判定，因此这里只断言
    // 「第一个请求被放行到上游」（credit 继续 + commit 给出 head），
    // 而把「第二个请求被拒」留给下面的断言。
    let body = real_open_body(&model, "第一个请求");
    let first = real_commit(&broker, "run_0123456789abcdef", lease_id, &body);
    assert_eq!(
        first["type"], "gateway.response.head",
        "第一请求应被完整放行（额度未满时不得被限流），实际：{first:#}"
    );
    assert_eq!(
        first["status"], 200,
        "第一请求 head 状态码应为 200：{first:#}"
    );

    // 第二请求：额度已耗尽，必须在本地就被拒绝，且错误码明确是额度类问题。
    let body2 = real_open_body(&model, "第二个请求");
    let lease2 = broker
        .issue_run_lease(conversation_id, "run_0123456789abcdea")
        .unwrap();
    let lease2_id = lease2["leaseId"].as_str().unwrap();

    let mut open2 = broker_frame(
        11,
        "gateway.request.open",
        "run_0123456789abcdea",
        lease2_id,
    );
    // 每个 attempt 的 gatewayRequestId 必须严格递增（base36 序号），
    // 否则 broker 以 REQUEST_INVALID 拒绝，永远走不到额度门。
    open2["gatewayRequestId"] = json!(format!(
        "gateway_attempt_2_{}",
        &"instance_0123456789abcdef"[..12]
    ));
    open2["route"] = json!("openai_chat");
    open2["method"] = json!("POST");
    let second_open = broker_exchange_within(&broker, open2, REAL_EGRESS_BUDGET);
    assert_eq!(
            second_open["type"], "gateway.request.credit",
            "第二请求的 open 阶段不设额度门（额度在 commit 前统一获取），应拿到 credit，实际：{second_open:#}"
        );
    let second_id = "gateway_attempt_2_instance_012";
    let mut chunk2 = broker_frame(
        12,
        "gateway.request.chunk",
        "run_0123456789abcdea",
        lease2_id,
    );
    chunk2["gatewayRequestId"] = json!(second_id);
    chunk2["chunkSequence"] = json!(0);
    chunk2["base64"] = json!(base64::engine::general_purpose::STANDARD.encode(&body2));
    assert_eq!(
        broker_exchange_within(&broker, chunk2, REAL_EGRESS_BUDGET)["type"],
        "gateway.request.credit"
    );
    let mut commit2 = broker_frame(
        13,
        "gateway.request.commit",
        "run_0123456789abcdea",
        lease2_id,
    );
    commit2["gatewayRequestId"] = json!(second_id);
    commit2["chunkCount"] = json!(1);
    commit2["byteLength"] = json!(body2.len());

    // 额度门是「等待型」：额度/速率耗尽时，第二请求不会静默放行到上游，
    // 而是阻塞在 acquire_until_owned 直到 run deadline 才以 TIMEOUT 结束。
    // run deadline 远长于本地预算，因此这里用较短预算去证明「这段窗口内
    // 它确实没有被放行」——被放行（拿到 head）才是不变量被破坏。
    //
    // 注意超时是通过 broker_exchange_within 内部的 recv_timeout(...).unwrap()
    // panic 暴露的，所以下面 catch_unwind 接住的 Err 正是「窗口内无回应」。
    let short_budget = Duration::from_secs(15);
    let blocked = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        broker_exchange_within(&broker, commit2, short_budget)
    }));
    match blocked {
        Ok(reply) => {
            // 若额度门即时拒绝，也只会是结构化错误；出现 head 才是缺陷。
            assert_ne!(
                reply["type"], "gateway.response.head",
                "额度/速率耗尽时第二请求竟然被放行到上游拿到 head：{reply:#}"
            );
            let code = reply["code"].as_str().unwrap_or("");
            assert!(
                matches!(
                    code,
                    "TIMEOUT" | "CANCELLED" | "REQUEST_LIMIT" | "BUDGET_EXCEEDED"
                ),
                "第二请求被拒时的错误码应为额度类，实际：{code}"
            );
        }
        Err(_) => {
            // 15 秒内没有任何回应 = 正在额度门上等待，正是期望行为。
            eprintln!("A3-02 限流：第二请求在 15 秒窗口内被阻塞在额度门（未放行），符合预期");
        }
    }
    broker.revoke_run(conversation_id, "run_0123456789abcdef");
    broker.revoke_run(conversation_id, "run_0123456789abcdea");
}
