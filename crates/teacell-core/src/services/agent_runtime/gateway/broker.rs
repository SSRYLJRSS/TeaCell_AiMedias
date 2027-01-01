use super::*;

pub type GatewayReplySink = Arc<dyn Fn(Value) + Send + Sync + 'static>;

/// Rust-only request passed to the selected transport. It is never serialized
/// or sent to the Agent Host; in particular, `authorization` stays in Rust.
pub struct GatewayUpstreamRequest {
    pub route: Route,
    pub endpoint: String,
    pub model: String,
    pub body: Vec<u8>,
    pub authorization: Option<String>,
    pub anthropic_version: Option<&'static str>,
    /// Shared with the active attempt. Transports may poll it while opening
    /// headers or waiting for the next response chunk.
    pub cancelled: Arc<AtomicBool>,
}

pub struct GatewayTransportResponse {
    pub status: u16,
    pub content_type: String,
    pub body: Box<dyn Read + Send>,
    /// Must be idempotent and interrupt a blocked `body.read`, allowing
    /// cancellation and lease revocation to release the response promptly.
    pub cancel: GatewayCancelHook,
}

pub type GatewayCancelHook = Arc<dyn Fn() + Send + Sync + 'static>;

/// The A3-02 transport seam. Production installs `SwitchableGatewayTransport`
/// (real HTTP, proxy-only user configuration) without any user-visible on/off
/// switch; `DisabledGatewayTransport` stays as the explicit fail-closed seam so a
/// test or a future degraded wiring can prove "no egress" instead of assuming it.
pub trait GatewayTransport: Send + Sync + 'static {
    fn enabled(&self) -> bool {
        true
    }

    fn open(
        &self,
        request: GatewayUpstreamRequest,
    ) -> Result<GatewayTransportResponse, &'static str>;
}

pub struct DisabledGatewayTransport;

impl GatewayTransport for DisabledGatewayTransport {
    fn enabled(&self) -> bool {
        false
    }

    fn open(
        &self,
        _request: GatewayUpstreamRequest,
    ) -> Result<GatewayTransportResponse, &'static str> {
        Err("UPSTREAM_UNAVAILABLE")
    }
}

#[derive(Clone)]
struct GatewayRequestIdentity {
    conversation_id: String,
    run_id: String,
    lease_id: String,
    gateway_request_id: String,
}

pub(super) struct GatewayActiveAttempt {
    identity: GatewayRequestIdentity,
    route: Route,
    state: Mutex<GatewayAttemptState>,
    response: Mutex<Option<Box<dyn Read + Send>>>,
    cancel_hook: Mutex<Option<GatewayCancelHook>>,
    usage: Mutex<SseUsageTracker>,
    permit: Mutex<Option<OwnedRequestPermit>>,
    pub(super) cancelled: Arc<AtomicBool>,
}

#[derive(Default)]
pub(super) struct GatewayBrokerState {
    pub(super) leases: HashMap<String, Arc<Mutex<AgentGatewayLease>>>,
    pub(super) attempts: HashMap<String, Arc<GatewayActiveAttempt>>,
    pub(super) last_host_request_sequence: u64,
    pub(super) last_gateway_request_sequence: u64,
}

/// Bridges only the fixed A3-02 frames. The broker owns leases, checks the
/// current Agent binding before committing and while streaming, and never puts
/// the credential or endpoint on stdio.
pub struct GatewayBroker {
    pub(super) instance_id: String,
    pub(super) db: Arc<Database>,
    pub(super) credential_backend: Arc<dyn CredentialBackend>,
    pub(super) transport: Arc<dyn GatewayTransport>,
    /// 该传输是否会真的打开网络连接。由构造方显式声明，默认 false（测试替身、
    /// 关断传输都属于这一类），只有生产真实 HTTP 传输才允许置 true。
    pub(super) real_network: bool,
    /// 迁仓/恢复期间的总仓维护门（A4-05）。Host 的写能力必须与 GUI、MCP 一样被它挡住：
    /// 只挡外部 MCP 客户端等于留下「Pi 可以在总仓搬家中途写入」的洞。
    pub(super) maintenance: Option<Arc<crate::services::library_migration::LibraryMaintenanceGate>>,
    pub(super) state: Mutex<GatewayBrokerState>,
}

impl GatewayBroker {
    pub fn new(
        instance_id: String,
        db: Arc<Database>,
        credential_backend: Arc<dyn CredentialBackend>,
        transport: Arc<dyn GatewayTransport>,
    ) -> Self {
        Self::with_real_network(instance_id, db, credential_backend, transport, false)
    }

    /// 显式声明「该传输会真的走网络」，用于准确上报模型外发状态。
    pub fn with_real_network(
        instance_id: String,
        db: Arc<Database>,
        credential_backend: Arc<dyn CredentialBackend>,
        transport: Arc<dyn GatewayTransport>,
        real_network: bool,
    ) -> Self {
        Self {
            instance_id,
            db,
            credential_backend,
            transport,
            real_network,
            maintenance: None,
            state: Mutex::new(GatewayBrokerState::default()),
        }
    }

    /// 接线总仓维护门。构造后链式调用，避免为了一个可选依赖改动所有既有构造点。
    pub fn with_maintenance(
        mut self,
        maintenance: Option<Arc<crate::services::library_migration::LibraryMaintenanceGate>>,
    ) -> Self {
        self.maintenance = maintenance;
        self
    }

