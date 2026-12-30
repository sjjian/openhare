import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_agent.dart';
import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/models/ai_tools.dart';
import 'package:client/models/instances.dart';
import 'package:client/screens/ai_agent/panel_header.dart';
import 'package:client/screens/ai_agent/permission_ui.dart';
import 'package:client/services/ai/db_session.dart';
import 'package:client/services/instances/instances.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/divider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sql_editor/sql_editor.dart';
import 'package:sql_parser/parser.dart';

/// 对话内工具调用审批卡片
class AIAgentApprovalCard extends ConsumerWidget {
  final AIAgentApprovalModel approval;
  final AISessionId? sessionId;
  final ValueChanged<bool> onResolve;

  const AIAgentApprovalCard({
    super.key,
    required this.approval,
    this.sessionId,
    required this.onResolve,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final permission = approval.permission;
    final display = _resolveApprovalDisplay(context, ref, approval, sessionId);
    return Container(
      key: const Key('ai-approval-card'),
      padding: const EdgeInsets.all(kSpacingSmall),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AIPanelHeader(
            icon: Icons.shield_outlined,
            title: display.title,
            subtitle: [
              if (display.targetLabel?.isNotEmpty ?? false) display.targetLabel!,
              aiPermissionCapabilityLabel(l10n, permission.capability),
            ].join(' · '),
            danger: display.danger,
          ),
          if (display.previewText?.isNotEmpty ?? false) ...[
            const SizedBox(height: kSpacingSmall),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: SingleChildScrollView(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(kSpacingSmall),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: display.danger ? scheme.error.withValues(alpha: 0.35) : scheme.outlineVariant,
                      ),
                    ),
                    child: display.previewKind == _ApprovalPreviewKind.sql
                        ? SelectableText.rich(
                            getSQLHighlightTextSpan(
                              display.dialect ?? DialectType.mysql,
                              display.previewText!,
                              defalutStyle: theme.textTheme.bodySmall?.copyWith(
                                fontFamily: 'monospace',
                                height: 1.4,
                              ),
                            ),
                          )
                        : SelectableText(
                            display.previewText!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFamily: 'monospace',
                              height: 1.4,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: kSpacingSmall),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Semantics(
                button: true,
                label: l10n.ai_tool_confirm_decline,
                child: RectangleIconButton.small(
                  icon: Icons.close,
                  iconColor: scheme.error,
                  onPressed: () => onResolve(false),
                ),
              ),
              Semantics(
                button: true,
                label: display.confirmLabel,
                child: RectangleIconButton.small(
                  icon: Icons.check,
                  iconColor: Colors.green.shade600,
                  onPressed: () => onResolve(true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

enum _ApprovalPreviewKind { sql, json, text }

class _ApprovalDisplay {
  const _ApprovalDisplay({
    required this.title,
    required this.confirmLabel,
    required this.previewKind,
    required this.previewText,
    required this.targetLabel,
    required this.danger,
    required this.dialect,
  });

  final String title;
  final String confirmLabel;
  final _ApprovalPreviewKind previewKind;
  final String? previewText;
  final String? targetLabel;
  final bool danger;
  final DialectType? dialect;
}

const int _approvalPreviewMaxChars = 4000;

String _truncateApprovalText(String text) {
  return text.length > _approvalPreviewMaxChars ? '${text.substring(0, _approvalPreviewMaxChars)}\n…' : text;
}

Map<String, Object?>? _decodeApprovalArguments(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return const {};
  try {
    final decoded = jsonDecode(text);
    if (decoded is Map) {
      return {for (final entry in decoded.entries) '${entry.key}': entry.value};
    }
    return {'value': decoded};
  } catch (_) {
    return null;
  }
}

T? _parseApprovalInput<T>(
  T Function(Map<String, dynamic>) fromJson,
  Map<String, Object?>? args,
) {
  if (args == null) return null;
  try {
    return fromJson(Map<String, dynamic>.from(args));
  } catch (_) {
    return null;
  }
}

String? _stringArg(Object? value) {
  if (value == null) return null;
  final text = '$value'.trim();
  return text.isEmpty ? null : text;
}

Object? _redactApprovalValue(Object? value) {
  if (value is Map) {
    return {
      for (final entry in value.entries)
        '${entry.key}': '${entry.key}'.toLowerCase() == 'password' ? '***' : _redactApprovalValue(entry.value),
    };
  }
  if (value is List) return [for (final item in value) _redactApprovalValue(item)];
  return value;
}

AIDBSessionModel? _resolveApprovalDbSession(
  WidgetRef ref,
  AISessionId? aiSessionId,
  String? publicSessionId,
) {
  if (aiSessionId == null || publicSessionId == null) return null;
  try {
    return ref.read(aIDBSessionsServiceProvider.notifier).dbSessionByPublicId(aiSessionId, publicSessionId);
  } catch (_) {
    return null;
  }
}

String? _dbSessionLabel(AIDBSessionModel? session) {
  if (session == null) return null;
  final schema = session.schema?.toString().trim();
  return [session.instanceName, if (schema != null && schema.isNotEmpty) schema].join(' / ');
}

String? _resolveInstanceLabel(WidgetRef ref, Object? raw) {
  if (raw == null) return null;
  final text = '$raw'.trim();
  if (text.isEmpty) return null;
  try {
    final services = ref.read(instancesServicesProvider.notifier);
    final numeric = raw is num ? raw.toInt() : int.tryParse(text);
    final instance = numeric != null
        ? services.getInstanceById(InstanceId(value: numeric))
        : services.getInstanceByName(text);
    if (instance != null) return instance.name;
  } catch (_) {}
  return text;
}

_ApprovalDisplay _resolveApprovalDisplay(
  BuildContext context,
  WidgetRef ref,
  AIAgentApprovalModel approval,
  AISessionId? sessionId,
) {
  final l10n = AppLocalizations.of(context)!;
  final permission = approval.permission;
  final toolCall = approval.toolCall;
  final method = toolCall.name.trim().isNotEmpty ? toolCall.name.trim() : (permission.target ?? '');
  final capability = permission.capability;
  final danger =
      capability == AIPermissionCapability.sqlDangerous || capability == AIPermissionCapability.platformDelete;
  final rawArgs = _decodeApprovalArguments(toolCall.arguments);
  final params = rawArgs ?? const <String, Object?>{};
  final title = switch (method) {
    'queries_run' => danger ? l10n.ai_approval_run_dangerous_sql : l10n.ai_approval_run_sql,
    'sessions_list' => l10n.ai_approval_list_sessions,
    'sessions_get' => l10n.ai_approval_get_session,
    'sessions_open' => l10n.ai_approval_open_session,
    'sessions_close' => l10n.ai_approval_close_session,
    'sessions_setSchema' => l10n.ai_approval_set_schema,
    'queries_list' => l10n.ai_approval_list_queries,
    'instances_list' => l10n.ai_approval_list_instances,
    'instances_get' => l10n.ai_approval_get_instance,
    'instances_create' => l10n.ai_approval_create_instance,
    'instances_update' => l10n.ai_approval_update_instance,
    'instances_delete' => l10n.ai_approval_delete_instance,
    'ask' => l10n.ai_approval_ask,
    'run_script' => l10n.ai_approval_run_script,
    'show_widget' => l10n.ai_approval_show_widget,
    _ => l10n.ai_permissions,
  };
  final confirmLabel = switch (method) {
    'sessions_setSchema' || 'instances_update' => l10n.ai_tool_confirm_save,
    'instances_create' => l10n.ai_tool_confirm_create,
    'instances_delete' => l10n.ai_tool_confirm_delete,
    _ when danger && method != 'queries_run' => l10n.ai_tool_confirm_delete,
    _ => l10n.ai_tool_confirm_run,
  };

  String? targetLabel;
  DialectType? dialect;
  if (method.startsWith('sessions_') || method == 'queries_run' || method == 'queries_list') {
    final publicSessionId =
        switch (method) {
          'sessions_get' => _parseApprovalInput(SessionsGetToolInputModel.fromJson, rawArgs)?.sessionId,
          'sessions_close' => _parseApprovalInput(SessionsCloseToolInputModel.fromJson, rawArgs)?.sessionId,
          'sessions_setSchema' => _parseApprovalInput(SessionsSetSchemaToolInputModel.fromJson, rawArgs)?.sessionId,
          'queries_run' => _parseApprovalInput(QueriesRunToolInputModel.fromJson, rawArgs)?.sessionId,
          'queries_list' => _parseApprovalInput(QueriesListToolInputModel.fromJson, rawArgs)?.sessionId,
          _ => null,
        } ??
        _stringArg(params['sessionId']);
    final dbSession = _resolveApprovalDbSession(ref, sessionId, _stringArg(publicSessionId));
    if (dbSession != null) {
      targetLabel = _dbSessionLabel(dbSession);
      dialect = dbSession.dbType.dialectType;
    } else if (method == 'sessions_open') {
      final input = _parseApprovalInput(SessionsOpenToolInputModel.fromJson, rawArgs);
      final rawInstance = input?.instance ?? params['instance'];
      final schema = _stringArg(input?.schema ?? params['schema']);
      final instanceLabel = _resolveInstanceLabel(ref, rawInstance);
      targetLabel = instanceLabel != null ? [instanceLabel, if (schema != null) schema].join(' / ') : schema;
    }
  } else if (method.startsWith('instances_')) {
    final targetId =
        switch (method) {
          'instances_get' => _parseApprovalInput(InstancesGetToolInputModel.fromJson, rawArgs)?.id,
          'instances_update' => _parseApprovalInput(InstancesUpdateToolInputModel.fromJson, rawArgs)?.id,
          'instances_delete' => _parseApprovalInput(InstancesDeleteToolInputModel.fromJson, rawArgs)?.id,
          _ => null,
        } ??
        params['id'];
    final targetName =
        switch (method) {
          'instances_create' => _parseApprovalInput(InstancesCreateToolInputModel.fromJson, rawArgs)?.name,
          _ => null,
        } ??
        _stringArg(params['name']);
    final instanceLabel = _resolveInstanceLabel(ref, targetId);
    targetLabel = instanceLabel ?? targetName;
  }

  _ApprovalPreviewKind previewKind = _ApprovalPreviewKind.json;
  String? previewText;
  if (method == 'queries_run') {
    final input = _parseApprovalInput(QueriesRunToolInputModel.fromJson, rawArgs);
    final sql = (input?.sql ?? _stringArg(params['sql']))?.trim();
    if (sql != null && sql.isNotEmpty) {
      previewKind = _ApprovalPreviewKind.sql;
      previewText = _truncateApprovalText(sql);
      final publicSessionId = input?.sessionId ?? _stringArg(params['sessionId']);
      dialect = _resolveApprovalDbSession(ref, sessionId, publicSessionId)?.dbType.dialectType ?? dialect;
    }
  } else if (method == 'run_script') {
    final input = _parseApprovalInput(RunScriptToolInputModel.fromJson, rawArgs);
    final source = (input?.source ?? _stringArg(params['source']))?.trim();
    if (source != null && source.isNotEmpty) {
      previewKind = _ApprovalPreviewKind.text;
      previewText = _truncateApprovalText(source);
    }
  }

  if (previewText == null) {
    if (rawArgs == null) {
      final raw = toolCall.arguments.trim();
      if (raw.isNotEmpty) {
        previewKind = _ApprovalPreviewKind.text;
        previewText = _truncateApprovalText(raw);
      }
    } else if (params.isNotEmpty) {
      try {
        previewKind = _ApprovalPreviewKind.json;
        previewText = _truncateApprovalText(
          const JsonEncoder.withIndent('  ').convert(_redactApprovalValue(params)),
        );
      } catch (_) {
        previewKind = _ApprovalPreviewKind.text;
        previewText = _truncateApprovalText('$params');
      }
    }
  }

  return _ApprovalDisplay(
    title: title,
    confirmLabel: confirmLabel,
    previewKind: previewKind,
    previewText: previewText,
    targetLabel: targetLabel,
    danger: danger,
    dialect: dialect,
  );
}

/// Letter shown beside an option, A for the first.
String askOptionLetter(int index) {
  if (index < 0 || index > 25) return '${index + 1}';
  return String.fromCharCode(65 + index);
}

/// Packs picked options and an optional custom line into the tool result.
AskToolOutputModel? encodeAskAnswer({required List<AskOptionModel> selected, String custom = ''}) {
  final answers = [...selected];
  final trimmed = custom.trim();
  if (trimmed.isNotEmpty) {
    answers.add(AskOptionModel(id: 'custom', label: trimmed));
  }
  if (answers.isEmpty) return null;
  final first = answers.first;
  if (answers.length == 1) {
    return AskToolOutputModel(status: ToolResultStatus.ok, id: first.id, label: first.label);
  }
  return AskToolOutputModel(
    status: ToolResultStatus.ok,
    multiple: true,
    id: first.id,
    label: first.label,
    ids: [for (final answer in answers) answer.id],
    labels: [for (final answer in answers) answer.label],
  );
}

/// 保存 ask 问题卡片在提交前的 UI 状态。
class AIAgentAskController extends ChangeNotifier {
  AIAgentAskController(this.question) {
    custom.addListener(_onCustomChanged);
  }

  final AskQuestionModel question;
  final TextEditingController custom = TextEditingController();
  final FocusNode customFocus = FocusNode();
  final Set<String> _picked = {};

  bool get multiple => question.multiple;
  String get customLetter => askOptionLetter(question.options.length);
  bool isPicked(AskOptionModel option) => _picked.contains(option.id);
  bool get canSubmit => custom.text.trim().isNotEmpty || _picked.isNotEmpty;

  List<AskOptionModel> get selectedOptions => [
    for (final option in question.options)
      if (_picked.contains(option.id)) option,
  ];

  AskToolOutputModel? buildAnswer() => encodeAskAnswer(selected: selectedOptions, custom: custom.text);

  void toggle(AskOptionModel option) {
    if (multiple) {
      if (!_picked.add(option.id)) _picked.remove(option.id);
    } else {
      _picked
        ..clear()
        ..add(option.id);
      custom.clear();
    }
    notifyListeners();
  }

  void focusCustom() {
    if (!multiple && _picked.isNotEmpty) {
      _picked.clear();
      notifyListeners();
    }
    customFocus.requestFocus();
  }

  void clearPickedForCustom() {
    if (multiple || _picked.isEmpty || custom.text.trim().isEmpty) return;
    _picked.clear();
    notifyListeners();
  }

  void _onCustomChanged() {
    if (!multiple && _picked.isNotEmpty && custom.text.trim().isNotEmpty) {
      _picked.clear();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    custom.removeListener(_onCustomChanged);
    custom.dispose();
    customFocus.dispose();
    super.dispose();
  }
}

/// 输入框上方浮窗中的 AI 提问面板（FanCAD ask 协议，OpenHare 视觉风格）
class AIAgentAskCard extends StatefulWidget {
  final AskQuestionModel question;
  final void Function(AskToolOutputModel answer) onSubmit;
  final VoidCallback onCancel;

  const AIAgentAskCard({
    super.key,
    required this.question,
    required this.onSubmit,
    required this.onCancel,
  });

  @override
  State<AIAgentAskCard> createState() => _AIAgentAskCardState();
}

class _AIAgentAskCardState extends State<AIAgentAskCard> {
  late final AIAgentAskController _controller = AIAgentAskController(widget.question);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_controller.canSubmit) return;
    final answer = _controller.buildAnswer();
    if (answer == null) return;
    widget.onSubmit(answer);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context)!;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onCancel,
        const SingleActivator(LogicalKeyboardKey.enter): _submit,
      },
      child: Focus(
        autofocus: true,
        child: ListenableBuilder(
          listenable: _controller,
          builder: (context, _) {
            final question = _controller.question;
            return Container(
              key: const Key('ai-ask-card'),
              padding: const EdgeInsets.all(kSpacingSmall),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AIPanelHeader(
                    icon: Icons.chat_bubble_outline,
                    title: l10n.ai_ask_title,
                  ),
                  const SizedBox(height: kSpacingSmall),
                  Text(
                    question.question,
                    style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.4),
                  ),
                  const SizedBox(height: kSpacingSmall),
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 260),
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < question.options.length; i++)
                              _AskOptionRow(
                                option: question.options[i],
                                letter: askOptionLetter(i),
                                selected: _controller.isPicked(question.options[i]),
                                multiple: _controller.multiple,
                                onTap: () => _controller.toggle(question.options[i]),
                              ),
                            if (question.allowCustom)
                              Padding(
                                padding: const EdgeInsets.only(top: kSpacingTiny),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 24,
                                      child: Text(
                                        _controller.customLetter,
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: theme.colorScheme.onSurfaceVariant,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: TextField(
                                        controller: _controller.custom,
                                        focusNode: _controller.customFocus,
                                        decoration: InputDecoration(
                                          isDense: true,
                                          hintText: l10n.ai_ask_other,
                                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                          enabledBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(8),
                                            borderSide: BorderSide(color: scheme.outlineVariant),
                                          ),
                                          focusedBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(8),
                                            borderSide: BorderSide(color: scheme.primary),
                                          ),
                                          contentPadding: const EdgeInsets.symmetric(
                                            horizontal: kSpacingSmall,
                                            vertical: kSpacingSmall,
                                          ),
                                        ),
                                        onTap: _controller.focusCustom,
                                        onChanged: (_) => _controller.clearPickedForCustom(),
                                        onSubmitted: (_) => _submit(),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: kSpacingSmall),
                  const PixelDivider(),
                  const SizedBox(height: kSpacingTiny),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: widget.onCancel,
                        child: Text(l10n.ai_ask_skip),
                      ),
                      const SizedBox(width: kSpacingTiny),
                      FilledButton(
                        onPressed: _controller.canSubmit ? _submit : null,
                        child: Text(l10n.ai_ask_continue),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _AskOptionRow extends StatelessWidget {
  final AskOptionModel option;
  final String letter;
  final bool selected;
  final bool multiple;
  final VoidCallback onTap;

  const _AskOptionRow({
    required this.option,
    required this.letter,
    required this.selected,
    required this.multiple,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? scheme.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          hoverColor: scheme.surfaceContainerLow,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: kSpacingSmall, vertical: kSpacingSmall),
            child: Row(
              children: [
                SizedBox(
                  width: 24,
                  child: Text(
                    letter,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    option.label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: selected ? scheme.onPrimaryContainer : scheme.onSurface,
                    ),
                  ),
                ),
                if (multiple)
                  Icon(
                    selected ? Icons.check_box : Icons.check_box_outline_blank,
                    size: kIconSizeSmall,
                    color: selected ? scheme.primary : scheme.onSurfaceVariant,
                  )
                else if (selected)
                  Icon(Icons.check_circle, size: kIconSizeSmall, color: scheme.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 上下文压缩确认卡片
class AIAgentCompactCard extends StatelessWidget {
  final ValueChanged<bool> onResolve;

  const AIAgentCompactCard({super.key, required this.onResolve});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Container(
      key: const Key('ai-compact-card'),
      padding: const EdgeInsets.all(kSpacingSmall),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AIPanelHeader(
            icon: Icons.compress,
            title: l10n.ai_compact_title,
          ),
          const SizedBox(height: kSpacingSmall),
          Text(l10n.ai_compact_body, style: theme.textTheme.bodySmall),
          const SizedBox(height: kSpacingSmall),
          const PixelDivider(),
          const SizedBox(height: kSpacingTiny),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => onResolve(false),
                child: Text(l10n.ai_compact_cancel),
              ),
              const SizedBox(width: kSpacingTiny),
              FilledButton(
                onPressed: () => onResolve(true),
                child: Text(l10n.ai_compact_continue),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
