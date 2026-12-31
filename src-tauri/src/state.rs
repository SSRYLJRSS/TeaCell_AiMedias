//! 全局状态：单写连接 + WAL（架构共享知识 #9）
//! T03 扩展：数据目录（缩略图服务定位）+ 入库/导出取消标志
//! T04 修订：db / import_cancel 改 Arc，长任务命令 spawn_blocking 时可 Move 进工作线程

use std::collections::{HashMap, HashSet};
use std::ops::{Deref, DerefMut};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{
    Arc, Condvar, Mutex, MutexGuard, RwLock, RwLockReadGuard, RwLockWriteGuard,
};

use rusqlite::Connection;

use crate::db::schema_features::SchemaFeatureStatus;
use crate::services::agent_runtime::AgentRuntime;
use crate::services::library_migration::LibraryMaintenanceGate;
use crate::services::ollama_runtime::OllamaRuntimeState;
use crate::services::operations::OperationQueue;

/// Database connection access is serialized with a lifecycle gate.
/// Ordinary callers take a shared lifecycle lease plus the connection mutex;
/// restore/reset maintenance takes the exclusive lease and may release the
/// connection mutex while doing filesystem work without exposing a half-swapped DB.
pub struct Database {
    lifecycle: RwLock<()>,
    connection: Mutex<Connection>,
    blocked: AtomicBool,
}

impl Database {
    pub fn new(connection: Connection) -> Self {
        Self {
            lifecycle: RwLock::new(()),
            connection: Mutex::new(connection),
            blocked: AtomicBool::new(false),
        }
    }

    pub fn lock(&self) -> crate::error::AppResult<DbConnectionGuard<'_>> {
        let lifecycle = self
            .lifecycle
            .read()
            .map_err(|_| crate::error::AppError::msg("数据库生命周期锁中毒"))?;
        if self.blocked.load(Ordering::Acquire) {
            return Err(crate::error::AppError::internal(
                "数据库恢复未完成，已暂停所有数据库操作。请按错误提示恢复备份或重启应用。",
            ));
        }
        let connection = self
            .connection
            .lock()
            .map_err(|_| crate::error::AppError::msg("数据库锁中毒"))?;
        Ok(DbConnectionGuard {
            _lifecycle: lifecycle,
            connection,
        })
    }

    pub fn maintenance(&self) -> crate::error::AppResult<DatabaseMaintenanceGuard<'_>> {
        let lifecycle = self
            .lifecycle
            .write()
            .map_err(|_| crate::error::AppError::msg("数据库生命周期锁中毒"))?;
        Ok(DatabaseMaintenanceGuard {
            database: self,
            _lifecycle: lifecycle,
        })
    }
}

pub struct DbConnectionGuard<'a> {
    _lifecycle: RwLockReadGuard<'a, ()>,
    connection: MutexGuard<'a, Connection>,
}

impl Deref for DbConnectionGuard<'_> {
    type Target = Connection;

    fn deref(&self) -> &Self::Target {
        &self.connection
    }
}

impl DerefMut for DbConnectionGuard<'_> {
    fn deref_mut(&mut self) -> &mut Self::Target {
        &mut self.connection
    }
}

/// Exclusive lifecycle lease. The inner connection mutex is held only for
/// checkpoint/close or connection replacement, never across file IO.
pub struct DatabaseMaintenanceGuard<'a> {
    database: &'a Database,
    _lifecycle: RwLockWriteGuard<'a, ()>,
}