    /// Host 能力执行时使用的维护门；未接线时为空，视为未维护。
    pub fn maintenance(
        &self,
    ) -> Option<&Arc<crate::services::library_migration::LibraryMaintenanceGate>> {
        self.maintenance.as_ref()
    }

    pub fn database(&self) -> &Arc<Database> {
        &self.db
    }

    /// 当前注入的传输是否会真的走网络（A3-02）。
    ///
    /// 注意这里**不能**用 `GatewayTransport::enabled()` 代替：那个语义是「这条传输
    /// 能否承载一次尝试」，本地测试替身同样返回 true，却全程不开 socket。若拿它上报
    /// “模型外发已开启”，会把进程内 Mock 误报成联网。
    ///
    /// 目前只有生产传输选择（`select_production_transport`）会构造真实 HTTP 传输，
    /// 因此这里按「是否已启用真实传输」判断，并叠加传输自身的可用性。
    pub fn uses_real_network_transport(&self) -> bool {
        self.real_network && self.transport.enabled()
    }

    pub fn register_lease(&self, lease: AgentGatewayLease) -> Result<(), &'static str> {
        if lease.host_instance_id != self.instance_id {
            return Err("LEASE_REVOKED");
        }
        let mut state = self.state.lock().map_err(|_| "LEASE_REVOKED")?;
        if state.leases.contains_key(&lease.lease_id) {
            return Err("LEASE_REVOKED");
        }
        state
            .leases
            .insert(lease.lease_id.clone(), Arc::new(Mutex::new(lease)));
        Ok(())
    }

    /// 发送前的廉价检查：网络出口就绪 → 服务绑定 → 云服务密钥存在性。
    ///
    /// 没有「允许联网」这道用户开关：配置好服务就能直接对话。唯一的前置是
    /// 传输本身可承载请求——测试替身恒为就绪，`DisabledGatewayTransport`
    /// 表示当前平台/安装包没有网络出口，仍以失败关闭，绝不明文外发。
    ///
    /// 只读设置与连接元数据，不签发租约、不排队、不发请求，因此失败时界面
    /// 能拿到可操作的错误码，而不是等一次“回答失败”。任何一项不满足都不外发。
    pub fn preflight(&self) -> AppResult<()> {
        if !self.transport.enabled() {
            return Err(AppError::agent_model_network_disabled(
                "Agent 网络出口没有就绪：当前平台或安装包不含 Agent 运行资源，请确认支持范围后重试。",
            ));
        }
        let connection = credentials::resolve_agent_model_connection_metadata(&self.db, None)?;
        if connection.deployment == "cloud" {
            // 走注入的 CredentialBackend（与真正发送时同一后端），测试替身因此
            // 不会被这一步挡下；读到的密钥立即丢弃，不落日志。
            let resolved = credentials::resolve_agent_model_connection_with_credential(
                &self.db,
                self.credential_backend.as_ref(),
                None,
            )?;
            if resolved
                .credential()
                .is_none_or(|secret| secret.trim().is_empty())
            {
                return Err(AppError::agent_credential_missing(format!(
                    "Agent 绑定的云服务「{}」还没有保存密钥，请在 AI 服务里补充后重试。",
                    connection.name
                )));
            }
        }
        Ok(())
    }

    pub fn issue_run_lease(
        &self,
        conversation_id: &str,
        run_id: &str,
    ) -> crate::error::AppResult<Value> {
        self.issue_run_lease_with_thinking(conversation_id, run_id, None)
    }

    /// Issue a lease carrying an optional thinking level. The level is only
    /// forwarded when the resolved connection declares reasoning support; an
    /// unknown/blank level is silently dropped (treated as "off").
    pub fn issue_run_lease_with_thinking(
        &self,
        conversation_id: &str,
        run_id: &str,
        thinking_level: Option<&str>,
    ) -> crate::error::AppResult<Value> {
        let connection = credentials::resolve_agent_model_connection_metadata(&self.db, None)?;
        let mut lease =
            AgentGatewayLease::issue(&self.instance_id, conversation_id, run_id, &connection)
                .map_err(|_| {
                    crate::error::AppError::conflict("Agent 服务无法为本次回答签发模型租约")
                })?;
        lease.thinking_level = normalized_thinking_level(thinking_level);
        let payload = lease.wire_payload();
        self.register_lease(lease)
            .map_err(|_| crate::error::AppError::conflict("Agent 模型租约当前不可用"))?;
        Ok(payload)
    }

    pub fn revoke_run(&self, conversation_id: &str, run_id: &str) {
        let (leases, attempts) = self.remove_matching(|identity| {
            identity.conversation_id == conversation_id && identity.run_id == run_id
        });
        for attempt in attempts {
            cancel_active_attempt(&attempt);
        }
        drop(leases);
    }

    pub fn revoke_conversation(&self, conversation_id: &str) {
        let (leases, attempts) =
            self.remove_matching(|identity| identity.conversation_id == conversation_id);
        for attempt in attempts {
            cancel_active_attempt(&attempt);
        }
        drop(leases);
    }

    pub fn revoke_all(&self) {
        let (leases, attempts) = self.remove_matching(|_| true);
        for attempt in attempts {
            cancel_active_attempt(&attempt);
        }
        drop(leases);
    }

    #[cfg(test)]
    pub fn lease_count(&self) -> usize {
        self.state
            .lock()
            .map(|state| state.leases.len())
            .unwrap_or(0)
    }

    fn remove_matching(
        &self,
        matches: impl Fn(&GatewayRequestIdentity) -> bool,
    ) -> (
        Vec<Arc<Mutex<AgentGatewayLease>>>,
        Vec<Arc<GatewayActiveAttempt>>,
    ) {
        let Ok(mut state) = self.state.lock() else {
            return (Vec::new(), Vec::new());
        };
        let lease_ids = state
            .leases
            .iter()
            .filter_map(|(lease_id, lease)| {
                lease
                    .lock()
                    .ok()
                    .and_then(|lease| (matches_lease(&lease, &matches)).then(|| lease_id.clone()))
            })
            .collect::<Vec<_>>();
        let leases = lease_ids
            .into_iter()
            .filter_map(|lease_id| state.leases.remove(&lease_id))
            .collect::<Vec<_>>();
        let attempt_ids = state
            .attempts
            .iter()
            .filter(|(_, attempt)| matches(&attempt.identity))
            .map(|(request_id, _)| request_id.clone())
            .collect::<Vec<_>>();
        let attempts = attempt_ids
            .into_iter()
            .filter_map(|request_id| state.attempts.remove(&request_id))
            .collect::<Vec<_>>();
        (leases, attempts)
    }

    pub fn handle_host_frame(
        self: &Arc<Self>,
        frame: Value,
        reply: GatewayReplySink,
    ) -> Result<(), &'static str> {
        if frame["instance"].as_str() != Some(self.instance_id.as_str()) {
            return Err("IDENTITY_MISMATCH");
        }
        let request = parse_host_gateway_frame(&frame)?;
        let identity = identity_from_request(&request);
        let Some(sequence) = gateway_host_request_sequence(
            frame["requestId"].as_str().unwrap_or_default(),
            &self.instance_id,
        ) else {
            reply_error(&reply, &self.instance_id, &frame, "REQUEST_INVALID", None);
            return Ok(());
        };
        let sequence_invalid = {
            let mut state = self.state.lock().map_err(|_| "LEASE_REVOKED")?;
            if sequence <= state.last_host_request_sequence {
                true
            } else {
                state.last_host_request_sequence = sequence;
                false
            }
        };
        if sequence_invalid {
            reply_error(&reply, &self.instance_id, &frame, "REQUEST_INVALID", None);
            return Ok(());
        }
        match request {
            HostGatewayFrame::Open { route, .. } => {
                self.open_attempt(identity, route, &frame, reply)
            }
            HostGatewayFrame::Chunk {
                chunk_sequence,
                bytes,
                ..
            } => self.accept_upload(identity, chunk_sequence, &bytes, &frame, reply),
            HostGatewayFrame::Commit {
                chunk_count,
                byte_length,
                ..
            } => self.commit_attempt(identity, chunk_count, byte_length, &frame, reply),
            HostGatewayFrame::Pull { pull_sequence, .. } => {
                self.pull_response(identity, pull_sequence, &frame, reply)
            }
            HostGatewayFrame::Cancel { .. } => self.cancel_attempt(identity, &frame, reply),
        }
    }

    fn open_attempt(
        self: &Arc<Self>,
        identity: GatewayRequestIdentity,
        route: Route,
        frame: &Value,
        reply: GatewayReplySink,
    ) -> Result<(), &'static str> {
        let sequence = gateway_attempt_sequence(&identity.gateway_request_id, &self.instance_id);
        let lease = {
            let mut state = self.state.lock().map_err(|_| "LEASE_REVOKED")?;
            let Some(sequence) = sequence else {
                reply_error(&reply, &self.instance_id, frame, "REQUEST_INVALID", None);
                return Ok(());
            };
            if sequence != state.last_gateway_request_sequence.saturating_add(1) {
                reply_error(&reply, &self.instance_id, frame, "REQUEST_INVALID", None);
                return Ok(());
            }
            state.last_gateway_request_sequence = sequence;
            if state.attempts.len() >= MAX_ACTIVE_ATTEMPTS {
                reply_error(&reply, &self.instance_id, frame, "REQUEST_LIMIT", None);
                return Ok(());
            }
            state.leases.get(&identity.lease_id).cloned()
        };
        let Some(lease) = lease else {
            reply_error(&reply, &self.instance_id, frame, "LEASE_REVOKED", None);
            return Ok(());
        };
        let model = {
            let lease = lease.lock().map_err(|_| "LEASE_REVOKED")?;
            if lease
                .matches_scope(
                    &self.instance_id,
                    &identity.conversation_id,
                    &identity.run_id,
                    &identity.lease_id,
                )
                .is_err()
            {
                reply_error(&reply, &self.instance_id, frame, "LEASE_REVOKED", None);
                return Ok(());
            }
            if lease.route() != route {
                reply_error(&reply, &self.instance_id, frame, "ROUTE_DENIED", None);
                return Ok(());
            }
            lease.model().to_string()
        };
        let mut attempt_state =
            GatewayAttemptState::new(route, model).map_err(|_| "REQUEST_INVALID")?;
        let (next_chunk, max_bytes) = attempt_state
            .issue_chunk_credit()
            .map_err(|_| "REQUEST_INVALID")?;
        let attempt = Arc::new(GatewayActiveAttempt {
            identity: identity.clone(),
            route,
            state: Mutex::new(attempt_state),
            response: Mutex::new(None),
            cancel_hook: Mutex::new(None),
            usage: Mutex::new(SseUsageTracker::new(route)),
            permit: Mutex::new(None),
            cancelled: Arc::new(AtomicBool::new(false)),
        });
        {
            let mut state = self.state.lock().map_err(|_| "LEASE_REVOKED")?;
            if !state.leases.contains_key(&identity.lease_id)
                || state.attempts.contains_key(&identity.gateway_request_id)
            {
                reply_error(&reply, &self.instance_id, frame, "LEASE_REVOKED", None);
                return Ok(());
            }
            state
                .attempts
                .insert(identity.gateway_request_id.clone(), Arc::clone(&attempt));
        }
        let mut credit = reply_envelope(&self.instance_id, frame, "gateway.request.credit");
        credit["nextChunk"] = json!(next_chunk);
        credit["maxBytes"] = json!(max_bytes);
        reply(credit);
        Ok(())
    }

    fn accept_upload(
        &self,
        identity: GatewayRequestIdentity,
        sequence: u64,
        bytes: &[u8],
        frame: &Value,
        reply: GatewayReplySink,
    ) -> Result<(), &'static str> {
        let Some(attempt) = self.find_attempt(&identity) else {
            reply_error(&reply, &self.instance_id, frame, "LEASE_REVOKED", None);
            return Ok(());
        };
        let result = {
            let mut state = attempt.state.lock().map_err(|_| "REQUEST_INVALID")?;
            state
                .accept_chunk(sequence, bytes)
                .and_then(|()| state.issue_chunk_credit())
        };
        match result {
            Ok((next_chunk, max_bytes)) => {
                let mut credit = reply_envelope(&self.instance_id, frame, "gateway.request.credit");
                credit["nextChunk"] = json!(next_chunk);
                credit["maxBytes"] = json!(max_bytes);
                reply(credit);
            }
            Err(code) => {
                self.finish_attempt(&identity.gateway_request_id, &attempt);
                reply_error(&reply, &self.instance_id, frame, code, None);
            }
        }
        Ok(())
    }

    fn commit_attempt(
        self: &Arc<Self>,
        identity: GatewayRequestIdentity,
        chunk_count: u64,
        byte_length: usize,
        frame: &Value,
        reply: GatewayReplySink,
    ) -> Result<(), &'static str> {
        let Some(attempt) = self.find_attempt(&identity) else {
            reply_error(&reply, &self.instance_id, frame, "LEASE_REVOKED", None);
            return Ok(());
        };
        let body = {
            let mut state = attempt.state.lock().map_err(|_| "REQUEST_INVALID")?;
            match state.commit_body(chunk_count, byte_length) {
                Ok(body) => body.to_vec(),
                Err(code) => {
                    drop(state);
                    self.finish_attempt(&identity.gateway_request_id, &attempt);
                    reply_error(&reply, &self.instance_id, frame, code, None);
                    return Ok(());
                }
            }
        };
        let broker = Arc::clone(self);
        let request_frame = frame.clone();
        thread::Builder::new()
            .name("agent-gateway-open".to_string())
            .spawn(move || {
                broker.open_upstream(attempt, identity, body, request_frame, reply);
            })
            .map_err(|_| "gateway_worker_unavailable")?;
        Ok(())
    }

    fn open_upstream(
        self: &Arc<Self>,
        attempt: Arc<GatewayActiveAttempt>,
        identity: GatewayRequestIdentity,
        body: Vec<u8>,
        frame: Value,
        reply: GatewayReplySink,
    ) {
        let fail = |code| {
            self.finish_attempt(&identity.gateway_request_id, &attempt);
            reply_error(&reply, &self.instance_id, &frame, code, None);
        };
        if attempt.cancelled.load(Ordering::Acquire) {
            fail("CANCELLED");
            return;
        }
        if !self.transport.enabled() {
            fail("UPSTREAM_UNAVAILABLE");
            return;
        }
        let lease = match self.lease_for(&identity) {
            Ok(Some(lease)) => lease,
            Ok(None) => {
                fail("LEASE_REVOKED");
                return;
            }
            Err(code) => {
                fail(code);
                return;
            }
        };
        let (connection_id, revision, deadline) = match lease.lock() {
            Ok(lease) => {
                let (connection_id, revision) = lease.connection_snapshot();
                (
                    connection_id.to_string(),
                    revision.to_string(),
                    lease.deadline(),
                )
            }
            Err(_) => {
                fail("LEASE_REVOKED");
                return;
            }
        };
        let expected = Some((connection_id.as_str(), revision.as_str()));
        let connection =
            match credentials::resolve_agent_model_connection_metadata(&self.db, expected) {
                Ok(connection) => connection,
                Err(error) => {
                    fail(gateway_error_for_app(&error));
                    return;
                }
            };
        let limiter = match crate::services::ai_rate_limit::for_connection(
            &connection.id,
            connection.max_concurrency,
            connection.requests_per_minute,
            connection.requests_per_hour,
        ) {
            Ok(limiter) => limiter,
            Err(_) => {
                fail("UPSTREAM_UNAVAILABLE");
                return;
            }
        };
        let permit = match limiter.acquire_until_owned(&attempt.cancelled, Some(deadline)) {
            Ok(permit) => permit,
            Err(error) => {
                fail(if error.code() == "TIMEOUT" {
                    "TIMEOUT"
                } else {
                    "CANCELLED"
                });
                return;
            }
        };
        let resolved = match credentials::resolve_agent_model_connection_with_credential(
            &self.db,
            self.credential_backend.as_ref(),
            expected,
        ) {
            Ok(resolved) => resolved,
            Err(error) => {
                fail(gateway_error_for_app(&error));
                return;
            }
        };
        if resolved.connection.deployment == "cloud"
            && resolved
                .credential()
                .is_none_or(|secret| secret.trim().is_empty())
        {
            fail("UPSTREAM_UNAVAILABLE");
            return;
        }
        // Reading the credential deliberately happens outside the DB guard. The
        // Agent connection can therefore be edited while the keyring call is in
        // flight. Re-read the metadata after that call and fail closed if the
        // captured revision is no longer current; otherwise an old secret could
        // be paired with a newly saved endpoint/model.
        let current_connection =
            match credentials::resolve_agent_model_connection_metadata(&self.db, expected) {
                Ok(connection) => connection,
                Err(error) => {
                    fail(gateway_error_for_app(&error));
                    return;
                }
            };
        if current_connection != resolved.connection {
            fail("CONNECTION_CHANGED");
            return;
        }
        let endpoint = match attempt.route.endpoint_url(&current_connection.base_url) {
            Ok(endpoint) => endpoint,
            Err(code) => {
                fail(code);
                return;
            }
        };
        let lease_state = match self.state.lock() {
            Ok(state) => state,
            Err(_) => {
                fail("LEASE_REVOKED");
                return;
            }
        };
        let current_lease = lease_state.leases.get(&identity.lease_id);
        if !current_lease.is_some_and(|current| Arc::ptr_eq(current, &lease)) {
            drop(lease_state);
            fail("LEASE_REVOKED");
            return;
        }
        let attempt_number = {
            let mut lease = match lease.lock() {
                Ok(lease) => lease,
                Err(_) => {
                    drop(lease_state);
                    fail("LEASE_REVOKED");
                    return;
                }
            };
            match lease.consume_attempt_if_current(
                &current_connection,
                attempt.cancelled.load(Ordering::Acquire),
                Instant::now(),
            ) {
                Ok(number) => number,
                Err(code) => {
                    drop(lease);
                    drop(lease_state);
                    fail(code);
                    return;
                }
            }
        };
        drop(lease_state);
        tracing::debug!(
            operation = "agent_gateway",
            attempt = attempt_number,
            route = attempt.route.protocol()
        );
        if let Ok(mut permit_slot) = attempt.permit.lock() {
            *permit_slot = Some(permit);
        } else {
            fail("UPSTREAM_UNAVAILABLE");
            return;
        }
        let route_name = attempt.route.protocol();
        let model_name = current_connection.model.clone();
        let credential = resolved.credential().map(str::to_string);
        let request = GatewayUpstreamRequest {
            route: attempt.route,
            endpoint,
            model: current_connection.model.clone(),
            body,
            authorization: match attempt.route {
                Route::OpenAiChat => credential.map(|secret| format!("Bearer {secret}")),
                Route::AnthropicMessages => credential,
            },
            anthropic_version: (attempt.route == Route::AnthropicMessages).then_some("2023-06-01"),
            cancelled: Arc::clone(&attempt.cancelled),
        };
        tracing::debug!(
            operation = "agent_gateway_upstream",
            attempt = attempt_number,
            route = route_name,
            model = %model_name,
            "上游模型请求开始"
        );
        let upstream_started = Instant::now();
        let response = match self.transport.open(request) {
            Ok(response) => {
                tracing::debug!(
                    operation = "agent_gateway_upstream",
                    attempt = attempt_number,
                    route = route_name,
                    status = response.status,
                    elapsed_ms = upstream_started.elapsed().as_millis() as u64,
                    "上游模型请求已响应"
                );
                response
            }
            Err(code) => {
                tracing::warn!(
                    operation = "agent_gateway_upstream",
                    attempt = attempt_number,
                    route = route_name,
                    error = code,
                    elapsed_ms = upstream_started.elapsed().as_millis() as u64,
                    "上游模型请求失败"
                );
                fail(allowed_gateway_error(code));
                return;
            }
        };
        if attempt.cancelled.load(Ordering::Acquire) {
            // The response is not installed on the attempt until below, so the
            // normal finish path cannot reach its transport cancellation hook.
            // Cancel the just-opened response explicitly before dropping it.
            (response.cancel)();
            fail("CANCELLED");
            return;
        }
        let result = attempt
            .state
            .lock()
            .map_err(|_| "STREAM_FAILED")
            .and_then(|mut state| state.begin_streaming(response.status, &response.content_type));
        if let Err(code) = result {
            // The response has not been installed into the attempt yet, so
            // finish_attempt cannot reach its cancellation hook. Explicitly
            // interrupt the transport before dropping the response, including
            // redirects and non-SSE upstream replies.
            (response.cancel)();
            self.finish_attempt(&identity.gateway_request_id, &attempt);
            reply_error(
                &reply,
                &self.instance_id,
                &frame,
                code,
                (code == "UPSTREAM_HTTP").then_some(response.status),
            );
            return;
        }
        let cancel_hook = Arc::clone(&response.cancel);
        let installed = match (attempt.cancel_hook.lock(), attempt.response.lock()) {
            (Ok(mut cancel_slot), Ok(mut response_slot))
                if !attempt.cancelled.load(Ordering::Acquire) =>
            {
                *cancel_slot = Some(cancel_hook);
                *response_slot = Some(response.body);
                true
            }
            _ => false,
        };
        if !installed {
            (response.cancel)();
            self.finish_attempt(&identity.gateway_request_id, &attempt);
            reply_error(&reply, &self.instance_id, &frame, "CANCELLED", None);
            return;
        }
        if attempt.cancelled.load(Ordering::Acquire) {
            self.finish_attempt(&identity.gateway_request_id, &attempt);
            reply_error(&reply, &self.instance_id, &frame, "CANCELLED", None);
            return;
        }
        let mut head = reply_envelope(&self.instance_id, &frame, "gateway.response.head");
        head["status"] = json!(200);
        head["contentType"] = json!("text/event-stream");
        reply(head);
    }

    fn pull_response(
        self: &Arc<Self>,
        identity: GatewayRequestIdentity,
        sequence: u64,
        frame: &Value,
        reply: GatewayReplySink,
    ) -> Result<(), &'static str> {
        let Some(attempt) = self.find_attempt(&identity) else {
            reply_error(&reply, &self.instance_id, frame, "LEASE_REVOKED", None);
            return Ok(());
        };
        let issue = attempt
            .state
            .lock()
            .map_err(|_| "REQUEST_INVALID")?
            .issue_pull(sequence);
        if let Err(code) = issue {
            self.finish_attempt(&identity.gateway_request_id, &attempt);
            reply_error(&reply, &self.instance_id, frame, code, None);
            return Ok(());
        }
        let broker = Arc::clone(self);
        let request_frame = frame.clone();
        thread::Builder::new()
            .name("agent-gateway-pull".to_string())
            .spawn(move || {
                broker.read_response_chunk(attempt, identity, sequence, request_frame, reply);
            })
            .map_err(|_| "gateway_worker_unavailable")?;
        Ok(())
    }

    fn read_response_chunk(
        &self,
        attempt: Arc<GatewayActiveAttempt>,
        identity: GatewayRequestIdentity,
        sequence: u64,
        frame: Value,
        reply: GatewayReplySink,
    ) {
        if attempt.cancelled.load(Ordering::Acquire) {
            self.finish_attempt(&identity.gateway_request_id, &attempt);
            reply_error(&reply, &self.instance_id, &frame, "CANCELLED", None);
            return;
        }
        if let Err(code) = self.ensure_attempt_connection_current(&identity) {
            self.revoke_run(&identity.conversation_id, &identity.run_id);
            reply_error(&reply, &self.instance_id, &frame, code, None);
            return;
        }
        let mut bytes = vec![0u8; MAX_CHUNK_BYTES];
        let read = match attempt.response.lock() {
            Ok(mut response) => match response.as_mut() {
                Some(response) => response.read(&mut bytes),
                None => Err(std::io::Error::other("response unavailable")),
            },
            Err(_) => Err(std::io::Error::other("response lock unavailable")),
        };
        match read {
            Ok(0) => {
                if let Err(code) = self.ensure_attempt_connection_current(&identity) {
                    self.revoke_run(&identity.conversation_id, &identity.run_id);
                    reply_error(&reply, &self.instance_id, &frame, code, None);
                    return;
                }
                let usage = match attempt.usage.lock() {
                    Ok(mut usage) => {
                        if usage.finish().is_err() {
                            self.finish_attempt(&identity.gateway_request_id, &attempt);
                            reply_error(&reply, &self.instance_id, &frame, "STREAM_FAILED", None);
                            return;
                        }
                        serde_json::to_value(usage.snapshot()).unwrap_or(Value::Null)
                    }
                    Err(_) => Value::Null,
                };
                let finished = attempt
                    .state
                    .lock()
                    .is_ok_and(|mut state| state.finish().is_ok());
                if !finished {
                    self.finish_attempt(&identity.gateway_request_id, &attempt);
                    reply_error(&reply, &self.instance_id, &frame, "STREAM_FAILED", None);
                    return;
                }
                self.finish_attempt(&identity.gateway_request_id, &attempt);
                let mut end = reply_envelope(&self.instance_id, &frame, "gateway.response.end");
                end["usage"] = usage;
                reply(end);
            }
            Ok(read) => {
                bytes.truncate(read);
                if let Err(code) = self.ensure_attempt_connection_current(&identity) {
                    self.revoke_run(&identity.conversation_id, &identity.run_id);
                    reply_error(&reply, &self.instance_id, &frame, code, None);
                    return;
                }
                let usage_result = attempt
                    .usage
                    .lock()
                    .map_err(|_| "STREAM_FAILED")
                    .and_then(|mut usage| usage.push(&bytes));
                let accept_result = usage_result.and_then(|()| {
                    attempt
                        .state
                        .lock()
                        .map_err(|_| "STREAM_FAILED")?
                        .accept_response_chunk(sequence, &bytes)
                });
                if let Err(code) = accept_result {
                    self.finish_attempt(&identity.gateway_request_id, &attempt);
                    reply_error(&reply, &self.instance_id, &frame, code, None);
                    return;
                }
                if attempt.cancelled.load(Ordering::Acquire) {
                    self.finish_attempt(&identity.gateway_request_id, &attempt);
                    reply_error(&reply, &self.instance_id, &frame, "CANCELLED", None);
                    return;
                }
                let mut chunk = reply_envelope(&self.instance_id, &frame, "gateway.response.chunk");
                chunk["pullSequence"] = json!(sequence);
                chunk["base64"] = json!(base64::engine::general_purpose::STANDARD.encode(bytes));
                reply(chunk);
            }
            Err(_) => {
                let code = if attempt.cancelled.load(Ordering::Acquire) {
                    "CANCELLED"
                } else {
                    "STREAM_FAILED"
                };
                self.finish_attempt(&identity.gateway_request_id, &attempt);
                reply_error(&reply, &self.instance_id, &frame, code, None);
            }
        }
    }

    fn cancel_attempt(
        &self,
        identity: GatewayRequestIdentity,
        frame: &Value,
        reply: GatewayReplySink,
    ) -> Result<(), &'static str> {
        let attempt = self
            .state
            .lock()
            .map_err(|_| "LEASE_REVOKED")?
            .attempts
            .remove(&identity.gateway_request_id);
        if let Some(attempt) = attempt {
            if !same_identity(&attempt.identity, &identity) {
                if let Ok(mut state) = self.state.lock() {
                    state
                        .attempts
                        .insert(attempt.identity.gateway_request_id.clone(), attempt);
                }
                reply_error(&reply, &self.instance_id, frame, "LEASE_REVOKED", None);
                return Ok(());
            }
            cancel_active_attempt(&attempt);
        }
        reply(reply_envelope(
            &self.instance_id,
            frame,
            "gateway.request.cancelled",
        ));
        Ok(())
    }

    fn lease_for(
        &self,
        identity: &GatewayRequestIdentity,
    ) -> Result<Option<Arc<Mutex<AgentGatewayLease>>>, &'static str> {
        let state = self.state.lock().map_err(|_| "LEASE_REVOKED")?;
        let Some(lease) = state.leases.get(&identity.lease_id).cloned() else {
            return Ok(None);
        };
        let matches = lease
            .lock()
            .map_err(|_| "LEASE_REVOKED")?
            .matches_scope(
                &self.instance_id,
                &identity.conversation_id,
                &identity.run_id,
                &identity.lease_id,
            )
            .is_ok();
        Ok(matches.then_some(lease))
    }

    /// Revalidate a live stream without reading the keyring. Connection edits
    /// revoke the entire run lease, so later pulls cannot continue on a stale
    /// binding or silently move to a replacement connection.
    fn ensure_attempt_connection_current(
        &self,
        identity: &GatewayRequestIdentity,
    ) -> Result<(), &'static str> {
        let lease = self.lease_for(identity)?.ok_or("LEASE_REVOKED")?;
        let (connection_id, revision, deadline) = {
            let lease = lease.lock().map_err(|_| "LEASE_REVOKED")?;
            let (connection_id, revision) = lease.connection_snapshot();
            (
                connection_id.to_string(),
                revision.to_string(),
                lease.deadline(),
            )
        };
        if Instant::now() >= deadline {
            return Err("TIMEOUT");
        }
        let connection = credentials::resolve_agent_model_connection_metadata(
            &self.db,
            Some((&connection_id, &revision)),
        )
        .map_err(|error| gateway_error_for_app(&error))?;
        let result = lease
            .lock()
            .map_err(|_| "LEASE_REVOKED")?
            .revalidate_connection(&connection);
        result
    }

    fn find_attempt(&self, identity: &GatewayRequestIdentity) -> Option<Arc<GatewayActiveAttempt>> {
        let state = self.state.lock().ok()?;
        let attempt = state.attempts.get(&identity.gateway_request_id)?.clone();
        same_identity(&attempt.identity, identity).then_some(attempt)
    }

    fn finish_attempt(&self, gateway_request_id: &str, attempt: &Arc<GatewayActiveAttempt>) {
        attempt.cancelled.store(true, Ordering::Release);
        if let Ok(mut state) = attempt.state.lock() {
            state.fail();
        }
        cancel_stream_resource(attempt);
        if let Ok(mut permit) = attempt.permit.lock() {
            permit.take();
        }
        if let Ok(mut state) = self.state.lock() {
            if state
                .attempts
                .get(gateway_request_id)
                .is_some_and(|current| Arc::ptr_eq(current, attempt))
            {
                state.attempts.remove(gateway_request_id);
            }
        }
    }
}

