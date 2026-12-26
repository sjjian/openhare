import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_chat_permission.dart';
import 'package:client/models/ai_chat_tools.dart';
import 'package:client/l10n/app_localizations.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/divider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 对话内工具调用审批卡片
class AIChatApprovalCard extends StatelessWidget {
  final AIChatSessionApprovalRequestModel request;
  final ValueChanged<bool> onResolve;

  const AIChatApprovalCard({
    super.key,
    required this.request,
    required this.onResolve,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final method = request.target ?? '';
    final targetLabel = request.targetLabel?.trim() ?? '';
    final preview = request.preview?.trim() ?? '';
    final title = switch (method) {
      'queries_run' =>
        request.action == AIChatPermissionAction.delete
            ? l10n.ai_chat_approval_run_dangerous_sql
            : l10n.ai_chat_approval_run_sql,
      'sessions_open' => l10n.ai_chat_approval_open_session,
      'sessions_close' => l10n.ai_chat_approval_close_session,
      'sessions_setSchema' => l10n.ai_chat_approval_set_schema,
      'instances_create' => l10n.ai_chat_approval_create_instance,
      'instances_update' => l10n.ai_chat_approval_update_instance,
      'instances_delete' => l10n.ai_chat_approval_delete_instance,
      _ => request.title ?? request.type.description,
    };
    return Container(
      key: const Key('ai-chat-approval-card'),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      padding: const EdgeInsets.fromLTRB(kSpacingMedium, kSpacingSmall, kSpacingSmall, kSpacingSmall),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.shield_outlined, size: kIconSizeSmall, color: theme.colorScheme.primary),
              const SizedBox(width: kSpacingTiny),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (targetLabel.isNotEmpty) ...[
                const SizedBox(width: kSpacingSmall),
                Flexible(
                  child: Text(
                    targetLabel,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: kSpacingSmall),
          Text(
            '$method · ${request.action.name}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontFamily: 'monospace',
            ),
          ),
          if (preview.isNotEmpty) ...[
            const SizedBox(height: kSpacingSmall),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: SingleChildScrollView(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(kSpacingSmall),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: theme.colorScheme.outlineVariant),
                    ),
                    child: SelectableText(
                      preview,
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
              TextButton(
                onPressed: () => onResolve(false),
                child: Text(l10n.ai_chat_tool_confirm_decline),
              ),
              const SizedBox(width: kSpacingTiny),
              FilledButton(
                onPressed: () => onResolve(true),
                child: Text(l10n.ai_chat_tool_confirm_run),
              ),
            ],
          ),
        ],
      ),
    );
  }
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
class AIChatAskController extends ChangeNotifier {
  AIChatAskController(this.question) {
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
class AIChatAskCard extends StatefulWidget {
  final AskQuestionModel question;
  final void Function(AskToolOutputModel answer) onSubmit;
  final VoidCallback onCancel;

  const AIChatAskCard({
    super.key,
    required this.question,
    required this.onSubmit,
    required this.onCancel,
  });

  @override
  State<AIChatAskCard> createState() => _AIChatAskCardState();
}

class _AIChatAskCardState extends State<AIChatAskCard> {
  late final AIChatAskController _controller = AIChatAskController(widget.question);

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
              key: const Key('ai-chat-ask-card'),
              padding: const EdgeInsets.all(kSpacingSmall),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(Icons.chat_bubble_outline, size: kIconSizeSmall, color: scheme.primary),
                      const SizedBox(width: kSpacingTiny),
                      Text(l10n.ai_chat_ask_title, style: theme.textTheme.titleSmall),
                    ],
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
                                          hintText: l10n.ai_chat_ask_other,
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
                        child: Text(l10n.ai_chat_ask_skip),
                      ),
                      const SizedBox(width: kSpacingTiny),
                      FilledButton(
                        onPressed: _controller.canSubmit ? _submit : null,
                        child: Text(l10n.ai_chat_ask_continue),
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
class AIChatCompactCard extends StatelessWidget {
  final ValueChanged<bool> onResolve;

  const AIChatCompactCard({super.key, required this.onResolve});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Container(
      key: const Key('ai-chat-compact-card'),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      padding: const EdgeInsets.fromLTRB(kSpacingMedium, kSpacingSmall, kSpacingSmall, kSpacingSmall),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.compress, size: kIconSizeSmall, color: theme.colorScheme.primary),
              const SizedBox(width: kSpacingTiny),
              Text(
                l10n.ai_chat_compact_title,
                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: kSpacingSmall),
          Text(l10n.ai_chat_compact_body, style: theme.textTheme.bodySmall),
          const SizedBox(height: kSpacingSmall),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => onResolve(false),
                child: Text(l10n.ai_chat_compact_cancel),
              ),
              const SizedBox(width: kSpacingTiny),
              FilledButton(
                onPressed: () => onResolve(true),
                child: Text(l10n.ai_chat_compact_continue),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