impl DatabaseMaintenanceGuard<'_> {
    pub fn block_access(&self) {
        self.database.blocked.store(true, Ordering::Release);
    }

    pub fn with_connection<T>(
        &self,
        f: impl FnOnce(&Connection) -> crate::error::AppResult<T>,
    ) -> crate::error::AppResult<T> {
        let connection = self
            .database
            .connection
            .lock()
            .map_err(|_| crate::error::AppError::msg("数据库锁中毒"))?;
        f(&connection)
    }

    pub fn take_connection(&self) -> crate::error::AppResult<Connection> {
        let placeholder = Connection::open_in_memory()
            .map_err(|e| crate::error::AppError::msg(format!("占位连接创建失败: {e}")))?;
        let mut current = self
            .database
            .connection
            .lock()
            .map_err(|_| crate::error::AppError::msg("数据库锁中毒"))?;
        Ok(std::mem::replace(&mut *current, placeholder))
    }

    pub fn replace_connection(&self, connection: Connection) -> crate::error::AppResult<()> {
        let mut current = self
            .database
            .connection
            .lock()
            .map_err(|_| crate::error::AppError::msg("数据库锁中毒"))?;
        *current = connection;
        Ok(())
    }
}

/// 入库/检查类操作的互斥门：同一时刻只允许一个操作占用；等待者阻塞在 Condvar 上，
/// 不再按固定间隔轮询 `AtomicBool`。
pub struct ImportGate {
    running: AtomicBool,
    lock: Mutex<()>,
    cv: Condvar,
}

impl ImportGate {
    pub fn new() -> Self {
        Self {
            running: AtomicBool::new(false),
            lock: Mutex::new(()),
            cv: Condvar::new(),
        }
    }

    pub fn try_acquire(self: &Arc<Self>) -> Option<ImportGateGuard> {
        let _lock = self
            .lock
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if self
            .running
            .compare_exchange(false, true, Ordering::AcqRel, Ordering::Relaxed)
            .is_ok()
        {
            Some(ImportGateGuard {
                gate: Arc::clone(self),
            })
        } else {
            None
        }
    }

    pub fn acquire_blocking(self: &Arc<Self>) -> ImportGateGuard {
        let mut lock = self
            .lock
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        loop {
            if self
                .running
                .compare_exchange(false, true, Ordering::AcqRel, Ordering::Relaxed)
                .is_ok()
            {
                return ImportGateGuard {
                    gate: Arc::clone(self),
                };
            }
            lock = self
                .cv
                .wait(lock)
                .unwrap_or_else(|poisoned| poisoned.into_inner());
        }
    }

    pub fn is_running(&self) -> bool {
        self.running.load(Ordering::Acquire)
    }
}

impl Default for ImportGate {
    fn default() -> Self {
        Self::new()
    }
}

pub struct ImportGateGuard {
    gate: Arc<ImportGate>,
}

impl Drop for ImportGateGuard {
    fn drop(&mut self) {
        let _lock = self
            .gate
            .lock
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        self.gate.running.store(false, Ordering::Release);
        self.gate.cv.notify_all();
    }
}