fn matches_lease(
    lease: &AgentGatewayLease,
    matches: &impl Fn(&GatewayRequestIdentity) -> bool,
) -> bool {
    matches(&GatewayRequestIdentity {
        conversation_id: lease.conversation_id.clone(),
        run_id: lease.run_id.clone(),
        lease_id: lease.lease_id.clone(),
        gateway_request_id: String::new(),
    })
}

fn identity_from_request(request: &HostGatewayFrame) -> GatewayRequestIdentity {
    match request {
        HostGatewayFrame::Open {
            conversation_id,
            run_id,
            lease_id,
            gateway_request_id,
            ..
        }
        | HostGatewayFrame::Chunk {
            conversation_id,
            run_id,
            lease_id,
            gateway_request_id,
            ..
        }
        | HostGatewayFrame::Commit {
            conversation_id,
            run_id,
            lease_id,
            gateway_request_id,
            ..
        }
        | HostGatewayFrame::Pull {
            conversation_id,
            run_id,
            lease_id,
            gateway_request_id,
            ..
        }
        | HostGatewayFrame::Cancel {
            conversation_id,
            run_id,
            lease_id,
            gateway_request_id,
            ..
        } => GatewayRequestIdentity {
            conversation_id: conversation_id.clone(),
            run_id: run_id.clone(),
            lease_id: lease_id.clone(),
            gateway_request_id: gateway_request_id.clone(),
        },
    }
}

