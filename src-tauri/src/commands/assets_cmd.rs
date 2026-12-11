use std::path::{Path, PathBuf};
use std::sync::Arc;

use serde::Serialize;
use tauri::{Emitter, Manager, State};

use crate::db::assets::{self, Asset, AssetFilter, AssetPage, MetadataFacet};
use crate::db::dedup::{self, DupGroup};
use crate::db::search_query;
use crate::db::settings;
use crate::error::{AppError, AppResult};
use crate::services::thumbnail::ThumbnailService;
use crate::state::{AppState, Database};

// 参数取 &AppState（State<T> 经 Deref 自动转换），规避 State 生命周期标注
fn lock_db(state: &AppState) -> AppResult<crate::state::DbConnectionGuard<'_>> {
    state.db.lock().map_err(|_| AppError::msg("数据库锁中毒"))
}

/// asset 协议逐路径放行（安全收敛）：仅列表/详情返回过的素材原文件可被 webview 读取
fn allow_asset(app: &tauri::AppHandle, path: &str) {
    let _ = app.asset_protocol_scope().allow_file(Path::new(path));
}

/// B02/B03：删除结果——deleted 为已从库删除数，failed_files 为磁盘删除失败的 asset id
/// （delete_file 策略下磁盘删除失败的 id 不从库中删除，避免假删除）
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DeleteResult {
    pub deleted: u64,
    pub failed_files: Vec<i64>,
}

#[tauri::command]
pub fn list_assets(
    app: tauri::AppHandle,
    state: State<AppState>,
    filter: AssetFilter,
) -> AppResult<AssetPage> {
    let conn = lock_db(&state)?;
    let page = assets::list(&conn, &filter)?;
    for a in &page.items {
        allow_asset(&app, &a.file_path);
    }
    Ok(page)
}

/// 重复素材扫描（M3-02 R-20）：hash 精确分组，单次 GROUP BY 毫秒级，无需异步进度
#[tauri::command]
pub fn dedup_scan(app: tauri::AppHandle, state: State<AppState>) -> AppResult<Vec<DupGroup>> {
    let conn = lock_db(&state)?;
    let groups = dedup::scan_groups(&conn)?;
    for g in &groups {
        for a in &g.assets {
            allow_asset(&app, &a.file_path);
        }
    }
    Ok(groups)
}

/// W5d（§W5d）：感知相似扫描（dHash 汉明 ≤ threshold；exclude_kinship 排除同源 RAW+JPG）。
/// threshold = 0 → 空（前端用 0 挡「相似图未启用/无 phash」）。
/// F06-03：改为异步 + 分页流式读取，避免大库一次性全表入内存（OOM）；同时提供
/// `dedup://progress` 进度事件与 `dedup_cancel_scan` 协作式取消。
#[tauri::command]
pub async fn dedup_scan_similar(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    threshold: u32,
    exclude_kinship: bool,
) -> AppResult<Vec<DupGroup>> {
    let db = Arc::clone(&state.db);
    let cancel = dedup::begin_scan_cancellation();
    let _cancel_guard = dedup::ScanCancelGuard::new(Arc::clone(&cancel));
    let app_progress = app.clone();
    let groups =
        tauri::async_runtime::spawn_blocking(move || -> AppResult<Option<Vec<DupGroup>>> {
            let conn = db.lock().map_err(|_| AppError::msg("数据库锁中毒"))?;
            let mut last_emit = std::time::Instant::now();
            let mut progress = |loaded: u64, compared: u64| {
                // 限流：最多约 6~7 次/秒，避免进度事件淹没前端。
                if last_emit.elapsed() >= std::time::Duration::from_millis(150) {
                    last_emit = std::time::Instant::now();
                    let _ = app_progress.emit(
                        "dedup://progress",
                        serde_json::json!({ "loaded": loaded, "compared": compared }),
                    );
                }
            };
            dedup::scan_similar_groups_checked(
                &conn,
                threshold,
                exclude_kinship,
                &[],
                Some(&cancel),
                Some(&mut progress),
            )
        })
        .await
        .map_err(|e| AppError::msg(format!("去重扫描线程异常：{e}")))??;

    // 取消时返回空分组：前端仅在用户主动取消时走到这里（否则正常返回结果）。
    let groups = groups.unwrap_or_default();
    for g in &groups {
        for a in &g.assets {
            allow_asset(&app, &a.file_path);
        }
    }
    Ok(groups)
}

