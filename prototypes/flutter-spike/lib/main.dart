import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'ime_guard.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SpikeApp());
}

class SpikeApp extends StatelessWidget {
  const SpikeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '茶馆 Flutter F0 探针',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        fontFamilyFallback: const <String>[
          'Microsoft YaHei UI',
          'PingFang SC',
          'Noto Sans CJK SC',
        ],
      ),
      home: const ImeProbePage(),
    );
  }
}

class ImeProbePage extends StatefulWidget {
  const ImeProbePage({super.key});

  @override
  State<ImeProbePage> createState() => _ImeProbePageState();
}

class _ImeProbePageState extends State<ImeProbePage> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final List<String> _submitted = <String>[];
  int _ignoredComposingEnters = 0;
  String _lastEvent = '等待输入';
  TextEditingValue _lastValue = TextEditingValue.empty;
  String _logPath = 'ime_probe_events.log';
  double _dpr = 1.0;
  Size _size = Size.zero;
  bool _suppressChangeLog = false;
  TextEditingValue _lastLoggedValue = TextEditingValue.empty;

  @override
  void initState() {
    super.initState();
    final String? envLog = Platform.environment['IME_PROBE_LOG'];
    final bool underFlutterTest =
        Platform.environment['FLUTTER_TEST'] == 'true';
    _logPath = (envLog == null || envLog.isEmpty)
        ? '${Directory.current.path}${Platform.pathSeparator}ime_probe_events.log'
        : envLog;
    if (underFlutterTest && envLog == null) {
      _loggingEnabled = false;
    }
    _controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _log('first_frame');
      }
    });
  }

  bool _loggingEnabled = true;

  /// Controller listener: unlike `TextField.onChanged`, this also fires for
  /// IME preedit/composing updates and programmatic resets.
  void _onControllerChanged() {
    if (_suppressChangeLog || !_loggingEnabled) {
      return;
    }
    final TextEditingValue value = _controller.value;
    if (value.text == _lastLoggedValue.text &&
        value.composing == _lastLoggedValue.composing) {
      return;
    }
    _lastLoggedValue = value;
    if (mounted) {
      setState(() {
        _lastValue = value;
      });
    }
    _log('changed');
  }

  /// Appends one JSON line describing the IME/input state for automation.
  void _log(String event) {
    if (!_loggingEnabled) {
      return;
    }
    try {
      final TextEditingValue value = _controller.value;
      final bool composing = !value.composing.isCollapsed;
      final Map<String, Object?> entry = <String, Object?>{
        'ts': DateTime.now().toIso8601String(),
        'event': event,
        'dpr': _dpr,
        'size': <double>[_size.width, _size.height],
        'text': value.text,
        'composingRange': composing
            ? <int>[value.composing.start, value.composing.end]
            : null,
        'composingText': composing
            ? value.composing.textInside(value.text)
            : '',
        'lastEvent': _lastEvent,
        'ignored': _ignoredComposingEnters,
        'submitted': List<String>.of(_submitted),
      };
      final File file = File(_logPath);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        '${jsonEncode(entry)}\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // Logging is diagnostic only and must never break the probe UI.
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onChanged(String _) {
    // State/text-change logging is handled by `_onControllerChanged` so IME
    // preedit updates are captured too.
  }

  void _handleSubmitted(String _) {
    final TextEditingValue value = _controller.value;
    setState(() {
      _lastValue = value;
      if (isImeComposing(value)) {
        // 组词阶段的回车只确认候选词，不提交、不清空、不丢焦点。
        _ignoredComposingEnters += 1;
        _lastEvent = '已忽略组词中的回车 (composing=${describeComposing(value)})';
        return;
      }
      if (!shouldSubmitIme(value)) {
        _lastEvent = '空文本，未提交';
        return;
      }
      final String text = value.text.trim();
      _submitted.insert(0, text);
      _lastEvent = '已提交：$text';
    });
    if (!isImeComposing(value)) {
      _suppressChangeLog = true;
      _controller.clear();
      _suppressChangeLog = false;
      _lastLoggedValue = TextEditingValue.empty;
    }
    _log('submitted');
  }

  void _reset() {
    setState(() {
      _submitted.clear();
      _ignoredComposingEnters = 0;
      _lastEvent = '等待输入';
      _lastValue = TextEditingValue.empty;
    });
    _suppressChangeLog = true;
    _controller.clear();
    _suppressChangeLog = false;
    _lastLoggedValue = TextEditingValue.empty;
    _focusNode.requestFocus();
    _log('reset');
  }

  @override
  Widget build(BuildContext context) {
    final double dpr = MediaQuery.of(context).devicePixelRatio;
    final Size size = MediaQuery.of(context).size;
    if (dpr != _dpr || size != _size) {
      final bool windowAlreadySized = _size != Size.zero;
      _dpr = dpr;
      _size = size;
      if (windowAlreadySized) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _log('resize');
          }
        });
      }
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('茶馆 Flutter F0 探针 · 中文 IME 核验'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '设备像素比 DPR: ${dpr.toStringAsFixed(2)} · 逻辑窗口: '
              '${size.width.toStringAsFixed(0)}×${size.height.toStringAsFixed(0)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text(
              '人工核验步骤：在输入框中用微软拼音/搜狗输入拼音（如 shi）保持组词候选态，'
              '按回车确认候选词；此时下方「已提交」不得新增、输入文本不得被清空；'
              '再次回车（composing 已结束）才提交。分别在 100% 与 150% 系统缩放下各做一次。',
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('ime_input'),
              controller: _controller,
              focusNode: _focusNode,
              autofocus: true,
              maxLines: 1,
              textInputAction: TextInputAction.done,
              // 防止默认 done 行为在组词回车时直接失焦/提交。
              onEditingComplete: () {},
              onChanged: _onChanged,
              onSubmitted: _handleSubmitted,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: '中文 IME 组词回车测试框（Key: ime_input）',
                hintText: '输入拼音后按回车选词，再按回车提交',
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                FilledButton(
                  key: const Key('ime_reset'),
                  onPressed: _reset,
                  child: const Text('清空记录'),
                ),
                Text('最后事件：$_lastEvent'),
                Text('composing: ${describeComposing(_lastValue)}'),
                Text('忽略组词回车次数：$_ignoredComposingEnters'),
              ],
            ),
            const SizedBox(height: 16),
            Text('已提交：', style: Theme.of(context).textTheme.titleMedium),
            if (_submitted.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: Text('（空）'),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final String item in _submitted) Chip(label: Text(item)),
                ],
              ),
            const SizedBox(height: 24),
            Text('中文 IME 人工核验表', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Table(
              border: TableBorder.all(),
              columnWidths: const <int, TableColumnWidth>{
                0: FlexColumnWidth(3),
                1: FlexColumnWidth(2),
                2: FlexColumnWidth(3),
              },
              children: <TableRow>[
                const TableRow(
                  children: <Widget>[
                    Padding(
                      padding: EdgeInsets.all(8),
                      child: Text('核验项'),
                    ),
                    Padding(
                      padding: EdgeInsets.all(8),
                      child: Text('状态'),
                    ),
                    Padding(
                      padding: EdgeInsets.all(8),
                      child: Text('说明'),
                    ),
                  ],
                ),
                for (final String row in imeChecklistRows)
                  TableRow(
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(row),
                      ),
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('UNVERIFIED（未人工操作）'),
                      ),
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('由 QA/owner 按上方步骤在真机人工执行并回填证据'),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
