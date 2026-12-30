import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/l10n/app_localizations.dart';
import 'package:client/screens/ai_agent/ai_error_text.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/code_highlight.dart';
import 'package:client/widgets/const.dart';
import 'package:flutter/material.dart';
import 'package:re_highlight/languages/javascript.dart';
import 'package:re_highlight/re_highlight.dart';
import 'package:re_highlight/styles/atom-one-dark.dart';
import 'package:re_highlight/styles/atom-one-light.dart';

/// 通用 tool 调用行：默认收起为 icon + 文案，点击后展开查看详情。
///
/// Tool-specific structure lives in `toolResult.data` JSON and is rendered
/// here without any typed result models.
final Highlight _toolJsHighlighter = Highlight()..registerLanguage('javascript', langJavascript);
final Map<(String, Brightness, TextStyle?), TextSpan> _toolJsHighlightCache = {};
const int _toolJsHighlightCacheLimit = 32;

class ToolCallWidget extends StatefulWidget {
  final AgentToolMessage message;
  final LlmToolCall? toolCall;

  const ToolCallWidget({super.key, required this.message, this.toolCall});

  @override
  State<ToolCallWidget> createState() => _ToolCallWidgetState();
}

class _ToolCallWidgetState extends State<ToolCallWidget> {
  bool _expanded = false;
  bool _showInput = false;
  AgentToolMessage? _decodedDataMessage;
  Map<String, Object?>? _decodedDataCache;
  LlmToolCall? _decodedArgumentsCall;
  Map<String, Object?>? _decodedArgumentsCache;

  AgentToolMessage get message => widget.message;

  String get _kind => message.toolResult?.kind ?? message.toolName ?? '';

  ToolResultStatus get _status =>
      message.toolResult?.status ?? (message.isError ? ToolResultStatus.failed : ToolResultStatus.ok);

  Map<String, Object?> _decodeData() {
    if (identical(_decodedDataMessage, message) && _decodedDataCache != null) {
      return _decodedDataCache!;
    }
    final raw = message.toolResult?.data ?? '{}';
    Map<String, Object?> decoded = {'raw': raw};
    try {
      final value = jsonDecode(raw);
      if (value is Map) decoded = {for (final entry in value.entries) '${entry.key}': entry.value};
    } on FormatException {
      // Show the raw payload below instead of failing the message row.
    }
    _decodedDataMessage = message;
    _decodedDataCache = decoded;
    return decoded;
  }

  Map<String, Object?> _decodeArguments() {
    final call = widget.toolCall;
    if (identical(_decodedArgumentsCall, call) && _decodedArgumentsCache != null) {
      return _decodedArgumentsCache!;
    }
    final raw = call?.arguments;
    Map<String, Object?> decoded = const {};
    if (raw != null && raw.trim().isNotEmpty) {
      decoded = {'raw': raw};
      try {
        final value = jsonDecode(raw);
        if (value is Map) {
          decoded = {for (final entry in value.entries) '${entry.key}': entry.value};
        } else {
          decoded = {'value': value};
        }
      } on FormatException {
        // Keep raw fallback.
      }
    }
    _decodedArgumentsCall = call;
    _decodedArgumentsCache = decoded;
    return decoded;
  }

  String _text(Map<String, Object?> data, String key) {
    final value = data[key];
    return value is String ? value.trim() : '';
  }