/// F06-03：请求取消正在进行的感知相似扫描；无进行中扫描返回 false。
#[tauri::command]
pub fn dedup_cancel_scan() -> AppResult<bool> {
    Ok(dedup::cancel_active_scan())
}

/// 取当前筛选结果的全部 id（BUG-E：全选/反选/批量操作用）。
/// 只 SELECT id，不返回完整 Asset、不调 allow_asset——避免拉全量对象浪费 IPC/内存，
/// 且不暴露原文件路径、消除 asset 协议 scope 随全选无界增长。
#[tauri::command]
pub fn list_asset_ids(state: State<AppState>, filter: AssetFilter) -> AppResult<Vec<i64>> {
    let conn = lock_db(&state)?;
    assets::list_ids(&conn, &filter)
}

#[tauri::command]
pub fn list_metadata_facets(state: State<AppState>) -> AppResult<Vec<MetadataFacet>> {
    let conn = lock_db(&state)?;
    let library_root = settings::get_settings(&conn)?.library_root;
    assets::list_metadata_facets(&conn, Some(&library_root))
}

/// Phase 4（§5.3）+ V24（Phase 7-8）：数值字段的 NumericDomain 单一事实源
///（含预设/单位/边界/量纲阈值/运算符）+ 数值分面动态段（key = "facet:<facet_key>"）。
#[tauri::command]
pub fn get_numeric_domains(state: State<AppState>) -> AppResult<Vec<search_query::NumericDomain>> {
    let conn = state
        .db
        .lock()
        .map_err(|_| crate::error::AppError::msg("数据库锁中毒"))?;
    Ok(search_query::numeric_domains_with_facets(&conn))
}

#[tauri::command]
pub fn get_asset(app: tauri::AppHandle, state: State<AppState>, id: i64) -> AppResult<Asset> {
    let conn = lock_db(&state)?;
    let a = assets::get_managed(&conn, id)?;
    allow_asset(&app, &a.file_path);
    Ok(a)
}

/// 删除双策略：remove_from_library（软删入回收站，R-22）| delete_file（连同原文件硬删）
/// B02：改 async + spawn_blocking，文件 IO 下沉工作线程，避免主线程阻塞卡 UI
/// B03：delete_file 策略下磁盘删除失败的 id 不从库删（消除假删除），收集失败列表返回前端
#[tauri::command]
pub async fn delete_assets(
    state: State<'_, AppState>,
    ids: Vec<i64>,
    strategy: String,
) -> AppResult<DeleteResult> {
    // 参数校验仍在主线程（快）
    if strategy != "remove_from_library" && strategy != "delete_file" {
        return Err(AppError::invalid_arg("非法删除策略"));
    }
    // A4-05：维护期间停止写入（删除会改动总仓内的文件与定位证据）。
    crate::commands::library_maintenance_cmd::ensure_writable(&state, "删除素材")?;

    let db = std::sync::Arc::clone(&state.db);
    let data_dir = state.data_dir.clone();

    tauri::async_runtime::spawn_blocking(move || {
        delete_assets_blocking(db, data_dir, ids, strategy)
    })
    .await
    .map_err(|e| AppError::msg(format!("删除线程异常: {e}")))?
}

