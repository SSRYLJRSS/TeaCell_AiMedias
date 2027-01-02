import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_adapter.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart'
    show bridgeClientProvider;
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/workflows/workflows.dart';

import '../../helpers/fake_bridge_client.dart';

typedef _Responder =
    Future<Object?> Function(String method, Map<String, Object?> args);

class _RecordingBridge {
  _RecordingBridge(this.responder);

  final _Responder responder;
  final List<(String, Map<String, Object?>)> calls =
      <(String, Map<String, Object?>)>[];

  Future<Object?> call(
    String method, [
    Map<String, Object?> args = const <String, Object?>{},
  ]) {
    calls.add((method, args));
    return responder(method, args);
  }

  Map<String, Object?> argsOf(String method) {
    return calls.firstWhere(((String, Map<String, Object?>) entry) =>
        entry.$1 == method).$2;
  }
}

class _FakePlansOpsBridge implements PlansOpsBridge {
  _FakePlansOpsBridge(this.recording);
  final _RecordingBridge recording;

  @override
  Future<Object?> workflowStepCatalog([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('workflowStepCatalog', args);

  @override
  Future<Object?> listWorkflows([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('listWorkflows', args);

  @override
  Future<Object?> getWorkflow([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('getWorkflow', args);

  @override
  Future<Object?> draftWorkflowFromOperation([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('draftWorkflowFromOperation', args);

  @override
  Future<Object?> createWorkflow([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('createWorkflow', args);

  @override
  Future<Object?> updateWorkflow([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('updateWorkflow', args);

  @override
  Future<Object?> renameWorkflow([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('renameWorkflow', args);

  @override
  Future<Object?> setWorkflowArchived([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('setWorkflowArchived', args);

  @override
  Future<Object?> workflowForPlan([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('workflowForPlan', args);

  @override
  Future<Object?> prepareWorkflowInstance([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('prepareWorkflowInstance', args);

  @override
  Future<Object?> runWorkflowInstance([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('runWorkflowInstance', args);

  @override
  Future<Object?> workflowRunInstanceReport([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('workflowRunInstanceReport', args);

  @override
  Future<Object?> cancelWorkflowInstance([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('cancelWorkflowInstance', args);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSelectionsBridge implements SelectionsBridge {
  _FakeSelectionsBridge(this.recording);
  final _RecordingBridge recording;

  @override
  Future<Object?> listMoveTargets([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('listMoveTargets', args);

  @override
  Future<Object?> snapshotSelection([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('snapshotSelection', args);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeImportBridge implements ImportBridge {
  _FakeImportBridge(this.recording);
  final _RecordingBridge recording;

  @override
  Future<Object?> listDirectoryGrants([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('listDirectoryGrants', args);

  @override
  Future<Object?> pickDirectoryGrant([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('pickDirectoryGrant', args);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSettingsBridge implements SettingsBridge {
  _FakeSettingsBridge(this.recording);
  final _RecordingBridge recording;

  @override
  Future<Object?> listAiConnections([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => recording.call('listAiConnections', args);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBridgeClient implements BridgeClient {
  _FakeBridgeClient(this.recording)
    : plansOpsBridge = _FakePlansOpsBridge(recording),
      selectionsBridge = _FakeSelectionsBridge(recording),
      importBridge = _FakeImportBridge(recording),
      settingsBridge = _FakeSettingsBridge(recording);

  final _RecordingBridge recording;

  @override
  final PlansOpsBridge plansOpsBridge;
  @override
  final SelectionsBridge selectionsBridge;
  @override
  final ImportBridge importBridge;
  @override
  final SettingsBridge settingsBridge;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, Object?> _viewJson({
  String ref = 'wf-1',
  int version = 1,
  bool archived = false,
}) {
  return <String, Object?>{
    'workflowRef': ref,
    'version': version,
    'name': '打标导出',
    'description': '说明',
    'archived': archived,
    'updatedAt': 100,
    'parameters': <Object?>[
      <String, Object?>{
        'key': 'serviceRef',
        'label': 'AI 服务',
        'required': true,
        'description': '本次服务',
      },
    ],
    'steps': <Object?>[
      <String, Object?>{
        'capability': 'tagging.submit',
        'label': '执行打标',
        'dependsOn': null,
        'reviewKind': 'ordinary',
        'warning': workflowTaggingReviewWarning,
      },
    ],
    'requires': <Object?>['执行打标'],
    'runtimeInputs': <Object?>[
      <String, Object?>{
        'key': 'serviceRef',
        'label': 'AI 服务',
        'required': true,
        'hint': '本次服务',
      },
    ],
  };
}

Map<String, Object?> _previewJson() {
  return <String, Object?>{
    'planId': 'plan-wf-1',
    'reviewRef': 'review-1',
    'workflowRef': 'wf-1',
    'version': 2,
    'workflowName': '打标导出',
    'summary': '摘要',
    'expiresAtUnixSeconds': 1000,
    'steps': <Object?>[
      <String, Object?>{
        'ordinal': 1,
        'capability': 'exports.submit',
        'label': '复制导出',
        'requiresSeparateAction': false,
        'dependsOn': null,
        'itemCount': 2,
        'note': null,
      },
    ],
    'warnings': <Object?>[],
  };
}

void main() {
  group('supporting input DTOs', () {
    test('directory grant, AI service and move target parse wire shapes', () {
      final WorkflowDirectoryGrant grant = WorkflowDirectoryGrant.fromJson(
        <String, Object?>{
          'grantRef': 'grant-1',
          'directoryRef': 'dir-1',
          'displayName': '导出目录',
          'displayPath': 'D:\\Exports',
          'purpose': 'export_destination',
          'available': true,
        },
      );
      expect(grant.label, '导出目录（D:\\Exports）');
      expect(
        const WorkflowDirectoryGrant(
          grantRef: 'g',
          displayName: '',
          displayPath: 'D:\\OnlyPath',
          purpose: 'export_destination',
          available: false,
        ).label,
        'D:\\OnlyPath',
      );
      expect(
        const WorkflowDirectoryGrant(
          grantRef: 'g',
          displayName: 'OnlyName',
          displayPath: '',
          purpose: 'export_destination',
          available: true,
        ).label,
        'OnlyName',
      );

      final WorkflowAiService service = WorkflowAiService.fromJson(
        <String, Object?>{'id': 'svc-1', 'name': '云端视觉', 'hasKey': true},
      );
      expect(service.enabled, isTrue);
      expect(service.credentialStatus, 'configured');
      expect(service.label, '云端视觉');
      final WorkflowAiService missing = WorkflowAiService.fromJson(
        <String, Object?>{'id': 'svc-2', 'name': '本地模型', 'hasKey': false},
      );
      expect(missing.credentialConfigured, isFalse);
      expect(missing.label, '本地模型（凭据不可用）');
      final WorkflowAiService explicit = WorkflowAiService.fromJson(
        <String, Object?>{
          'id': 'svc-3',
          'name': '远端',
          'enabled': false,
          'credentialStatus': 'missing',
        },
      );
      expect(explicit.enabled, isFalse);
      expect(explicit.credentialConfigured, isFalse);

      final WorkflowMoveTarget target = WorkflowMoveTarget.fromJson(
        <String, Object?>{
          'collectionRef': 'collection-a',
          'relativePath': '合集 A',
          'label': '合集 A',
        },
      );
      expect(target.collectionRef, 'collection-a');
      expect(target.label, '合集 A');
    });
  });

  group('workflowGatewayProvider seam', () {
    test(
      'non-BridgeClientAdapter resolves to UnavailableWorkflowGateway (unsupported)',
      () async {
        final ProviderContainer container = ProviderContainer(
          retry: (_, _) => null,
          overrides: <Override>[
            bridgeClientProvider.overrideWithValue(
              FakeBridgeClient(dataDir: 'C:\\data'),
            ),
          ],
        );
        addTearDown(container.dispose);
        final WorkflowGateway gateway = container.read(workflowGatewayProvider);
        expect(gateway, isA<UnavailableWorkflowGateway>());
        final List<Future<Object?> Function()> calls =
            <Future<Object?> Function()>[
              () => gateway.stepCatalog(),
              () => gateway.listWorkflows(),
              () => gateway.getWorkflow('wf-1', 1),
              () => gateway.draftWorkflowFromOperation('op-1'),
              () => gateway.createWorkflow(
                const WorkflowDraftInput(
                  name: 'n',
                  description: '',
                  steps: <WorkflowStepInput>[],
                  parameters: <WorkflowParameterInput>[],
                ),
              ),
              () => gateway.updateWorkflow(
                'wf-1',
                1,
                const WorkflowDraftInput(
                  name: 'n',
                  description: '',
                  steps: <WorkflowStepInput>[],
                  parameters: <WorkflowParameterInput>[],
                ),
              ),
              () => gateway.renameWorkflow('wf-1', 'n'),
              () => gateway.setWorkflowArchived('wf-1', true),
              () => gateway.workflowForPlan('plan-1'),
              () => gateway.prepareWorkflowInstance(
                workflowRef: 'wf-1',
                version: 1,
                inputs: const WorkflowInstanceInputs(),
              ),
              () => gateway.runWorkflowInstance('plan-1'),
              () => gateway.workflowRunInstanceReport('plan-1'),
              () => gateway.cancelWorkflowInstance('op-1'),
              () => gateway.listMoveTargets(),
              () => gateway.listDirectoryGrants(),
              () => gateway.pickDirectoryGrant(),
              () => gateway.listAiConnections(),
              () => gateway.snapshotSelection(
                query: '素材库中的选择',
                assetIds: const <int>[1],
                total: 1,
              ),
            ];
        for (final Future<Object?> Function() call in calls) {
          await expectLater(
            call(),
            throwsA(
              isA<BridgeFailure>()
                  .having(
                    (BridgeFailure e) => e.code,
                    'code',
                    TeaErrorCodes.unsupported,
                  )
                  .having(
                    (BridgeFailure e) => e.message,
                    'message',
                    contains('未注入 BridgeClientAdapter'),
                  ),
            ),
          );
        }
      },
    );

    test(
      'BridgeClientAdapter resolves to BridgeWorkflowGateway and forwards camelCase args',
      () async {
        final _RecordingBridge recording = _RecordingBridge((
          String method,
          Map<String, Object?> args,
        ) async {
          switch (method) {
            case 'workflowStepCatalog':
              return <Object?>[
                <String, Object?>{
                  'capability': 'tagging.submit',
                  'label': '执行打标',
                  'warning': workflowTaggingReviewWarning,
                  'parameters': <Object?>[
                    <String, Object?>{
                      'key': 'serviceRef',
                      'label': 'AI 服务',
                      'required': true,
                      'description': '本次服务',
                    },
                  ],
                },
              ];
            case 'listWorkflows':
              return <Object?>[_viewJson()];
            case 'getWorkflow':
              return _viewJson(version: (args['version']! as int));
            case 'draftWorkflowFromOperation':
              return <String, Object?>{
                'sourceOperationRef': args['operationId'],
                'name': '草稿',
                'description': '',
                'steps': <Object?>[
                  <String, Object?>{'capability': 'tagging.submit'},
                ],
                'parameters': <Object?>[],
                'requires': <Object?>['执行打标'],
                'runtimeInputs': <Object?>[],
                'notes': <Object?>[],
                'excluded': <Object?>[],
              };
            case 'createWorkflow':
              return _viewJson();
            case 'updateWorkflow':
              return _viewJson(version: (args['expectedVersion']! as int) + 1);
            case 'renameWorkflow':
              return _viewJson();
            case 'setWorkflowArchived':
              return _viewJson(archived: args['archived']! as bool);
            case 'workflowForPlan':
              return null;
            case 'prepareWorkflowInstance':
              return _previewJson();
            case 'runWorkflowInstance':
              return <String, Object?>{
                'planId': args['planId'],
                'operationId': 'op-1',
                'operationState': 'running',
                'replayed': false,
                'canCancel': true,
              };
            case 'workflowRunInstanceReport':
              return <String, Object?>{
                'planId': args['planId'],
                'operationId': 'op-1',
                'operationState': 'succeeded',
                'summary': '完成',
                'steps': <Object?>[],
              };
            case 'cancelWorkflowInstance':
              return null;
            case 'listMoveTargets':
              return <Object?>[
                <String, Object?>{
                  'collectionRef': 'collection-a',
                  'relativePath': '合集 A',
                  'label': '合集 A',
                },
              ];
            case 'listDirectoryGrants':
              return <Object?>[
                <String, Object?>{
                  'grantRef': 'grant-1',
                  'directoryRef': 'dir-1',
                  'displayName': '导出目录',
                  'displayPath': 'D:\\Exports',
                  'purpose': 'export_destination',
                  'available': true,
                },
              ];
            case 'pickDirectoryGrant':
              return <String, Object?>{
                'grantRef': 'grant-2',
                'directoryRef': 'dir-2',
                'displayName': '新目录',
                'displayPath': 'D:\\New',
                'purpose': args['purpose'],
                'available': true,
              };
            case 'listAiConnections':
              return <Object?>[
                <String, Object?>{
                  'id': 'svc-1',
                  'name': '云端视觉',
                  'enabled': true,
                  'credentialStatus': 'configured',
                },
              ];
            case 'snapshotSelection':
              return <String, Object?>{'selectionRef': 'sel-9'};
            default:
              throw StateError('unexpected bridge call $method');
          }
        });
        final _FakeBridgeClient client = _FakeBridgeClient(recording);
        final ProviderContainer container = ProviderContainer(
          retry: (_, _) => null,
          overrides: <Override>[
            bridgeClientProvider.overrideWithValue(
              BridgeClientAdapter(client),
            ),
          ],
        );
        addTearDown(container.dispose);
        final WorkflowGateway gateway = container.read(workflowGatewayProvider);
        expect(gateway, isA<BridgeWorkflowGateway>());

        final List<WorkflowStepCatalogEntry> catalog = await gateway
            .stepCatalog();
        expect(catalog.single.capability, 'tagging.submit');
        expect(catalog.single.warning, workflowTaggingReviewWarning);

        final List<WorkflowView> list = await gateway.listWorkflows(
          includeArchived: true,
          nameQuery: '  打标  ',
        );
        expect(list.single.workflowRef, 'wf-1');
        expect(recording.argsOf('listWorkflows'), <String, Object?>{
          'includeArchived': true,
          'nameQuery': '打标',
        });

        final WorkflowView fetched = await gateway.getWorkflow('wf-1', 3);
        expect(fetched.version, 3);
        expect(recording.argsOf('getWorkflow'), <String, Object?>{
          'workflowRef': 'wf-1',
          'version': 3,
        });

        final WorkflowDraft draft = await gateway.draftWorkflowFromOperation(
          'op-42',
        );
        expect(draft.sourceOperationRef, 'op-42');
        expect(recording.argsOf('draftWorkflowFromOperation'), <String, Object?>{
          'operationId': 'op-42',
        });

        const WorkflowDraftInput input = WorkflowDraftInput(
          name: '打标导出',
          description: '说明',
          steps: <WorkflowStepInput>[
            WorkflowStepInput(
              capability: 'tagging.submit',
              dependsOn: null,
            ),
          ],
          parameters: <WorkflowParameterInput>[
            WorkflowParameterInput(
              key: 'serviceRef',
              required: true,
              description: '本次服务',
            ),
          ],
        );
        await gateway.createWorkflow(input);
        expect(recording.argsOf('createWorkflow'), <String, Object?>{
          'draft': input.toJson(),
        });
        // Only camelCase draft keys cross the bridge (deny_unknown_fields).
        final Map<String, Object?> sentDraft =
            recording.argsOf('createWorkflow')['draft']! as Map<String, Object?>;
        expect(sentDraft.keys.toSet(), <String>{
          'name',
          'description',
          'steps',
          'parameters',
        });

        final WorkflowView updated = await gateway.updateWorkflow(
          'wf-1',
          2,
          input,
        );
        expect(updated.version, 3);
        expect(recording.argsOf('updateWorkflow'), <String, Object?>{
          'workflowRef': 'wf-1',
          'expectedVersion': 2,
          'draft': input.toJson(),
        });

        await gateway.renameWorkflow('wf-1', '新名字');
        expect(recording.argsOf('renameWorkflow'), <String, Object?>{
          'workflowRef': 'wf-1',
          'name': '新名字',
        });

        final WorkflowView archived = await gateway.setWorkflowArchived(
          'wf-1',
          true,
        );
        expect(archived.archived, isTrue);
        expect(recording.argsOf('setWorkflowArchived'), <String, Object?>{
          'workflowRef': 'wf-1',
          'archived': true,
        });

        expect(await gateway.workflowForPlan('plan-9'), isNull);
        expect(recording.argsOf('workflowForPlan'), <String, Object?>{
          'planId': 'plan-9',
        });

        final WorkflowInstancePreviewView preview = await gateway
            .prepareWorkflowInstance(
              workflowRef: 'wf-1',
              version: 2,
              inputs: const WorkflowInstanceInputs(
                selectionRef: 'sel-9',
                serviceRef: 'svc-1',
                renamePattern: '  ',
              ),
            );
        expect(preview.planId, 'plan-wf-1');
        expect(preview.steps.single.ordinal, 1);
        final Map<String, Object?> prepareArgs = recording.argsOf(
          'prepareWorkflowInstance',
        );
        expect(prepareArgs['workflowRef'], 'wf-1');
        expect(prepareArgs['version'], 2);
        expect(prepareArgs['inputs'], <String, Object?>{
          'selectionRef': 'sel-9',
          'serviceRef': 'svc-1',
          'renamePattern': '  ',
        });

        final WorkflowRunStart start = await gateway.runWorkflowInstance(
          'plan-wf-1',
        );
        expect(start.operationId, 'op-1');
        expect(recording.argsOf('runWorkflowInstance'), <String, Object?>{
          'planId': 'plan-wf-1',
        });

        final WorkflowRunReport report = await gateway
            .workflowRunInstanceReport('plan-wf-1');
        expect(report.isFinished, isTrue);
        expect(recording.argsOf('workflowRunInstanceReport'), <String, Object?>{
          'planId': 'plan-wf-1',
        });

        await gateway.cancelWorkflowInstance('op-1');
        expect(recording.argsOf('cancelWorkflowInstance'), <String, Object?>{
          'operationId': 'op-1',
        });

        expect((await gateway.listMoveTargets()).single.label, '合集 A');
        expect((await gateway.listDirectoryGrants()).single.label, contains('导出目录'));
        final WorkflowDirectoryGrant? picked = await gateway.pickDirectoryGrant(
          purpose: 'export_destination',
          remembered: false,
        );
        expect(picked?.grantRef, 'grant-2');
        expect(recording.argsOf('pickDirectoryGrant'), <String, Object?>{
          'purpose': 'export_destination',
          'remembered': false,
        });
        expect((await gateway.listAiConnections()).single.label, '云端视觉');

        final String selectionRef = await gateway.snapshotSelection(
          query: '搜索「猫」的结果',
          assetIds: const <int>[7, 8],
          total: 2,
        );
        expect(selectionRef, 'sel-9');
        expect(recording.argsOf('snapshotSelection'), <String, Object?>{
          'query': '搜索「猫」的结果',
          'assetIds': <int>[7, 8],
          'total': 2,
        });
      },
    );

    test('invalid bridge payloads surface as BridgeFailure', () async {
      final _RecordingBridge recording = _RecordingBridge((
        String method,
        Map<String, Object?> args,
      ) async {
        switch (method) {
          case 'listWorkflows':
            return <String, Object?>{'not': 'a list'};
          case 'cancelWorkflowInstance':
            return <String, Object?>{'unexpected': true};
          case 'snapshotSelection':
            return <String, Object?>{'selectionRef': ''};
          default:
            return null;
        }
      });
      final BridgeWorkflowGateway gateway = BridgeWorkflowGateway(
        _FakeBridgeClient(recording),
      );
      await expectLater(
        gateway.listWorkflows(),
        throwsA(
          isA<BridgeFailure>()
              .having((BridgeFailure e) => e.code, 'code', TeaErrorCodes.invalidResponse)
              .having((BridgeFailure e) => e.message, 'message', contains('非数组')),
        ),
      );
      await expectLater(
        gateway.cancelWorkflowInstance('op-1'),
        throwsA(
          isA<BridgeFailure>()
              .having((BridgeFailure e) => e.code, 'code', TeaErrorCodes.invalidResponse)
              .having((BridgeFailure e) => e.message, 'message', contains('非空')),
        ),
      );
      await expectLater(
        gateway.snapshotSelection(
          query: '素材库中的选择',
          assetIds: const <int>[1],
          total: 1,
        ),
        throwsA(
          isA<BridgeFailure>()
              .having((BridgeFailure e) => e.code, 'code', TeaErrorCodes.invalidResponse)
              .having((BridgeFailure e) => e.message, 'message', contains('selectionRef')),
        ),
      );
    });
  });
}