pub struct AppState {
    pub db: Arc<Database>,
    /// One Rust-owned Pi Host process; actual network access remains disabled until A3-02.
    pub agent_runtime: AgentRuntime,
    /// 应用数据目录（$APP_DATA_DIR/bagertea_ai_media_v2）
    pub data_dir: PathBuf,
    /// 本次 GUI 运行实例的可信身份，不能来自前端参数。
    pub authorization_instance_id: String,
    /// 本次 WebView 会话身份；应用重启后重新生成。
    pub authorization_session_id: String,
    pub import_prepare_cancels: Arc<Mutex<HashMap<String, Arc<AtomicBool>>>>,
    /// W5c：入库/检查类操作互斥门（restore_db 用它阻断恢复；取消标志语义不同，不能复用）
    pub import_running: Arc<ImportGate>,
    /// 已由 `get_import_plan_preview_paths` 解析给界面的待入库文件路径（normalize 后）。
    /// 仅进程内有效，供预览/系统打开校验来源；不持久化。
    pub trusted_preview_paths: Arc<Mutex<HashSet<String>>>,
    /// 导出任务取消标志注册表（task_id → flag）
    pub export_cancel: Arc<Mutex<HashMap<i64, Arc<AtomicBool>>>>,
    /// AI 批次取消标志注册表（batch_id → flag）
    pub ai_cancel: Arc<Mutex<HashMap<i64, Arc<AtomicBool>>>>,
    /// AI 批次提示词/分面配置快照与配置写入的互斥闸。
    pub ai_config_guard: Arc<Mutex<()>>,
    /// 超级搜索解析取消标志注册表（request_id → flag）
    pub search_cancel: Arc<Mutex<HashMap<String, Arc<AtomicBool>>>>,
    /// 媒体元数据回填任务取消标志（单槽，同一时刻一个回填）
    pub media_refill_cancel: Arc<AtomicBool>,
    /// 回填类长任务互斥闸（元数据回填 / 色板回算共用一条，同一时刻只允许一个）。
    /// 不拆成两个取消标志：两者都吃解码许可与 DB 锁，并发只会互相拖慢（FX-12）。
    pub refill_running: Arc<AtomicBool>,
    /// 视频兼容代理取消标志注册表（"asset_id:variant" → flag）
    pub video_proxy_cancel: Arc<Mutex<HashMap<String, Arc<AtomicBool>>>>,
    /// Ollama 本地服务运行态（L2 ownership，§8.2）：External 永不停 / AppOwned 可停
    pub ollama_runtime: Arc<Mutex<OllamaRuntimeState>>,
    /// F1-e：schema_features 缓存（启动读一次，apply_tag_constraints 后刷新）。
    /// 命令层读它判断 tag_unique_terms 等能力是否生效（设置页展示 + feature gate）。
    pub schema_features: Arc<Mutex<Vec<SchemaFeatureStatus>>>,
    /// IMP-07：导入调度器存活标志。同一时刻只有一个 supervisor 在跑；运行期间
    /// 到达的 wakeup 只置 `import_drain_requested`，由当前 supervisor 续跑一轮。
    pub import_drain_running: Arc<AtomicBool>,
    /// IMP-07：调度器运行期间到达的新 wakeup 请求。
    pub import_drain_requested: Arc<AtomicBool>,
    /// A1-05：长业务任务单活动槽；查询、浏览和聊天不经过该队列。
    /// IMP-07：`imports.submit` 允许有界并发（默认 `DEFAULT_IMPORT_CONCURRENCY`），
    /// 其它能力仍单槽互斥。
    pub operation_queue: Arc<OperationQueue>,
    /// A4-05：总仓维护门。迁仓/重新定位期间置位，写命令在入口拒绝，
    /// 读与旧会话继续可用（与 `Database::blocked` 的「全部暂停」不同）。
    pub library_maintenance: Arc<LibraryMaintenanceGate>,
    /// A4-05：迁仓取消标志注册表（目标根路径 → flag）。
    /// 用目标路径作键而不是 run_id：预检阶段的 run_id 由服务层生成，用户在点「开始」前
    /// 拿不到它，而这时最需要能反悔。
    pub library_migration_cancel: Arc<Mutex<HashMap<String, Arc<AtomicBool>>>>,
    /// A5-01：本机外部接入（MCP）的运行态。端点文件与监听线程都由它持有，
    /// 关闭时删端点文件并断开会话（契约 §8）。
    pub mcp_bridge: Arc<crate::services::mcp_bridge::McpBridge>,
}

