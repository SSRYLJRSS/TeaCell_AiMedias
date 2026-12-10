//! 视频兼容代理命令（指导书 §8.3）：按需生成平台兼容代理、查询状态、取消、清理。
//! 生成在 spawn_blocking（不阻塞 UI 主线程）；转码为单 ffmpeg 子进程并带超时 + 取消。

use std::sync::atomic::AtomicBool;
use std::sync::Arc;

use tauri::State;

use crate::db::video_proxy::VideoProxy;
use crate::error::{AppError, AppResult};
use crate::services::{video, video_proxy};
use crate::state::AppState;

fn resolve_variant(variant: Option<String>) -> AppResult<(String, video::ProxyVariant)> {
    let variant =
        variant.unwrap_or_else(|| crate::services::platform::preferred_video_proxy().to_string());
    let parsed = video::ProxyVariant::parse(&variant)?;
    Ok((variant, parsed))
}

fn lock_db(state: &AppState) -> AppResult<crate::state::DbConnectionGuard<'_>> {
    state.db.lock().map_err(|_| AppError::msg("数据库锁中毒"))
}

#[tauri::command]
pub async fn ensure_video_proxy(
    state: State<'_, AppState>,
    asset_id: i64,
    variant: Option<String>,
) -> AppResult<VideoProxy> {
    let (variant, parsed_variant) = resolve_variant(variant)?;
    let db = Arc::clone(&state.db);
    let proxy_dir = state.data_dir.join("proxies");
    let key = format!("{asset_id}:{variant}");
    let proxy_cancel_reg = Arc::clone(&state.video_proxy_cancel);
    // F07-03：同 key 并发 ensure 复用同一取消标志（而不是各自新建覆盖注册表），
    // 否则后到者覆盖后，cancel_video_proxy 可能只取消到错误的那个标志。
    let cancel = {
        let mut m = proxy_cancel_reg
            .lock()
            .map_err(|_| AppError::msg("取消注册表锁中毒"))?;
        match m.get(&key) {
            Some(existing) => Arc::clone(existing),
            None => {
                let flag = Arc::new(AtomicBool::new(false));
                m.insert(key.clone(), Arc::clone(&flag));
                flag
            }
        }
    };

    tauri::async_runtime::spawn_blocking(move || -> AppResult<VideoProxy> {
        let r = video_proxy::get_or_create_proxy(
            &db,
            &proxy_dir,
            asset_id,
            &variant,
            &cancel,
            video::ffmpeg_tool_fingerprint,
            move |src, tmp, c| video::transcode_variant(src, tmp, parsed_variant, Some(c)),
        );
        // 收尾清理取消标志：仅当没有其它并发 ensure 仍共享同一标志时才移除
        // （引用计数 = 注册表 1 + 各自闭包；>2 说明还有别的调用者在用）。
        if let Ok(mut m) = proxy_cancel_reg.lock() {
            let removable = m
                .get(&key)
                .map(|f| Arc::ptr_eq(f, &cancel) && Arc::strong_count(&cancel) <= 2)
                .unwrap_or(false);
            if removable {
                m.remove(&key);
            }
        } else {
            tracing::error!("视频代理取消注册表锁中毒，{key} 未清理");
        }
        r
    })
    .await
    .map_err(|e| AppError::msg(format!("代理线程异常: {e}")))?
}

/// 查询代理状态（不触发生成）。
#[tauri::command]
pub fn get_video_proxy_status(
    state: State<AppState>,
    asset_id: i64,
    variant: Option<String>,
) -> AppResult<Option<VideoProxy>> {
    let conn = lock_db(&state)?;
    crate::db::assets::get_managed(&conn, asset_id)?;
    let (variant, _) = resolve_variant(variant)?;
    crate::db::video_proxy::get(&conn, asset_id, &variant)
}

/// 取消正在生成的代理。
#[tauri::command]
pub fn cancel_video_proxy(
    state: State<AppState>,
    asset_id: i64,
    variant: Option<String>,
) -> AppResult<()> {
    let (variant, _) = resolve_variant(variant)?;
    let key = format!("{asset_id}:{variant}");
    let m = state
        .video_proxy_cancel
        .lock()
        .map_err(|_| AppError::msg("取消注册表锁中毒"))?;
    if let Some(flag) = m.get(&key) {
        flag.store(true, std::sync::atomic::Ordering::Relaxed);
    }
    Ok(())
}

/// 清理某个素材的代理缓存（不影响原文件）。
#[tauri::command]
pub fn clear_video_proxy(state: State<AppState>, asset_id: i64) -> AppResult<()> {
    let proxy_dir = state.data_dir.join("proxies");
    video_proxy::delete_proxy_for_asset(&state.db, &proxy_dir, asset_id)
}

/// 代理缓存统计（§6.7「视频代理缓存：占用、数量」）：ready 文件数、磁盘占用字节。
#[tauri::command]
pub fn video_proxy_cache_stats(state: State<AppState>) -> AppResult<(i64, u64)> {
    let proxy_dir = state.data_dir.join("proxies");
    video_proxy::proxy_cache_stats(&state.db, &proxy_dir)
}

/// 清理全部视频代理缓存（不影响原文件）。返回删除的文件数。
#[tauri::command]
pub fn clear_all_video_proxies(state: State<AppState>) -> AppResult<u64> {
    let proxy_dir = state.data_dir.join("proxies");
    video_proxy::clear_all_proxies(&state.db, &proxy_dir)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn omitted_proxy_variant_uses_platform_capability() {
        let (name, parsed) = resolve_variant(None).unwrap();
        let expected = crate::services::platform::preferred_video_proxy();
        assert_eq!(name, expected);
        assert_eq!(parsed, video::ProxyVariant::parse(expected).unwrap());
        assert_eq!(
            name,
            if cfg!(target_os = "linux") {
                "vp8_webm"
            } else {
                "h264_mp4"
            }
        );
    }

    #[test]
    fn invalid_explicit_proxy_variant_is_rejected() {
        assert!(resolve_variant(Some("h265_hevc".into())).is_err());
    }
}