fn same_identity(left: &GatewayRequestIdentity, right: &GatewayRequestIdentity) -> bool {
    left.conversation_id == right.conversation_id
        && left.run_id == right.run_id
        && left.lease_id == right.lease_id
        && left.gateway_request_id == right.gateway_request_id
}

fn gateway_attempt_sequence(id: &str, instance_id: &str) -> Option<u64> {
    let prefix = "gateway_attempt_";
    let suffix = format!("_{}", &instance_id[..instance_id.len().min(12)]);
    let sequence = id.strip_prefix(prefix)?.strip_suffix(&suffix)?;
    if sequence.is_empty()
        || !sequence
            .bytes()
            .all(|byte| byte.is_ascii_digit() || byte.is_ascii_lowercase())
    {
        return None;
    }
    let parsed = u64::from_str_radix(sequence, 36).ok()?;
    (parsed > 0 && base36(parsed) == sequence).then_some(parsed)
}

pub(super) fn gateway_host_request_sequence(id: &str, instance_id: &str) -> Option<u64> {
    let suffix = format!("_{}", &instance_id[..instance_id.len().min(12)]);
    let sequence = id.strip_prefix("gateway_")?.strip_suffix(&suffix)?;
    if sequence.is_empty()
        || !sequence
            .bytes()
            .all(|byte| byte.is_ascii_digit() || byte.is_ascii_lowercase())
    {
        return None;
    }
    let parsed = u64::from_str_radix(sequence, 36).ok()?;
    (parsed > 0 && base36(parsed) == sequence).then_some(parsed)
}

