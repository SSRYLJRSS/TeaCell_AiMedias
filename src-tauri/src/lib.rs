//! 茶馆AI素材管理 —— Tauri 应用入口（薄壳）。
//! 业务逻辑位于零 Tauri 依赖的 `teacell-core`；本文件只负责窗口、协议、
//! 事件适配与命令注册。

pub mod commands;
pub mod host;

// Backwards-compatible re-exports for existing probe examples and integration helpers.
pub use teacell_core::{contracts, db, error, observability, services, state, usecases, utils};

use std::sync::Arc;

use tauri::{Emitter, Manager};

use teacell_core::bootstrap;
use teacell_core::state::AppState;

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let startup = bootstrap::prepare_startup();
    let scope_dir = startup.data_dir;
    let state = startup.state;
    // WorkerGuard 必须绑定 run() 栈生命周期。
    let _log_guard = startup.log_guard;

    tauri::Builder::default()
        .manage(Arc::clone(&state))
        .setup(move |app| {
            let host = crate::host::build_host(app.handle());
            app.manage(host.clone());
            let agent_state = app.state::<Arc<AppState>>();
            let agent_app = app.handle().clone();
            agent_state.agent_runtime.configure_for_host(
                &host,
                &scope_dir,
                Arc::clone(&agent_state.db),
                Arc::clone(&agent_state.library_maintenance),
                Arc::new(move |frame| {
                    let _ = agent_app.emit("agent-host-event", frame);
                }),
            );
            let thumbs_dir = scope_dir.join("thumbnails");
            let previews_dir = scope_dir.join("previews");
            let proxies_dir = scope_dir.join("proxies");
            for directory in [&thumbs_dir, &previews_dir, &proxies_dir] {
                if let Err(error) = app.asset_protocol_scope().allow_directory(directory, true) {
                    let _ = error;
                }
            }
            bootstrap::spawn_startup_maintenance(agent_state.inner());
            Ok(())
        })
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_fs::init())
        .plugin(tauri_plugin_shell::init())
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_store::Builder::new().build())
        .invoke_handler(tauri::generate_handler![
            // 素材
            commands::list_assets,
            commands::list_asset_ids,
            // A3-08：把当前选择做成不可变快照，供交接与「本次结果视图」复用
            commands::snapshot_selection,
            commands::summary_selection,
            commands::page_selection,
            // A1-03：目录授权和受控资源句柄
            commands::pick_directory_grant,
            commands::list_directory_grants,
            commands::reissue_directory_grant,
            commands::revoke_directory_grant,
            commands::revoke_all_directory_grants,
            commands::page_authorized_directory,
            // A1-04：计划审核与操作查询
            commands::list_pending_plans,
            commands::approve_plan,
            commands::reject_plan,
            commands::get_operation,
            commands::cancel_operation,
            commands::resume_operation,
            commands::list_operation_recovery,
            // A4-02：已批准操作的显式执行入口
            commands::start_operation,
            // A1-06：会话索引与持久工作台草稿
            commands::create_conversation,
            commands::list_conversations,
            commands::get_conversation,
            commands::rename_conversation,
            commands::set_conversation_pinned,
            commands::touch_conversation_activity,
            commands::set_conversation_archived,
            commands::delete_conversation,
            commands::save_conversation_draft,
            commands::attach_conversation_asset,
            commands::link_conversation,
            commands::get_conversation_work,
            // A3-01：Rust-owned, offline-only Pi Host lifecycle/protocol.
            commands::agent_host_start,
            commands::agent_host_open_conversation,
            commands::agent_host_send,
            commands::agent_host_conversation_history,
            commands::agent_host_cancel_run,
            commands::agent_host_close_conversation,
            commands::get_agent_model_proxy,
            commands::set_agent_model_proxy,
            // A2-01：导入准备计划（扫描/检查与正式入库分离）
            commands::prepare_import,
            commands::cancel_prepare_import,
            commands::get_import_plan,
            commands::get_import_plan_preview_paths,
            commands::get_import_result,
            commands::get_import_result_assets,
            commands::verify_import_plan,
            commands::confirm_import,
            commands::pick_files,
            // 一句话描述列表（标签设置页展示）
            commands::list_content_descriptions,
            commands::list_metadata_facets,
            commands::get_numeric_domains,
            commands::get_asset,
            commands::delete_assets,
            // A4-03：回收站恢复迁到 commands::restore_assets（逐项核验）
            // W2-8：收藏/评级/手动旋转（② T17）
            commands::set_favorite,
            commands::set_rating,
            commands::set_user_rotation,
            commands::dedup_scan,
            commands::dedup_scan_similar,
            commands::dedup_cancel_scan,
            commands::get_asset_urls,
            commands::reveal_in_folder,
            // 媒体元数据回填（指导书 §7.5）
            commands::rescan_asset_metadata,
            commands::cancel_media_refill,
            // FB2-08：算法色板回算（独立的 rescan_*）
            commands::rescan_asset_palette,
            commands::rescan_palette_colors,
            // V18：GPS 定位 + 视频拍摄时间存量回填（独立的 rescan_*）
            commands::rescan_asset_geo_taken,
            // W1-4：图片宽高存量回填（RAW 分辨率修复）
            commands::rescan_image_dimensions,
            // W5d：感知哈希存量回填
            commands::rescan_asset_phash,
            // FB4-03：色板状态查询 + 定向补丁（设置页状态行 / 局部同步）
            commands::get_palette_status,
            commands::get_asset_palette_patches,
            // 视频兼容代理（指导书 §8.3）
            commands::ensure_video_proxy,
            commands::get_video_proxy_status,
            commands::cancel_video_proxy,
            commands::clear_video_proxy,
            commands::video_proxy_cache_stats,
            commands::clear_all_video_proxies,
            // 超级搜索
            commands::ai_parse_search_query,
            commands::cancel_ai_search,
            // C-2：AST 命中诊断（U-6 界面数据前提）
            commands::diagnose_search_plan_cmd,
            // Phase 2 §4.1：plan 列表分页 + 全选 ID（B2 同源）
            commands::list_assets_by_plan,
            commands::list_asset_ids_by_plan,
            // 入库
            commands::inspect_import,
            commands::preview_rename,
            commands::open_file_external,
            // A2-03：GUI-only, receipt-backed handling of historical external assets.
            commands::list_legacy_assets,
            commands::list_unlinked_legacy_assets,
            commands::prepare_legacy_unlink,
            commands::prepare_legacy_copy_back,
            // A4-06：批量处置（逐条仍走同一收据协议）
            commands::prepare_legacy_unlink_batch,
            commands::prepare_legacy_copy_back_batch,
            commands::confirm_legacy_resolutions_batch,
            commands::cancel_legacy_asset_resolution,
            commands::confirm_legacy_asset_resolution,
            commands::reopen_unlinked_legacy_asset,
            // 标签
            commands::list_tags,
            commands::list_tag_facets,
            commands::list_all_tag_facets,
            commands::create_tag_facet,
            commands::save_tag_facet,
            // W2-2/W2-3：合并编辑 + 级联删除（分面契约）
            commands::update_tag_facet,
            commands::delete_tag_facet,
            commands::reorder_tag_facets,
            commands::deactivate_tag_facet,
            commands::restore_tag_facet,
            commands::get_tag_facet_impact,
            commands::list_tags_by_facet,
            commands::list_tag_governance,
            // V24（Phase 7-3/7-6）：数值分面 —— 手工赋值/清值/读值 + tag→number 转换
            commands::set_facet_number,
            commands::clear_facet_number,
            commands::get_facet_number,
            commands::get_facet_numbers,
            commands::convert_facet_kind,
            commands::set_facet_kind,
            commands::scan_duplicate_tags,
            commands::search_tag_candidates,
            commands::create_canonical_tag,
            commands::add_tag_alias,
            commands::create_tag,
            commands::update_tag,
            commands::delete_tag,
            commands::deactivate_tag,
            commands::tag_merge,
            commands::merge_tags_preserve_alias,
            commands::assign_tags,
            commands::remove_tags,
            commands::get_asset_tags,
            commands::tag_recent_ops,
            commands::tag_undo_batch,
            // F2-e：数据完整性（冲突预检 + 约束能力状态 + apply + facet 一致性）
            commands::detect_tag_constraints_conflicts,
            commands::list_tag_constraint_features,
            commands::apply_tag_constraints,
            commands::check_terms_facet_consistency,
            // 缩略图
            commands::get_thumbnail,
            commands::clear_thumbnail_cache,
            commands::get_preview,
            // 导出
            commands::export_local_files,
            commands::export_csv_manifest,
            commands::list_export_tasks,
            commands::export_report,
            commands::cancel_export,
            // 库内分库移动（A4-02）
            commands::list_move_targets,
            commands::move_assets,
            // 回收站与恢复（A4-03 / A4-04）
            commands::list_trash,
            commands::trash_retention,
            commands::restore_assets,
            commands::empty_trash,
            // 总仓维护（A4-05）：软件迁移 / 重新定位 / 维护态 / 收尾
            commands::preflight_library_migration,
            commands::library_task_impact,
            commands::start_library_migration,
            commands::cancel_library_migration,
            commands::library_maintenance_status,
            commands::library_migration_report,
            commands::resume_library_migration,
            // 个人常用流程（A4-07）：草稿提取 / 建版本 / 重命名 / 停用 / 管理列表
            commands::draft_workflow_from_operation,
            commands::workflow_step_catalog,
            // 个人常用流程（A4-08）：每次实例化为新计划 + 统一审批
            commands::prepare_workflow_instance,
            commands::run_workflow_instance,
            commands::workflow_run_instance_report,
            commands::cancel_workflow_instance,
            commands::create_workflow,
            commands::update_workflow,
            commands::rename_workflow,
            commands::set_workflow_archived,
            commands::list_workflows,
            commands::get_workflow,
            commands::workflow_for_plan,
            // AI 打标
            commands::ai_create_batch,
            commands::ai_prepare_batch,
            commands::ai_prepare_import_batch,
            commands::ai_submit_tagging_plan,
            commands::ai_start_tagging,
            commands::ai_cancel_batch,
            commands::ai_list_batches,
            commands::ai_list_suggestions,
            commands::ai_list_suggestion_items,
            commands::ai_list_new_word_candidates,
            commands::ai_decide_suggestion_item,
            commands::ai_confirm_suggestion,
            commands::ai_reject_suggestion,
            commands::ai_restore_suggestion,
            commands::ai_confirm_all,
            commands::ai_apply_tags,
            // Ollama 一键配置（方案 A2）+ 一键安装（方案 A3）
            commands::ollama_ping,
            commands::ollama_probe_hardware,
            commands::ollama_pull,
            commands::ollama_open_download_page,
            commands::ollama_install_status,
            commands::ollama_installer_cache_info,
            commands::ollama_download_install,
            commands::ollama_cancel_install,
            commands::ollama_start_service,
            commands::ollama_runtime_status,
            commands::ollama_stop_service,
            commands::ollama_remove_installer,
            // 下载源自选/测速（改造方案）
            commands::ollama_list_sources,
            commands::ollama_probe_sources,
            commands::ollama_add_custom_source,
            commands::ollama_remove_custom_source,
            // 本地打标：模型管理（列表/删除/目录）
            commands::ollama_list_local_models,
            commands::ollama_delete_model,
            commands::ollama_model_dir,
            commands::ollama_open_model_dir,
            // 平台能力（三端复核 R0）
            commands::get_platform_capabilities,
            // 设置
            commands::get_settings,
            commands::save_settings,
            // A5-01：本机外部接入（MCP）。只由可信设置界面调用，
            // 外部客户端无法创建、扩权或撤销自己的配对。
            commands::mcp_bridge_status,
            commands::set_mcp_bridge_enabled,
            commands::create_mcp_pairing,
            commands::update_mcp_pairing,
            commands::revoke_mcp_pairing,
            commands::get_data_dir,
            commands::open_data_dir,
            // W0-9：设置页「关于」打开日志目录（tracing-appender 滚动文件）
            commands::open_logs_dir,
            commands::open_help_page,
            commands::get_help_page_url,
            commands::open_project_page,
            commands::get_project_page_url,
            commands::open_license_page,
            commands::get_license_page_url,
            commands::open_author_page,
            commands::get_author_page_url,
            commands::open_feedback_page,
            commands::get_feedback_page_url,
            commands::open_agnes_api_key_docs,
            // 前端异常与关键事件回传统一 tracing 文件
            commands::log_frontend,
            commands::export_diagnostics,
            commands::reset_app_data,
            // W5c：数据库备份/恢复
            commands::backup_db,
            commands::restore_db,
            commands::save_file,
            commands::pick_folder_for_migration,
            // AI 连接档案 + 用途绑定（指导书 §6.3/§4.4）
            commands::list_ai_connections,
            commands::save_ai_connection,
            commands::delete_ai_connection,
            commands::set_ai_usage_binding,
            commands::get_ai_usage_bindings,
            commands::get_super_search_service_resolution,
            commands::get_legacy_active_profile,
            commands::test_ai_connection,
            commands::discover_ai_models,
        ])
        .build(tauri::generate_context!())
        .expect("error while building tauri application")
        .run(move |app_handle, event| {
            if let tauri::RunEvent::ExitRequested { .. } | tauri::RunEvent::Exit = event {
                if let Some(state) = app_handle.try_state::<Arc<AppState>>() {
                    bootstrap::shutdown(state.inner());
                }
            }
        });
}