impl AppState {
    pub fn new(conn: Connection, data_dir: PathBuf) -> Self {
        Self {
            db: Arc::new(Database::new(conn)),
            agent_runtime: AgentRuntime::default(),
            data_dir,
            authorization_instance_id: format!("instance_{}", uuid::Uuid::new_v4().simple()),
            authorization_session_id: format!("session_{}", uuid::Uuid::new_v4().simple()),
            import_prepare_cancels: Arc::new(Mutex::new(HashMap::new())),
            import_running: Arc::new(ImportGate::new()),
            trusted_preview_paths: Arc::new(Mutex::new(HashSet::new())),
            import_drain_running: Arc::new(AtomicBool::new(false)),
            import_drain_requested: Arc::new(AtomicBool::new(false)),
            export_cancel: Arc::new(Mutex::new(HashMap::new())),
            ai_cancel: Arc::new(Mutex::new(HashMap::new())),
            ai_config_guard: Arc::new(Mutex::new(())),
            search_cancel: Arc::new(Mutex::new(HashMap::new())),
            media_refill_cancel: Arc::new(AtomicBool::new(false)),
            refill_running: Arc::new(AtomicBool::new(false)),
            video_proxy_cancel: Arc::new(Mutex::new(HashMap::new())),
            ollama_runtime: Arc::new(Mutex::new(OllamaRuntimeState::new())),
            schema_features: Arc::new(Mutex::new(Vec::new())),
            operation_queue: Arc::new(OperationQueue::with_import_concurrency(
                crate::services::operations::DEFAULT_IMPORT_CONCURRENCY,
            )),
            library_maintenance: Arc::new(LibraryMaintenanceGate::new()),
            library_migration_cancel: Arc::new(Mutex::new(HashMap::new())),
            mcp_bridge: Arc::new(crate::services::mcp_bridge::McpBridge::new()),
        }
    }

    /// F1-e：从库刷新 schema_features 缓存（启动 / apply_tag_constraints 后调用）。
    pub fn refresh_schema_features(&self) {
        let snapshot = {
            let lock = self
                .db
                .lock()
                .map_err(|_| crate::error::AppError::msg("数据库锁中毒"));
            match lock {
                Ok(conn) => crate::db::schema_features::list_features(&conn).ok(),
                Err(_) => None,
            }
        };
        if let Some(list) = snapshot {
            if let Ok(mut cache) = self.schema_features.lock() {
                *cache = list;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{Database, ImportGate};
    use rusqlite::Connection;
    use std::sync::{mpsc, Arc};
    use std::time::Duration;

    #[test]
    fn ordinary_database_access_waits_for_maintenance_without_holding_connection_mutex() {
        let database = Arc::new(Database::new(Connection::open_in_memory().unwrap()));
        let maintenance = database.maintenance().unwrap();
        let (started_tx, started_rx) = mpsc::channel();
        let (acquired_tx, acquired_rx) = mpsc::channel();
        let reader_db = Arc::clone(&database);
        let reader = std::thread::spawn(move || {
            started_tx.send(()).unwrap();
            let _connection = reader_db.lock().unwrap();
            acquired_tx.send(()).unwrap();
        });

        started_rx.recv_timeout(Duration::from_secs(1)).unwrap();
        assert!(acquired_rx.recv_timeout(Duration::from_millis(25)).is_err());
        drop(maintenance);
        acquired_rx.recv_timeout(Duration::from_secs(1)).unwrap();
        reader.join().unwrap();
    }

    #[test]
    fn gate_blocks_until_release_without_lost_wakeup() {
        let gate = Arc::new(ImportGate::new());
        let held = gate.try_acquire().expect("first acquire should succeed");
        assert!(gate.is_running());
        assert!(gate.try_acquire().is_none());

        let (started_tx, started_rx) = mpsc::channel();
        let (acquired_tx, acquired_rx) = mpsc::channel();
        let waiter_gate = Arc::clone(&gate);
        let waiter = std::thread::spawn(move || {
            started_tx.send(()).unwrap();
            let guard = waiter_gate.acquire_blocking();
            acquired_tx.send(()).unwrap();
            drop(guard);
        });

        started_rx.recv_timeout(Duration::from_secs(1)).unwrap();
        assert!(
            acquired_rx
                .recv_timeout(Duration::from_millis(100))
                .is_err(),
            "waiter must block while gate is held"
        );
        drop(held);
        acquired_rx
            .recv_timeout(Duration::from_secs(2))
            .expect("waiter should wake and acquire after release");
        waiter.join().unwrap();
        assert!(!gate.is_running());
        assert!(gate.try_acquire().is_some());
    }
}