pub(super) fn base36(mut value: u64) -> String {
    const DIGITS: &[u8; 36] = b"0123456789abcdefghijklmnopqrstuvwxyz";
    let mut encoded = Vec::with_capacity(13);
    while value > 0 {
        encoded.push(DIGITS[(value % 36) as usize]);
        value /= 36;
    }
    encoded.reverse();
    String::from_utf8(encoded).expect("base36 digits are valid UTF-8")
}

fn reply_envelope(instance_id: &str, request: &Value, kind: &str) -> Value {
    json!({
        "protocol": 1,
        "instance": instance_id,
        "type": kind,
        "requestId": request["requestId"],
        "conversationId": request["conversationId"],
        "runId": request["runId"],
        "leaseId": request["leaseId"],
        "gatewayRequestId": request["gatewayRequestId"],
    })
}

fn reply_error(
    reply: &GatewayReplySink,
    instance_id: &str,
    request: &Value,
    code: &'static str,
    status: Option<u16>,
) {
    let mut frame = reply_envelope(instance_id, request, "gateway.response.error");
    frame["code"] = json!(allowed_gateway_error(code));
    if let Some(status) = status.filter(|status| (100..=599).contains(status)) {
        frame["status"] = json!(status);
    }
    reply(frame);
}

fn cancel_active_attempt(attempt: &GatewayActiveAttempt) {
    attempt.cancelled.store(true, Ordering::Release);
    if let Ok(mut state) = attempt.state.lock() {
        let _ = state.cancel();
    }
    cancel_stream_resource(attempt);
    if let Ok(mut permit) = attempt.permit.lock() {
        permit.take();
    }
}