/// 删除命令的锁/文件 IO 分阶段实现。
///
/// 设置页的“原始素材文件”重置需要一次性处理在库和回收站中的全部素材，
/// 复用同一实现可保证磁盘删除失败时保留对应数据库记录（B03），不会出现假删除。
fn delete_assets_blocking(
    db: std::sync::Arc<Database>,
    data_dir: PathBuf,
    ids: Vec<i64>,
    strategy: String,
) -> AppResult<DeleteResult> {
    let thumbs = ThumbnailService::new(&data_dir)?;
    let ids = {
        let conn = db.lock().map_err(|_| AppError::msg("数据库锁中毒"))?;
        let managed: std::collections::HashSet<i64> =
            assets::list_managed_ids(&conn)?.into_iter().collect();
        ids.into_iter()
            .filter(|id| managed.contains(id))
            .collect::<Vec<_>>()
    };

    // 阶段一：短锁收集待删文件路径（仅 delete_file 策略需要原文件路径）
    let paths: Vec<(i64, PathBuf)> = if strategy == "delete_file" {
        let conn = db.lock().map_err(|_| AppError::msg("数据库锁中毒"))?;
        // 删除只需要路径；不要为全库重置加载完整 Asset 与标签。批量查询
        // 避免逐个 id 发 SQL，同时保持 SQL 留在 db/ 分层。
        let by_id: std::collections::HashMap<i64, String> =
            assets::list_managed_file_paths(&conn, &ids)?
                .into_iter()
                .collect();
        ids.iter()
            .filter_map(|id| by_id.get(id).map(|path| (*id, PathBuf::from(path))))
            .collect()
    } else {
        Vec::new()
    };

    // 阶段二：锁外删磁盘文件 + 收集失败（B03：不再吞错）
    let failed_set: std::collections::HashSet<i64> = if strategy == "delete_file" {
        paths
            .iter()
            .filter_map(|(id, p)| {
                if std::fs::remove_file(p).is_err() {
                    Some(*id) // B03：记录磁盘删除失败的 id
                } else {
                    None
                }
            })
            .collect()
    } else {
        std::collections::HashSet::new()
    };

    // 阶段三：短锁写库——delete_file 只删磁盘删除成功的；remove_from_library 软删入回收站（R-22）
    let to_delete_db: Vec<i64> = if strategy == "delete_file" {
        ids.iter()
            .filter(|id| !failed_set.contains(id))
            .copied()
            .collect()
    } else {
        ids.clone()
    };
    let n = {
        let conn = db.lock().map_err(|_| AppError::msg("数据库锁中毒"))?;
        if strategy == "delete_file" {
            assets::delete(&conn, &to_delete_db)?
        } else {
            assets::soft_delete(&conn, &to_delete_db)?
        }
    };

    // 阶段四：缩略图清理——仅硬删清理；软删保留缩略图供回收站预览/恢复（R-22）
    if strategy == "delete_file" {
        for &id in &to_delete_db {
            thumbs.delete_for_asset(id);
        }
    }

    let failed_files: Vec<i64> = failed_set.into_iter().collect();
    Ok(DeleteResult {
        deleted: n,
        failed_files,
    })
}

/// 设置页“删除原始素材文件”专用入口：收集全部在库与回收站素材 id，
/// 然后复用批量硬删流程。该函数只在 settings_cmd 的 spawn_blocking 中调用，
/// 不持有数据库锁执行文件 IO。
pub fn delete_all_asset_files_for_reset(
    db: std::sync::Arc<Database>,
    data_dir: PathBuf,
) -> AppResult<DeleteResult> {
    let ids = {
        let conn = db.lock().map_err(|_| AppError::msg("数据库锁中毒"))?;
        assets::list_managed_ids(&conn)?
    };
    delete_assets_blocking(db, data_dir, ids, "delete_file".to_owned())
}

