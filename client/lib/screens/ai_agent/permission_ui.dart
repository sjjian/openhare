import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_permission.dart';
import 'package:client/widgets/const.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 权限能力的本地化名称，供 AI 对话与设置页共用。
String aiPermissionCapabilityLabel(AppLocalizations l10n, AIPermissionCapability capability) {
  return switch (capability) {
    AIPermissionCapability.sqlQuery => l10n.ai_permission_cap_sql_query,
    AIPermissionCapability.sqlModify => l10n.ai_permission_cap_sql_modify,
    AIPermissionCapability.sqlDangerous => l10n.ai_permission_cap_sql_dangerous,
    AIPermissionCapability.platformCreate => l10n.ai_permission_cap_platform_create,
    AIPermissionCapability.platformDelete => l10n.ai_permission_cap_platform_delete,
  };
}

/// 权限能力的说明文字。
String aiPermissionCapabilityDescription(AppLocalizations l10n, AIPermissionCapability capability) {
  return switch (capability) {
    AIPermissionCapability.sqlQuery => l10n.ai_permission_cap_sql_query_desc,
    AIPermissionCapability.sqlModify => l10n.ai_permission_cap_sql_modify_desc,
    AIPermissionCapability.sqlDangerous => l10n.ai_permission_cap_sql_dangerous_desc,
    AIPermissionCapability.platformCreate => l10n.ai_permission_cap_platform_create_desc,
    AIPermissionCapability.platformDelete => l10n.ai_permission_cap_platform_delete_desc,
  };
}

/// 权限领域图标：SQL 数据用执行按钮图标，平台能力用服务/资源图标。
IconData aiPermissionDomainIcon(AIPermissionDomain domain) {
  return switch (domain) {
    AIPermissionDomain.sql => Icons.play_circle_outline_rounded,
    AIPermissionDomain.platform => Icons.dns_outlined,
  };
}

/// 权限领域图标颜色：SQL 用绿色，平台用主题色。
Color aiPermissionDomainColor(BuildContext context, AIPermissionDomain domain) {
  return switch (domain) {
    AIPermissionDomain.sql => Colors.green.shade600,
    AIPermissionDomain.platform => Theme.of(context).colorScheme.primary,
  };
}

/// 权限决策的本地化名称。
String aiPermissionDecisionLabel(AppLocalizations l10n, AIPermissionDecision decision) {
  return switch (decision) {
    AIPermissionDecision.allow => l10n.ai_permission_allow,
    AIPermissionDecision.ask => l10n.ai_permission_ask,
    AIPermissionDecision.deny => l10n.ai_permission_deny,
  };
}

/// AI 对话权限编辑器：SQL / 平台能力项 + 同时打开会话上限。
class AIPermissionPolicyEditor extends StatelessWidget {
  final AIPermissionPolicyModel policy;
  final ValueChanged<AIPermissionPolicyModel> onChanged;
  final EdgeInsetsGeometry padding;