fn cancel_stream_resource(attempt: &GatewayActiveAttempt) {
    let cancel = attempt
        .cancel_hook
        .lock()
        .ok()
        .and_then(|mut hook| hook.take());
    if let Some(cancel) = cancel {
        cancel();
    }
    if let Ok(mut response) = attempt.response.lock() {
        response.take();
    }
}

fn gateway_error_for_app(error: &crate::error::AppError) -> &'static str {
    match error.code() {
        "CONFLICT" | "NOT_FOUND" | "UNAUTHORIZED" => "CONNECTION_CHANGED",
        "CANCELLED" => "CANCELLED",
        "TIMEOUT" => "TIMEOUT",
        "INVALID_ARG" | "UNSUPPORTED" => "ROUTE_DENIED",
        _ => "UPSTREAM_UNAVAILABLE",
    }
}

#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
pub(crate) fn is_allowed_gateway_error(code: &str) -> bool {
    allowed_gateway_error(code) == code
}

fn allowed_gateway_error(code: &str) -> &'static str {
    match code {
        "ROUTE_DENIED" => "ROUTE_DENIED",
        "LEASE_REVOKED" => "LEASE_REVOKED",
        "CONNECTION_CHANGED" => "CONNECTION_CHANGED",
        "REQUEST_INVALID" => "REQUEST_INVALID",
        "REQUEST_LIMIT" => "REQUEST_LIMIT",
        "BUDGET_EXCEEDED" => "BUDGET_EXCEEDED",
        "UPSTREAM_UNAVAILABLE" => "UPSTREAM_UNAVAILABLE",
        "UPSTREAM_HTTP" => "UPSTREAM_HTTP",
        "REDIRECT_DENIED" => "REDIRECT_DENIED",
        "STREAM_FAILED" => "STREAM_FAILED",
        "CANCELLED" => "CANCELLED",
        "TIMEOUT" => "TIMEOUT",
        _ => "UPSTREAM_UNAVAILABLE",
    }
}