/// W2-8（② T17）：批量收藏/取消收藏。
/// M-14b 恢复：`de1fdb9` 重构时本命令与前端入口一起被删，但列/索引/迁移测试仍在
/// （PRD R-16「1-5 星评分、清空评分和收藏状态」），此处补回。
#[tauri::command]
pub fn set_favorite(state: State<AppState>, ids: Vec<i64>, favorite: bool) -> AppResult<u64> {
    let conn = lock_db(&state)?;
    assets::set_favorite(&conn, &ids, favorite)
}

/// W2-8（② T17）：批量评级（0 = 清除）
#[tauri::command]
pub fn set_rating(state: State<AppState>, ids: Vec<i64>, rating: i64) -> AppResult<u64> {
    let conn = lock_db(&state)?;
    assets::set_rating(&conn, &ids, rating)
}

/// W2-8（② T17）：批量手动旋转（0/90/180/270，写 user_rotation）
#[tauri::command]
pub fn set_user_rotation(state: State<AppState>, ids: Vec<i64>, rotation: i64) -> AppResult<u64> {
    let conn = lock_db(&state)?;
    assets::set_user_rotation(&conn, &ids, rotation)
}

/// R-22 超期回收站自动清理（启动时调用，不常驻定时器）。
///
/// A4-04：这里不再自己 `remove_file`。裸删有两个 A4-04 明确禁止的后果：
/// 一是无法证明「我删的就是计划冻结的那个文件」（同名替换会被误删），
/// 二是失败时没有任何持久记录可对账。现在统一走
/// `services::trash::purge_expired`——它与界面「永久清空」共用同一套身份
/// 复核与 `deletion_journal` 日志，只是没有调用者身份、不写 operations 收据。
///
/// 归属判定不了、文件缺失或权限拒绝的项一律保留数据库记录并逐项留痕，
/// 绝不因为「清不掉」就把记录删掉假装完成。
pub fn purge_expired_trash(
    db: &std::sync::Arc<Database>,
    data_dir: &std::path::Path,
    retention_days: i64,
) -> AppResult<()> {
    let library = {
        let conn = db.lock().map_err(|_| AppError::msg("数据库锁中毒"))?;
        match crate::db::libraries::current(&conn)? {
            Some(library) if library.health == crate::db::libraries::LibraryHealth::Ready => {
                library
            }
            // 总仓不在线时证明不了归属，整轮跳过并把原因留在日志里。
            _ => {
                tracing::warn!("回收站自动清理跳过：当前总仓不可用，无法核验归属");
                return Ok(());
            }
        }
    };
    let thumbs = ThumbnailService::new(data_dir)?;
    let mut removed_ids: Vec<i64> = Vec::new();
    let summary = crate::services::trash::purge_expired(db, &library, retention_days, &mut |id| {
        removed_ids.push(id)
    })?;
    for &id in &removed_ids {
        thumbs.delete_for_asset(id);
    }
    if summary.removed > 0
        || summary.failed > 0
        || summary.missing > 0
        || summary.unknown > 0
        || summary.skipped > 0
    {
        tracing::info!(
            removed = summary.removed,
            failed = summary.failed,
            missing = summary.missing,
            unknown = summary.unknown,
            skipped = summary.skipped,
            "回收站自动清理完成"
        );
    }
    Ok(())
}

/// 返回原始文件路径（前端 convertFileSrc 使用，禁止拼 file://）
/// B09：改为部分成功——跳过不存在的 id 而非整体 Err（删除后选中含已删 id 时复制路径不再整体失败）
#[tauri::command]
pub fn get_asset_urls(
    app: tauri::AppHandle,
    state: State<AppState>,
    ids: Vec<i64>,
) -> AppResult<Vec<String>> {
    let conn = lock_db(&state)?;
    let mut out = Vec::with_capacity(ids.len());
    for id in ids {
        match assets::get_managed(&conn, id) {
            Ok(a) => {
                allow_asset(&app, &a.file_path);
                out.push(a.file_path);
            }
            Err(_) => continue, // B09：跳过不存在的 id，不整体失败
        }
    }
    Ok(out)
}