  const AIPermissionPolicyEditor({
    super.key,
    required this.policy,
    required this.onChanged,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final domain in AIPermissionDomain.values) ...[
            for (final capability in aiPermissionCapabilitiesOf(domain))
              SizedBox(
                height: 30,
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Text.rich(
                            TextSpan(
                              style: theme.textTheme.bodySmall,
                              children: [
                                WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: Icon(
                                      aiPermissionDomainIcon(domain),
                                      size: 14,
                                      color: aiPermissionDomainColor(context, domain),
                                    ),
                                  ),
                                ),
                                TextSpan(text: aiPermissionCapabilityLabel(l10n, capability)),
                              ],
                            ),
                          ),
                          const SizedBox(width: kSpacingSmall),
                          Expanded(
                            child: Text(
                              aiPermissionCapabilityDescription(l10n, capability),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _PermissionDecisionSelector(
                      value: resolveAIPermission(policy: policy, capability: capability),
                      labelOf: (decision) => aiPermissionDecisionLabel(l10n, decision),
                      onChanged: (decision) {
                        onChanged(
                          withAIPermissionRule(
                            policy,
                            AIPermissionRuleModel(capability: capability, decision: decision),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            if (domain != AIPermissionDomain.values.last) const SizedBox(height: kSpacingTiny),
          ],
          SizedBox(
            height: 30,
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Text.rich(
                        TextSpan(
                          style: theme.textTheme.bodySmall,
                          children: [
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: Icon(
                                  aiPermissionDomainIcon(AIPermissionDomain.platform),
                                  size: 14,
                                  color: aiPermissionDomainColor(context, AIPermissionDomain.platform),
                                ),
                              ),
                            ),
                            TextSpan(text: l10n.ai_permission_max_sessions),
                          ],
                        ),
                      ),
                      const SizedBox(width: kSpacingSmall),
                      Expanded(
                        child: Text(
                          l10n.ai_permission_max_sessions_hint,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                AIPermissionMaxOpenSessionsField(
                  value: policy.maxOpenSessions,
                  onChanged: (value) => onChanged(withAIPermissionMaxOpenSessions(policy, value)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PermissionDecisionSelector extends StatelessWidget {
  final AIPermissionDecision value;
  final String Function(AIPermissionDecision) labelOf;
  final ValueChanged<AIPermissionDecision> onChanged;

  const _PermissionDecisionSelector({
    required this.value,
    required this.labelOf,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 28,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final decision in AIPermissionDecision.values)
            _PermissionDecisionOption(
              label: labelOf(decision),
              selected: decision == value,
              onTap: () => onChanged(decision),
            ),
        ],
      ),
    );
  }
}

class _PermissionDecisionOption extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PermissionDecisionOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: selected ? scheme.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}

class AIPermissionMaxOpenSessionsField extends StatefulWidget {
  final int value;
  final ValueChanged<int> onChanged;

  const AIPermissionMaxOpenSessionsField({super.key, required this.value, required this.onChanged});

  @override
  State<AIPermissionMaxOpenSessionsField> createState() => AIPermissionMaxOpenSessionsFieldState();
}

class AIPermissionMaxOpenSessionsFieldState extends State<AIPermissionMaxOpenSessionsField> {
  late final TextEditingController _controller = TextEditingController(text: '${widget.value}');
  final FocusNode _focusNode = FocusNode();

  @override
  void didUpdateWidget(covariant AIPermissionMaxOpenSessionsField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && !_focusNode.hasFocus) {
      _controller.text = '${widget.value}';
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: _focusNode,
      builder: (context, _) => Container(
        width: 120,
        height: 28,
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: _focusNode.hasFocus ? theme.colorScheme.primary : theme.colorScheme.outlineVariant,
          ),
        ),
        child: TextField(
          controller: _controller,
          focusNode: _focusNode,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textAlign: TextAlign.left,
          textAlignVertical: TextAlignVertical.center,
          style: theme.textTheme.bodySmall,
          decoration: const InputDecoration(
            isDense: true,
            border: InputBorder.none,
            contentPadding: EdgeInsets.symmetric(horizontal: 8),
          ),
          onChanged: (text) {
            final parsed = int.tryParse(text);
            if (parsed == null) return;
            final clamped = parsed.clamp(0, maxAIPermissionMaxOpenSessions);
            if (clamped != parsed) {
              _controller.text = '$clamped';
              _controller.selection = TextSelection.collapsed(offset: '$clamped'.length);
            }
            widget.onChanged(clamped);
          },
          onSubmitted: (text) {
            final parsed = int.tryParse(text);
            if (parsed == null) {
              _controller.text = '${widget.value}';
              return;
            }
            final clamped = parsed.clamp(0, maxAIPermissionMaxOpenSessions);
            _controller.text = '$clamped';
            widget.onChanged(clamped);
          },
        ),
      ),
    );
  }
}