  String _runScriptSource(Map<String, Object?> data) {
    final existing = _text(data, 'source');
    if (existing.isNotEmpty) return existing;
    final raw = widget.toolCall?.arguments;
    if (raw == null) return '';
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['source'] is String) {
        return (decoded['source'] as String).trim();
      }
    } catch (_) {}
    return '';
  }

  String _title(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return switch (_kind) {
      'ask' => l10n.ai_tool_ask,
      'run_script' => l10n.ai_tool_run_script,
      'show_widget' => l10n.ai_tool_show_widget,
      'queries_run' => l10n.ai_tool_execute_query,
      _ => _kind.isEmpty ? 'tool' : _kind,
    };
  }

  IconData _kindIcon() {
    if (_kind == 'run_script') return Icons.terminal;
    return Icons.build_outlined;
  }

  IconData _statusIcon() {
    return switch (_status) {
      ToolResultStatus.ok => Icons.check,
      ToolResultStatus.failed => Icons.error_outline,
      ToolResultStatus.cancelled => Icons.cancel_outlined,
    };
  }

  Color _statusColor(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _status == ToolResultStatus.failed ? scheme.error : scheme.onSurfaceVariant;
  }

  String _statusLabel(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return switch (_status) {
      ToolResultStatus.ok => l10n.ai_execution_success,
      ToolResultStatus.cancelled => l10n.ai_execution_cancelled,
      ToolResultStatus.failed => l10n.ai_execution_failed,
    };
  }

  Widget _sectionText(BuildContext context, String text, {Color? color, bool mono = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: kSpacingTiny),
      child: SelectableText(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: color ?? Theme.of(context).colorScheme.onSurface,
          fontFamily: mono ? 'monospace' : null,
          height: 1.4,
        ),
      ),
    );
  }

  TextSpan _highlightCodeSpan(
    String text,
    TextStyle? baseStyle,
    Brightness brightness, {
    required Highlight highlighter,
    required String language,
  }) {
    final key = (text, brightness, baseStyle);
    final cached = _toolJsHighlightCache.remove(key);
    if (cached != null) {
      _toolJsHighlightCache[key] = cached;
      return cached;
    }
    final result = highlighter.highlight(code: text, language: language);
    final renderer = TextSpanRenderer(
      baseStyle,
      brightness == Brightness.dark ? atomOneDarkTheme : atomOneLightTheme,
    );
    result.render(renderer);
    final span = renderer.span;
    final highlighted = span == null
        ? TextSpan(text: text, style: baseStyle)
        : TextSpan(style: baseStyle, children: [span]);
    _toolJsHighlightCache[key] = highlighted;
    if (_toolJsHighlightCache.length > _toolJsHighlightCacheLimit) {
      _toolJsHighlightCache.remove(_toolJsHighlightCache.keys.first);
    }
    return highlighted;
  }

  String _encodeJsonValue(Object? value) {
    try {
      return const JsonEncoder.withIndent('  ').convert(value);
    } catch (_) {
      return '$value';
    }
  }

  Widget _sectionJson(BuildContext context, Object? value) {
    final theme = Theme.of(context);
    final baseStyle = theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace', height: 1.4);
    final text = _encodeJsonValue(value);
    return Padding(
      padding: const EdgeInsets.only(bottom: kSpacingTiny),
      child: JsonCodeText(text, style: baseStyle),
    );
  }

  Widget _sectionJsCode(BuildContext context, String source) {
    final theme = Theme.of(context);
    final baseStyle = theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace', height: 1.4);
    return Padding(
      padding: const EdgeInsets.only(bottom: kSpacingTiny),
      child: SelectableText.rich(
        _highlightCodeSpan(
          source,
          baseStyle,
          theme.brightness,
          highlighter: _toolJsHighlighter,
          language: 'javascript',
        ),
      ),
    );
  }

  Widget _buildInputBody(BuildContext context, Map<String, Object?> data) {
    if (_kind == 'run_script') {
      final source = _runScriptSource(data);
      if (source.isNotEmpty) return _sectionJsCode(context, source);
    }
    final args = _decodeArguments();
    if (args.isEmpty) return _sectionText(context, '{}', mono: true);
    return _sectionJson(context, args);
  }

  Widget _buildOutputBody(BuildContext context, Map<String, Object?> data) {
    final l10n = AppLocalizations.of(context)!;
    final error = aiToolErrorText(context, data);
    if (_status != ToolResultStatus.ok && (data['error'] != null || data['message'] != null)) {
      return _sectionText(context, error, color: Theme.of(context).colorScheme.error);
    }
    if (_kind == 'ask') {
      final question = _text(data, 'question');
      final label = _text(data, 'label');
      final answer = label.isNotEmpty
          ? label
          : _status == ToolResultStatus.cancelled
          ? l10n.ai_execution_cancelled
          : _status != ToolResultStatus.ok
          ? aiToolErrorText(context, data)
          : '';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (question.isNotEmpty) _sectionText(context, question),
          if (answer.isNotEmpty) _sectionText(context, '→ $answer'),
        ],
      );
    }
    if (_kind == 'run_script') {
      final value = data['value'];
      if (value != null) return _sectionJson(context, value);
      final summary = _text(data, 'summary');
      if (summary.isNotEmpty) return _sectionText(context, summary);
      return _sectionJson(context, data);
    }
    final summary = _text(data, 'summary');
    final hasPayload = data.entries.any((entry) => entry.key != 'summary' && entry.value != null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (summary.isNotEmpty) _sectionText(context, summary),
        if (hasPayload) _sectionJson(context, data),
      ],
    );
  }

  Widget _buildCollapsedRow(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final iconColor = _status == ToolResultStatus.failed ? scheme.error : scheme.onSurfaceVariant;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        hoverColor: scheme.surfaceContainerLow,
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: kSpacingTiny, vertical: kSpacingTiny),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_kindIcon(), size: kIconSizeSmall, color: iconColor),
              const SizedBox(width: kSpacingTiny),
              Text(
                _title(context),
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(width: 2),
              Icon(
                _expanded ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_right,
                size: kIconSizeSmall,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetailPanel(BuildContext context, Map<String, Object?> data) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final statusColor = _statusColor(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: kSpacingSmall),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(kSpacingSmall, kSpacingSmall, kSpacingSmall, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _title(context),
                    style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                RectangleIconButton(
                  tooltip: AppLocalizations.of(context)!.ai_tool_switch_input_output,
                  icon: Icons.swap_horiz_rounded,
                  size: kIconButtonSizeTiny,
                  iconSize: kIconSizeSmall,
                  padding: 2,
                  iconColor: scheme.onSurfaceVariant,
                  onPressed: () => setState(() => _showInput = !_showInput),
                ),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(kSpacingSmall, kSpacingSmall, kSpacingSmall, kSpacingTiny),
                child: _showInput ? _buildInputBody(context, data) : _buildOutputBody(context, data),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(kSpacingSmall, kSpacingTiny, kSpacingSmall, kSpacingSmall),
            child: Align(
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_statusIcon(), size: kIconSizeSmall - 2, color: statusColor),
                  const SizedBox(width: 4),
                  Text(
                    _statusLabel(context),
                    style: theme.textTheme.labelSmall?.copyWith(color: statusColor),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: kSpacingSmall),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(alignment: Alignment.centerLeft, child: _buildCollapsedRow(context)),
          if (_expanded) _buildDetailPanel(context, _decodeData()),
        ],
      ),
    );
  }
}