/// 在系统文件管理器中定位文件（右键菜单「打开所在文件夹」）
/// B24：校验路径属于已入库文件，拒绝任意路径（防越权打开系统目录）
#[tauri::command]
pub fn reveal_in_folder(
    app: tauri::AppHandle,
    state: State<AppState>,
    path: String,
) -> AppResult<()> {
    // B24：校验路径属于已入库素材
    let norm = crate::utils::path::normalize_path(&path);
    {
        let conn = lock_db(&state)?;
        if assets::find_managed_by_path(&conn, &norm)?.is_none() {
            return Err(AppError::msg("路径不属于已入库素材"));
        }
    }
    use tauri_plugin_opener::OpenerExt;
    app.opener()
        .reveal_item_in_dir(&path)
        .map_err(|e| AppError::msg(format!("打开所在文件夹失败: {e}")))
}

/// 一句话描述列表（标签与分类设置页展示；描述走 FTS 模糊搜索，不参与分面精确筛选）。
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ContentDescription {
    pub asset_id: i64,
    pub file_name: String,
    pub description: String,
}

#[tauri::command]
pub fn list_content_descriptions(
    state: State<AppState>,
    limit: Option<i64>,
) -> AppResult<Vec<ContentDescription>> {
    let conn = lock_db(&state)?;
    let rows = assets::list_content_descriptions(&conn, limit.unwrap_or(200).clamp(1, 500))?;
    Ok(rows
        .into_iter()
        .map(|(asset_id, file_name, description)| ContentDescription {
            asset_id,
            file_name,
            description,
        })
        .collect())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::db::{assets, init_memory};

    #[test]
    fn reset_file_helper_deletes_existing_files_but_keeps_failed_records() {
        let conn = init_memory().unwrap();
        let db = std::sync::Arc::new(Database::new(conn));
        let data_dir = tempfile::tempdir().unwrap();
        let original = data_dir.path().join("keep-me.jpg");
        std::fs::write(&original, b"test").unwrap();
        let missing = data_dir.path().join("missing.jpg");

        let (existing_id, missing_id) = {
            let conn = db.lock().unwrap();
            conn.execute(
                "UPDATE libraries
                    SET health='ready',root_path='C:/fixture-root',root_identity='fixture-root',
                        library_epoch=lower(hex(randomblob(16)))
                  WHERE singleton=1",
                [],
            )
            .unwrap();
            let a = assets::insert(
                &conn,
                original.to_string_lossy().as_ref(),
                "keep-me.jpg",
                "jpg",
                4,
                "image/jpeg",
                1,
            )
            .unwrap();
            let b = assets::insert(
                &conn,
                missing.to_string_lossy().as_ref(),
                "missing.jpg",
                "jpg",
                0,
                "image/jpeg",
                1,
            )
            .unwrap();
            let library = crate::db::libraries::current(&conn).unwrap().unwrap();
            for id in [a, b] {
                conn.execute(
                    "UPDATE managed_asset_locations
                        SET status='verified',reason='verified',library_id=?1,library_epoch=?2,
                            relative_path=printf('asset-%d.jpg',asset_id),
                            file_identity='fixture-file',content_sha256=?3,
                            ownership_receipt='fixture-receipt'
                      WHERE asset_id=?4",
                    rusqlite::params![
                        library.library_id,
                        library.library_epoch,
                        "a".repeat(64),
                        id
                    ],
                )
                .unwrap();
            }
            (a, b)
        };

        let report =
            delete_all_asset_files_for_reset(db.clone(), data_dir.path().to_path_buf()).unwrap();
        assert_eq!(report.deleted, 1);
        assert_eq!(report.failed_files, vec![missing_id]);
        assert!(!original.exists());
        let conn = db.lock().unwrap();
        assert!(assets::get(&conn, existing_id).is_err());
        assert!(assets::get(&conn, missing_id).is_ok());
    }
}
