import 'package:flutter_test/flutter_test.dart' hide isUnsupportedError;
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_models.dart';

void main() {
  group('总仓维护 / 迁移模型', () {
    test('LibraryMaintenanceStatus.active 原样取自后端，不从迁移阶段推断', () {
      final LibraryMaintenanceStatus activeWithoutMigration =
          LibraryMaintenanceStatus.fromJson(<String, Object?>{
            'active': true,
            'reason': '迁移收尾未完成，等待 reconcile_startup',
            'migration': null,
          });
      expect(activeWithoutMigration.active, isTrue);
      expect(activeWithoutMigration.migration, isNull);
      expect(
        activeWithoutMigration.reasonLabel,
        '迁移收尾未完成，等待 reconcile_startup',
      );

      final LibraryMaintenanceStatus inactiveWithMigration =
          LibraryMaintenanceStatus.fromJson(<String, Object?>{
            'active': false,
            'reason': '',
            'migration': <String, Object?>{'runId': 'r1', 'phase': 'switched'},
          });
      // 后端说已释放就是已释放；界面绝不因为 phase == switched 自行加锁。
      expect(inactiveWithMigration.active, isFalse);
      expect(inactiveWithMigration.migration?.phase, 'switched');
      expect(inactiveWithMigration.reasonLabel, '总仓维护进行中');
    });

    test('MigrationReport 阶段判断与 outcome_unknown 不列入失败/已核验', () {
      final MigrationReport report = MigrationReport.fromJson(<String, Object?>{
        'runId': 'run_9',
        'kind': 'migrate',
        'phase': 'cleaning',
        'sourceRoot': r'D:\old',
        'targetRoot': r'E:\new',
        'totalItems': 4,
        'verifiedItems': 2,
        'failedItems': 1,
        'errorCode': null,
        'items': <Object?>[
          <String, Object?>{
            'itemId': 'i1',
            'relativePath': 'a.jpg',
            'byteSize': 10,
            'state': 'verified',
          },
          <String, Object?>{
            'itemId': 'i2',
            'relativePath': 'b.jpg',
            'byteSize': 20,
            'state': 'outcome_unknown',
            'errorCode': 'INTERRUPTED',
          },
          <String, Object?>{
            'itemId': 'i3',
            'relativePath': 'c.jpg',
            'byteSize': 30,
            'state': 'failed',
            'errorCode': 'CHECKSUM_MISMATCH',
          },
        ],
      });
      expect(report.isResumable, isTrue);
      expect(report.isInProgress, isFalse);
      expect(report.needsFreshRun, isFalse);
      expect(
        report.unresolvedItems.map((MigrationItem i) => i.itemId),
        <String>['i2'],
      );
      expect(report.unresolvedItems.single.isFailed, isFalse);
      expect(report.unresolvedItems.single.isOutcomeUnknown, isTrue);
      expect(migrationPhaseLabel('cleaning'), '收尾中');
      expect(migrationPhaseLabel('switched'), '已切换定位，待收尾');
      expect(migrationItemErrorLabel(report.unresolvedItems.single), '被中断');
      expect(
        migrationNextStepHint(report, report.failedItems),
        contains('不要新建一次迁移'),
      );
    });

    test('preparing / copying 为进行中，failed / aborted 需要新的一次运行', () {
      MigrationReport phase(String value) => MigrationReport.fromJson(
        <String, Object?>{'runId': 'r', 'kind': 'relocate', 'phase': value},
      );
      expect(phase('preparing').isInProgress, isTrue);
      expect(phase('preparing').isResumable, isFalse);
      expect(phase('copying').isInProgress, isTrue);
      expect(phase('switched').isResumable, isTrue);
      expect(phase('cleaning').isResumable, isTrue);
      expect(phase('failed').needsFreshRun, isTrue);
      expect(phase('aborted').needsFreshRun, isTrue);
      expect(phase('completed').isInProgress, isFalse);
      expect(phase('completed').isResumable, isFalse);
    });

    test('MigrationPreflight 解析任务影响与警告', () {
      final MigrationPreflight preflight = MigrationPreflight.fromJson(
        <String, Object?>{
          'runId': 'pf1',
          'kind': 'relocate',
          'libraryId': 'lib',
          'sourceRoot': r'D:\old',
          'targetRoot': r'E:\new',
          'totalItems': 7,
          'totalBytes': 2048,
          'targetFreeBytes': 4096,
          'notes': <Object?>['源目录保持不变'],
          'warnings': <Object?>[
            <String, Object?>{'code': 'SPACE_LOW', 'message': '空间偏小'},
          ],
          'impact': <String, Object?>{
            'runningOperations': 2,
            'pendingAiBatches': 1,
            'importRunning': true,
            'refillRunning': false,
            'runningExports': 3,
            'blocking': true,
            'messages': <Object?>['还有 2 个操作未结束', '迁移期间暂停写入'],
          },
        },
      );
      expect(preflight.kind, 'relocate');
      expect(preflight.totalItems, 7);
      expect(preflight.targetFreeBytes, 4096);
      expect(preflight.warnings.single.code, 'SPACE_LOW');
      expect(preflight.impact.blocking, isTrue);
      expect(preflight.impact.isBlockerMessage(0), isTrue);
      // 最后一条是“暂停写入”的说明，不作阻塞项高亮。
      expect(preflight.impact.isBlockerMessage(1), isFalse);
    });

    test('formatBytes 与 formatPercent 边界', () {
      expect(formatBytes(null), '0 B');
      expect(formatBytes(0), '0 B');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(2048), '2.0 KiB');
      expect(formatBytes(1024 * 1024 * 3), '3.0 MiB');
      expect(formatPercent(null), '--');
      expect(formatPercent(0.426), '43%');
      expect(formatPercent(2.0), '100%');
      expect(formatPercent(double.nan), '--');
    });
  });

  group('AI 连接 / 绑定模型', () {
    test('凭据三态文案且永不包含明文密钥', () {
      AiConnection conn(String status, {bool hasKey = false}) =>
          AiConnection.fromJson(<String, Object?>{
            'id': 'c1',
            'name': '服务',
            'deployment': 'cloud',
            'protocol': 'openai_chat',
            'baseUrl': 'https://api.example.com/v1',
            'model': 'gpt-4o-mini',
            'hasKey': hasKey,
            'credentialStatus': status,
            'credentialMessage': '系统凭据不可读，请重新填写密钥',
            'enabled': true,
          });
      expect(conn('configured', hasKey: true).credentialLabel, '密钥已配置');
      expect(conn('missing').credentialLabel, '未配置密钥');
      expect(conn('unavailable').credentialLabel, '密钥不可用');
      expect(conn('missing').isUsableForBinding, isFalse);
      expect(conn('configured', hasKey: true).isUsableForBinding, isTrue);
      expect(conn('configured', hasKey: true).isCloud, isTrue);
      expect(conn('configured', hasKey: true).protocolLabel, 'OpenAI 兼容');
      expect(
        AiConnection.fromJson(<String, Object?>{
          'deployment': 'local',
          'protocol': 'anthropic_messages',
        }).protocolLabel,
        'Anthropic Messages',
      );
      expect(
        AiConnection.fromJson(<String, Object?>{
          'deployment': 'local',
          'protocol': 'openai_chat',
        }).isUsableForBinding,
        isTrue,
      );
    });

    test('AiUsageBindings 按用途读写且互不影响', () {
      const AiUsageBindings initial = AiUsageBindings(
        superSearch: 'c1',
        tagging: null,
        agent: null,
      );
      final AiUsageBindings updated = initial.withUsage('tagging', 'c2');
      expect(updated.superSearch, 'c1');
      expect(updated.tagging, 'c2');
      expect(updated.forUsage('agent'), isNull);
      expect(updated.withUsage('tagging', null).tagging, isNull);
      expect(updated.withUsage('unknown', 'x').superSearch, 'c1');
      expect(
        AiUsageBindings.fromJson(<String, Object?>{
          'super_search': 'c9',
          'tagging': '',
          'agent': 'c3',
        }).forUsage('tagging'),
        isNull,
      );
    });

    test('SuperSearchServiceResolution：显式失效失败关闭不显示为可用', () {
      final SuperSearchServiceResolution ready =
          SuperSearchServiceResolution.fromJson(<String, Object?>{
            'ready': true,
            'source': 'explicitBinding',
            'connectionId': 'c1',
            'name': '我的在线服务',
            'model': 'gpt-4o-mini',
            'deployment': 'cloud',
          });
      expect(ready.isExplicitBinding, isTrue);
      expect(ready.effectiveLabel, '我的在线服务 · gpt-4o-mini（在线）');

      final SuperSearchServiceResolution failed =
          SuperSearchServiceResolution.fromJson(<String, Object?>{
            'ready': false,
            'source': 'explicitBinding',
            'message': '显式绑定的服务不存在',
          });
      expect(failed.isExplicitBinding, isTrue);
      expect(failed.effectiveLabel, '显式绑定的服务不存在');
    });

    test('AiConnectionTestResult.summary 含状态码/耗时/信息', () {
      const AiConnectionTestResult ok = AiConnectionTestResult(
        ok: true,
        statusCode: 200,
        latencyMs: 42,
        protocol: 'openai_chat',
        model: 'gpt-4o-mini',
        message: '',
      );
      expect(ok.summary, '连接成功 · HTTP 200 · 42ms · 可用');
      const AiConnectionTestResult fail = AiConnectionTestResult(
        ok: false,
        statusCode: null,
        latencyMs: 3010,
        protocol: 'anthropic_messages',
        model: '',
        message: '超时',
      );
      expect(fail.summary, '连接失败 · 3010ms · 超时');
    });
  });

  group('Ollama 模型', () {
    test('拉取 / 安装进度比例与阶段文案', () {
      final OllamaPullProgress pull = OllamaPullProgress.fromJson(
        <String, Object?>{
          'model': 'qwen2.5vl:7b',
          'status': 'pulling',
          'total': 200,
          'completed': 50,
          'done': false,
        },
      );
      expect(pull.fraction, 0.25);
      expect(pull.done, isFalse);
      expect(
        OllamaPullProgress.fromJson(<String, Object?>{'total': 0}).fraction,
        isNull,
      );

      final OllamaInstallProgress install = OllamaInstallProgress.fromJson(
        <String, Object?>{
          'phase': 'install',
          'downloaded': 10,
          'total': 40,
          'sourceId': 'official',
        },
      );
      expect(install.phaseLabel, '安装中');
      expect(install.fraction, 0.25);
      expect(
        const OllamaInstallProgress(
          phase: 'verify',
          downloaded: 0,
          total: 0,
          speedBps: 0,
          sourceIdx: 0,
          sourceId: '',
        ).phaseLabel,
        '校验中',
      );
    });

    test('OllamaRuntimeStatus 解析所有权与 PID', () {
      final OllamaRuntimeStatus owned = OllamaRuntimeStatus.fromJson(
        <String, Object?>{
          'ownership': <String, Object?>{
            'kind': 'appOwned',
            'detail': <String, Object?>{'pid': 1234},
          },
        },
      );
      expect(owned.ownership, 'appOwned');
      expect(owned.pid, 1234);
      final OllamaRuntimeStatus external = OllamaRuntimeStatus.fromJson(
        <String, Object?>{
          'ownership': <String, Object?>{'kind': 'external'},
        },
      );
      expect(external.ownership, 'external');
      expect(external.pid, isNull);
      expect(
        OllamaRuntimeStatus.fromJson(<String, Object?>{}).ownership,
        'none',
      );
    });
  });

  group('MCP 模型', () {
    test('默认只选查询类能力，不漏出写入能力', () {
      final McpBridgeStatus status = McpBridgeStatus.fromJson(<String, Object?>{
        'publishable': <Object?>[
          <String, Object?>{
            'capability': 'assets.search',
            'toolName': 'tea_assets_search',
            'access': 'query',
            'description': '',
            'publishable': true,
          },
          <String, Object?>{
            'capability': 'operations.get',
            'toolName': 'tea_operations_get',
            'access': 'query',
            'description': '',
            'publishable': true,
          },
          <String, Object?>{
            'capability': 'assets.trash.submit',
            'toolName': 'tea_assets_trash_submit',
            'access': 'submit',
            'description': '',
            'publishable': true,
          },
        ],
      });
      expect(status.defaultSelection, <String>[
        'assets.search',
        'operations.get',
      ]);
      expect(
        status.orderCapabilities(<String>[
          'assets.trash.submit',
          'assets.search',
          'unknown',
        ]),
        <String>['assets.search', 'assets.trash.submit', 'unknown'],
      );
    });

    test('effectiveMcpPublishable 永不发布 approve / resume / trash.empty.*', () {
      final McpBridgeStatus status = McpBridgeStatus.fromJson(<String, Object?>{
        'platformSupported': true,
        'publishable': <Object?>[
          <String, Object?>{
            'capability': 'assets.search',
            'toolName': 't1',
            'access': 'query',
            'description': '',
            'publishable': true,
          },
          <String, Object?>{
            'capability': 'plans.approve',
            'toolName': 't2',
            'access': 'submit',
            'description': '',
            'publishable': true,
          },
          <String, Object?>{
            'capability': 'operations.resume',
            'toolName': 't3',
            'access': 'submit',
            'description': '',
            'publishable': true,
          },
          <String, Object?>{
            'capability': 'trash.empty.all',
            'toolName': 't4',
            'access': 'submit',
            'description': '',
            'publishable': true,
          },
          <String, Object?>{
            'capability': 'assets.trash.submit',
            'toolName': 't5',
            'access': 'submit',
            'description': '',
            'publishable': false,
          },
        ],
      });
      expect(
        effectiveMcpPublishable(status).map((McpCapability c) => c.capability),
        <String>['assets.search'],
      );
      expect(isNeverPublishableMcpCapability('plans.approve'), isTrue);
      expect(isNeverPublishableMcpCapability('operations.resume'), isTrue);
      expect(isNeverPublishableMcpCapability('trash.empty.preview'), isTrue);
      expect(isNeverPublishableMcpCapability('assets.trash.submit'), isFalse);

      // publishable 缺省时使用冻结契约回退列表，默认仍是查询类。
      final McpBridgeStatus sparse = McpBridgeStatus.fromJson(<String, Object?>{
        'enabled': false,
      });
      expect(sparse.platformSupported, isTrue);
      expect(sparse.defaultSelection, <String>[
        'assets.search',
        'operations.get',
      ]);
      expect(
        effectiveMcpPublishable(sparse).map((McpCapability c) => c.capability),
        <String>['assets.search', 'operations.get', 'assets.trash.submit'],
      );
    });
  });

  group('重置选择 / 报告', () {
    test('确认短语只在涉及删除原始文件或全选时要求', () {
      const ResetSelection none = ResetSelection();
      expect(none.requiredPhrase, isNull);
      expect(none.destructive, isFalse);
      expect(none.any, isFalse);

      const ResetSelection assetsOnly = ResetSelection(assets: true);
      expect(assetsOnly.requiredPhrase, isNull);
      expect(assetsOnly.destructive, isFalse);
      expect(assetsOnly.any, isTrue);

      const ResetSelection files = ResetSelection(assetFiles: true);
      expect(files.requiredPhrase, '删除原文件');
      expect(files.destructive, isTrue);

      final ResetSelection all = ResetSelection.all();
      expect(all.allSelected, isTrue);
      expect(all.requiredPhrase, '恢复出厂设置');
      expect(all.destructive, isTrue);
    });

    test('clearsUiPrefs 仅覆盖偏好 / 搜索状态 / 标签三类', () {
      expect(const ResetSelection(preferences: true).clearsUiPrefs, isTrue);
      expect(const ResetSelection(searchState: true).clearsUiPrefs, isTrue);
      expect(const ResetSelection(tags: true).clearsUiPrefs, isTrue);
      expect(const ResetSelection(assets: true).clearsUiPrefs, isFalse);
      expect(const ResetSelection(caches: true).clearsUiPrefs, isFalse);
      expect(const ResetSelection(logs: true).clearsUiPrefs, isFalse);
    });

    test('toJson 固定 10 个字段且 copyWith 不丢其他字段', () {
      final ResetSelection sel = const ResetSelection(
        assets: true,
        tags: true,
      ).copyWith(preferences: true);
      expect(sel.assets, isTrue);
      expect(sel.tags, isTrue);
      expect(sel.preferences, isTrue);
      expect(sel.assetFiles, isFalse);
      final Map<String, Object?> json = sel.toJson();
      expect(json.keys.toSet(), <String>{
        'assets',
        'assetFiles',
        'exportTasks',
        'tags',
        'aiTasks',
        'aiConnections',
        'preferences',
        'searchState',
        'caches',
        'logs',
      });
      expect(json['assets'], isTrue);
      expect(json['logs'], isFalse);
    });

    test('ResetReport.summary 如实列出失败项与清理数量', () {
      final ResetReport report = ResetReport.fromJson(<String, Object?>{
        'assetsDeleted': 3,
        'assetFilesDeleted': 2,
        'assetFilesFailed': 1,
        'tagsDeleted': 4,
        'preferencesReset': true,
        'searchStateReset': true,
      });
      final String summary = report.summary;
      expect(summary, startsWith('重置完成：已清除'));
      expect(summary, contains('素材 3 条'));
      expect(summary, contains('原始文件删除失败 1 个（记录已保留）'));
      expect(summary, contains('标签 4 条'));
      expect(summary, contains('设置已恢复默认'));
      expect(summary, contains('搜索条件已清除'));
      expect(
        const ResetReport(
          assetsDeleted: 0,
          assetFilesDeleted: 0,
          assetFilesFailed: 0,
          exportTasksDeleted: 0,
          tagsDeleted: 0,
          aiTasksDeleted: 0,
          connectionsDeleted: 0,
          preferencesReset: false,
          searchStateReset: false,
          cacheFilesDeleted: 0,
          logFilesDeleted: 0,
        ).summary,
        '重置完成：所选数据本来就是空的',
      );
    });
  });

  group('错误码文案（按 TeaAppError.code 判别）', () {
    test('维护门 / 撤销 / 平台不支持 / 冲突 / 未找到 / 参数无效 / 取消', () {
      expect(
        describeSettingsError(
          const BridgeFailure(code: 'MAINTENANCE_ACTIVE', message: '迁移进行中'),
        ),
        '总仓维护中（MAINTENANCE_ACTIVE）：迁移进行中',
      );
      expect(
        describeSettingsError(
          const TeaAppError(
            code: 'PAIRING_REVOKED',
            message: '配对已撤销',
            requestId: 'r',
            durationMs: 1,
          ),
        ),
        '配对已撤销（PAIRING_REVOKED）：配对已撤销',
      );
      expect(
        describeSettingsError(
          const BridgeFailure(code: 'UNSUPPORTED', message: '仅 Windows'),
        ),
        '当前平台不支持（UNSUPPORTED）：仅 Windows',
      );
      expect(
        describeSettingsError(
          const BridgeFailure(code: 'CONFLICT', message: '名称重复'),
        ),
        '操作冲突（CONFLICT）：名称重复',
      );
      expect(
        describeSettingsError(
          const BridgeFailure(code: 'NOT_FOUND', message: '连接不存在'),
        ),
        '未找到（NOT_FOUND）：连接不存在',
      );
      expect(
        describeSettingsError(
          const BridgeFailure(code: 'INVALID_ARG', message: '模型名为空'),
        ),
        '参数无效（INVALID_ARG）：模型名为空',
      );
      expect(
        describeSettingsError(
          const BridgeFailure(code: 'CANCELLED', message: '用户取消'),
        ),
        '已取消（CANCELLED）：用户取消',
      );
      expect(
        describeSettingsError(
          const BridgeFailure(code: 'TIMEOUT', message: '超时'),
        ),
        '操作超时（TIMEOUT）：超时',
      );
      expect(
        describeSettingsError(
          const BridgeFailure(code: 'FILE_LOCKED', message: '被占用'),
        ),
        '文件被占用（FILE_LOCKED）：被占用',
      );
      expect(
        describeSettingsError(
          const BridgeFailure(code: 'UNAUTHORIZED', message: '密钥无效'),
        ),
        '未授权（UNAUTHORIZED）：密钥无效',
      );
      expect(
        describeSettingsError(
          const BridgeFailure(code: 'SOMETHING_ELSE', message: '未知'),
        ),
        '未知（SOMETHING_ELSE）',
      );
      expect(
        settingsErrorCode(
          const BridgeFailure(code: 'MAINTENANCE_ACTIVE', message: 'x'),
        ),
        'MAINTENANCE_ACTIVE',
      );
      expect(
        isMaintenanceActiveError(
          const TeaAppError(
            code: 'MAINTENANCE_ACTIVE',
            message: 'x',
            requestId: 'r',
            durationMs: 0,
          ),
        ),
        isTrue,
      );
      expect(
        isUnsupportedError(
          const BridgeFailure(code: 'UNSUPPORTED', message: 'x'),
        ),
        isTrue,
      );
      expect(
        isUnsupportedError(const BridgeFailure(code: 'CONFLICT', message: 'x')),
        isFalse,
      );
      expect(
        settingsErrorCode(const BridgeFailure(code: 'CONFLICT', message: 'x')),
        'CONFLICT',
      );
      expect(settingsErrorCode('plain string'), isNull);
    });
  });

  group('分面管理 DTO（D-01 / D-02 / I-10）', () {
    test('TagFacet 解析能力矩阵/类型/数值字段，缺省值与旧载荷兼容', () {
      final TagFacet full = TagFacet.fromJson(<String, Object?>{
        'key': 'people',
        'displayName': '人物属性',
        'description': '人物状态',
        'selectionMode': 'multi',
        'maxItems': 8,
        'sortOrder': 80,
        'isSystem': true,
        'status': 'active',
        'appliesTo': 'all',
        'inputMode': 'ai_and_manual',
        'cfgVisibleInNavigation': false,
        'cfgManualAssignable': true,
        'cfgAiAssignable': true,
        'cfgSearchable': false,
        'facetKind': 'number',
        'numMin': 0,
        'numMax': 50,
        'numUnit': '人',
        'numDecimals': 1,
        'numStep': 0.5,
      });
      expect(full.isPublicSystemAiFacet, isTrue);
      expect(full.isManagedByBackendInternally, isFalse);
      expect(full.isInternalFacet, isFalse);
      expect(full.isSummaryFacet, isFalse);
      expect(full.isNumberFacet, isTrue);
      expect(full.cfgVisibleInNavigation, isFalse);
      expect(full.cfgAiAssignable, isTrue);
      expect(full.cfgSearchable, isFalse);
      expect(full.numMin, 0);
      expect(full.numMax, 50);
      expect(full.numUnit, '人');
      expect(full.numDecimals, 1);
      expect(full.numStep, 0.5);

      final TagFacet sparse = TagFacet.fromJson(<String, Object?>{
        'key': 'style',
        'displayName': '风格',
        'inputMode': 'ai_and_manual',
      });
      expect(sparse.facetKind, 'tag');
      expect(sparse.cfgAiAssignable, isTrue);
      expect(sparse.cfgManualAssignable, isTrue);
      expect(sparse.cfgVisibleInNavigation, isTrue);
      expect(sparse.cfgSearchable, isTrue);
      expect(sparse.numMin, isNull);
      expect(sparse.numStep, 1);
      expect(sparse.isNumberFacet, isFalse);
    });

    test('公开内置 AI 分面集合与内部兼容/保留 key 判定', () {
      expect(coreSystemAiFacetKeys, <String>{
        'subject',
        'scene',
        'composition',
        'lighting',
        'people',
      });
      for (final String key in coreSystemAiFacetKeys) {
        expect(isReservedTagFacetKey(key), isTrue);
      }
      expect(isInternalTagFacetKey('color'), isTrue);
      expect(isInternalTagFacetKey('custom'), isTrue);
      expect(isInternalTagFacetKey('style'), isFalse);
      expect(isReservedTagFacetKey('description'), isTrue);
      expect(
        TagFacet.fromJson(<String, Object?>{'key': 'color', 'isSystem': true})
            .isInternalFacet,
        isTrue,
      );
      expect(
        TagFacet.fromJson(<String, Object?>{
          'key': 'description',
          'isSystem': true,
        }).isSummaryFacet,
        isTrue,
      );
      expect(
        TagFacet.fromJson(<String, Object?>{
          'key': 'legacy_system',
          'isSystem': true,
        }).isManagedByBackendInternally,
        isTrue,
      );
    });

    test('FacetSaveRequest 固定 13 个 camelCase 字段且 null 原样序列化', () {
      const FacetSaveRequest request = FacetSaveRequest(
        key: 'clothing_color',
        displayName: '服装颜色',
        description: '人物服装的主色调',
        inputMode: 'ai_and_manual',
        selectionMode: 'multi',
        maxItems: 3,
        appliesTo: 'image',
        facetKind: 'tag',
        numMin: null,
        numMax: null,
        numUnit: '',
        numDecimals: 0,
        numStep: 1,
      );
      final Map<String, Object?> json = request.toJson();
      expect(json.keys.toSet(), <String>{
        'key',
        'displayName',
        'description',
        'inputMode',
        'selectionMode',
        'maxItems',
        'appliesTo',
        'facetKind',
        'numMin',
        'numMax',
        'numUnit',
        'numDecimals',
        'numStep',
      });
      expect(json['maxItems'], 3);
      expect(json['numMin'], isNull);
      expect(json['numMax'], isNull);
      expect(json.containsKey('numMin'), isTrue);
    });

    test('FacetImpact / FacetDeleteReport / FacetConversionReport 解析', () {
      final FacetImpact impact = FacetImpact.fromJson(<String, Object?>{
        'tagCount': 2,
        'assetCount': 3,
        'aiSuggestionItemCount': 1,
        'tagOpCount': 4,
        'aliasCount': 5,
        'numberCount': 0,
      });
      expect(impact.tagCount, 2);
      expect(impact.assetCount, 3);
      expect(impact.aiSuggestionItemCount, 1);
      expect(impact.tagOpCount, 4);
      expect(impact.aliasCount, 5);
      expect(impact.numberCount, 0);

      final FacetDeleteReport report = FacetDeleteReport.fromJson(
        <String, Object?>{
          'tagsDeleted': 2,
          'unlinked': 3,
          'opsDeleted': 0,
          'itemsDeleted': 1,
          'numbersDeleted': 4,
        },
      );
      expect(report.summary, '标签 2 个、素材关联 3 条、AI 候选 1 条、数值记录 4 条');
      expect(
        FacetDeleteReport.fromJson(<String, Object?>{
          'tagsDeleted': 0,
          'unlinked': 0,
        }).summary,
        '标签 0 个、素材关联 0 条',
      );

      final FacetConversionReport conversion = FacetConversionReport.fromJson(
        <String, Object?>{
          'facetKey': 'pc',
          'parsed': <Object?>[
            <String, Object?>{'tagId': 1, 'name': '5人', 'value': 5},
          ],
          'ambiguous': <Object?>[
            <String, Object?>{'tagId': 2, 'name': '多人', 'reason': '无法确定人数'},
          ],
          'unparseable': <Object?>[
            <String, Object?>{'tagId': 3, 'name': '合影', 'assetCount': 7},
          ],
          'conflicts': <Object?>[
            <String, Object?>{
              'assetId': 99,
              'candidates': <Object?>[
                <Object?>[1, 5, 'manual'],
                <Object?>[2, 3, 'ai_reviewed'],
              ],
            },
          ],
          'hierarchyLoss': 1,
          'aliasLoss': 2,
          'pendingRejected': 3,
        },
      );
      expect(conversion.parsed.single.value, 5);
      expect(conversion.ambiguous.single.reason, '无法确定人数');
      expect(conversion.unparseable.single.assetCount, 7);
      expect(conversion.conflicts.single.assetId, 99);
      expect(conversion.conflicts.single.candidates, hasLength(2));
      expect(conversion.conflicts.single.candidates.first.value, 5);
      expect(
        conversion.conflicts.single.candidates.last.reviewState,
        'ai_reviewed',
      );
      expect(conversion.hierarchyLoss, 1);
      expect(conversion.aliasLoss, 2);
      expect(conversion.pendingRejected, 3);
      expect(conversion.blocked, isTrue);

      const FacetConversionReport clean = FacetConversionReport(
        facetKey: 'pc',
        parsed: <FacetConvertedValue>[],
        ambiguous: <FacetAmbiguousEntry>[],
        unparseable: <FacetUnparseableEntry>[],
        conflicts: <FacetConflictEntry>[],
        hierarchyLoss: 0,
        aliasLoss: 0,
        pendingRejected: 0,
      );
      expect(clean.blocked, isFalse);
    });
  });
}
