import 'package:ai_agent/ai_agent.dart';
import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_chat.dart';
import 'package:client/models/ai_chat_permission.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/screens/ai_chat/chat_budget.dart';
import 'package:client/screens/ai_chat/chat_image.dart';
import 'package:client/screens/ai_chat/permission_ui.dart';
import 'package:client/repositories/ai/permission.dart';
import 'package:client/services/ai/ai_config.dart';
import 'package:client/services/ai/sessions.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/floating_panel.dart';
import 'package:client/widgets/menu.dart';
import 'package:client/widgets/mention_text.dart';
import 'package:client/widgets/tooltip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 聊天输入框外壳：图片附件、输入框、模型选择、预算、清空/发送/停止。
///
/// Session 和独立 AI 模式共用；`mentionCandidatesBuilder` / `mentionItemBuilder`
/// 由调用方注入各自的 @ 提及逻辑（表名或数据库实例）。
class AIChatComposerCard extends ConsumerStatefulWidget {
  final AIChatSessionId sessionId;
  final AIChatSessionModel session;
  final AIChatInteractionModel interaction;
  final List<LlmImage> pendingImages;
  final ValueChanged<LlmImage> onRemoveImage;
  final Future<void> Function() onPickImages;
  final LLMAgentsModel llmAgents;
  final MentionTextEditingController controller;
  final TextEditingController modelSearchTextController;
  final MentionCandidatesBuilder mentionCandidatesBuilder;
  final MentionItemBuilder mentionItemBuilder;
  final List<Widget> toolbarLeading;
  final Future<void> Function() onSubmit;
  final EdgeInsetsGeometry padding;

  /// 可选的输入框上方浮窗内容（例如 ask 提问）。
  final Widget? floatingPanel;

  const AIChatComposerCard({
    super.key,
    required this.sessionId,
    required this.session,
    required this.interaction,
    required this.pendingImages,
    required this.onRemoveImage,
    required this.onPickImages,
    required this.llmAgents,
    required this.controller,
    required this.modelSearchTextController,
    required this.mentionCandidatesBuilder,
    required this.mentionItemBuilder,
    this.toolbarLeading = const [],
    required this.onSubmit,
    this.padding = const EdgeInsets.fromLTRB(kSpacingSmall - 5, 0, kSpacingSmall, 0),
    this.floatingPanel,
  });

  @override
  ConsumerState<AIChatComposerCard> createState() => _AIChatComposerCardState();
}

class _AIChatComposerCardState extends ConsumerState<AIChatComposerCard> {
  final LayerLink _floatingPanelLink = LayerLink();
  final GlobalKey _composerAnchorKey = GlobalKey();
  final OverlayPortalController _floatingPanelController = OverlayPortalController();
  bool _floatingPanelShown = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onInputChanged);
    _syncFloatingPanel();
  }

  @override
  void didUpdateWidget(covariant AIChatComposerCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.floatingPanel != null) != (widget.floatingPanel != null)) {
      _syncFloatingPanel();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onInputChanged);
    if (_floatingPanelShown && _floatingPanelController.isShowing) {
      _floatingPanelController.hide();
    }
    super.dispose();
  }

  void _syncFloatingPanel() {
    final shouldShow = widget.floatingPanel != null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (shouldShow == _floatingPanelShown) return;
      _floatingPanelShown = shouldShow;
      if (shouldShow) {
        _floatingPanelController.show();
      } else {
        _floatingPanelController.hide();
      }
    });
  }

  Widget _buildFloatingPanelOverlay(BuildContext context) {
    final panel = widget.floatingPanel;
    if (panel == null) return const SizedBox.shrink();
    return FloatingPanelOverlay(
      link: _floatingPanelLink,
      anchorKey: _composerAnchorKey,
      child: panel,
    );
  }

  void _onInputChanged() {
    setState(() {});
  }

  bool _hasInputContent() {
    final text = widget.controller.displayText;
    return text.trim().isNotEmpty || widget.pendingImages.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final services = ref.read(aIChatSessionServiceProvider.notifier);
    final progress = widget.session.progress;
    final interaction = widget.interaction;
    final sessionId = widget.sessionId;
    final pendingImages = widget.pendingImages;
    final llmAgents = widget.llmAgents;
    final vision = llmAgents.lastUsedLLMAgent?.setting.vision ?? false;
    final canSend = llmAgents.lastUsedLLMAgent != null && !interaction.busy && _hasInputContent();

    return Padding(
      padding: widget.padding,
      child: OverlayPortal(
        controller: _floatingPanelController,
        overlayLocation: OverlayChildLocation.rootOverlay,
        overlayChildBuilder: _buildFloatingPanelOverlay,
        child: CompositedTransformTarget(
          key: _composerAnchorKey,
          link: _floatingPanelLink,
          child: Container(
            padding: const EdgeInsets.fromLTRB(kSpacingSmall, kSpacingSmall, kSpacingSmall, kSpacingTiny),
            // 设置一个圆角
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow, // 输入框背景色
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant, // 输入框边框颜色
              ),
            ),
            child: Column(
              children: [
                if (pendingImages.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: kSpacingSmall),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Wrap(
                        spacing: kSpacingSmall,
                        runSpacing: kSpacingSmall,
                        children: [
                          for (final image in pendingImages)
                            ChatImageThumbnail(
                              key: ValueKey(image.id),
                              image: image,
                              size: 64,
                              onRemove: interaction.busy ? null : () => widget.onRemoveImage(image),
                            ),
                        ],
                      ),
                    ),
                  ),
                // 输入框：回车发送由上层 onSubmit 校验，避免空内容被消费。
                MentionTextField(
                  controller: widget.controller,
                  style: Theme.of(context).textTheme.bodyMedium,
                  textAlignVertical: TextAlignVertical.center,
                  minLines: 1,
                  maxLines: 5,
                  enabled: !interaction.busy,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    hintText: AppLocalizations.of(context)!.ai_chat_input_tip,
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: kSpacingSmall, horizontal: kSpacingTiny),
                  ),
                  mentionCandidatesBuilder: widget.mentionCandidatesBuilder,
                  mentionItemBuilder: widget.mentionItemBuilder,
                  mentionOverlayLink: _floatingPanelLink,
                  mentionOverlayAnchorKey: _composerAnchorKey,
                  mentionOverlayHeader: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      kSpacingSmall + kSpacingTiny,
                      kSpacingSmall,
                      kSpacingSmall,
                      kSpacingTiny,
                    ),
                    child: Text(
                      AppLocalizations.of(context)!.ai_chat_mention_db_resources,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  onSubmitted: (llmAgents.lastUsedLLMAgent != null && !interaction.busy)
                      ? (_) => widget.onSubmit()
                      : null,
                ),
                const SizedBox(height: kSpacingSmall),
                // 工具栏
                Row(
                  children: [
                    const SizedBox(width: kSpacingTiny),
                    // 模型选择
                    ModelSelectorWidget(
                      llmAgents: llmAgents,
                      modelSearchTextController: widget.modelSearchTextController,
                    ),
                    for (final leading in widget.toolbarLeading) ...[
                      const SizedBox(width: kSpacingTiny),
                      leading,
                    ],
                    const SizedBox(width: kSpacingTiny),
                    RectangleIconButton.small(
                      tooltip: AppLocalizations.of(context)!.ai_chat_attach_image,
                      icon: Icons.add_photo_alternate_outlined,
                      onPressed: (interaction.busy || !vision) ? null : widget.onPickImages,
                    ),
                    const Spacer(),
                    AIChatBudgetIndicator(progress: progress),
                    const SizedBox(width: kSpacingTiny),
                    AIChatPermissionButton(
                      sessionId: sessionId,
                      session: widget.session,
                      enabled: !interaction.busy,
                    ),
                    const SizedBox(width: kSpacingTiny),
                    // 发送消息 / 中止生成
                    interaction.busy
                        ? RectangleIconButton(
                            size: kIconButtonSizeSmall,
                            iconSize: kIconSizeMedium,
                            padding: 2,
                            tooltip: AppLocalizations.of(context)!.button_tooltip_stop_chat,
                            icon: Icons.stop_circle,
                            onPressed: () => services.cancelChat(sessionId),
                          )
                        : RectangleIconButton.small(
                            tooltip: AppLocalizations.of(context)!.button_tooltip_send_message,
                            icon: Icons.send,
                            onPressed: canSend ? () => widget.onSubmit() : null,
                          ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 输入框工具栏上的胶囊按钮外壳。
class _ComposerToolbarPill extends StatelessWidget {
  final Widget child;
  final bool highlighted;
  final double? maxWidth;

  const _ComposerToolbarPill({
    required this.child,
    this.highlighted = false,
    this.maxWidth,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: maxWidth == null ? null : BoxConstraints(maxWidth: maxWidth!),
      padding: const EdgeInsets.fromLTRB(kSpacingSmall, kSpacingTiny, kSpacingSmall, kSpacingTiny),
      decoration: BoxDecoration(
        color: highlighted
            ? scheme.primaryContainer
            : scheme.surfaceContainerLowest, // 模型选择工具栏背景色, 父组件背景色是 surfaceContainer
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: highlighted ? scheme.primary : scheme.outlineVariant, // 模型选择工具栏边框颜色
        ),
      ),
      child: child,
    );
  }
}

/// 模型选择器组件
class ModelSelectorWidget extends ConsumerStatefulWidget {
  final LLMAgentsModel llmAgents;
  final TextEditingController modelSearchTextController;

  const ModelSelectorWidget({super.key, required this.llmAgents, required this.modelSearchTextController});

  @override
  ConsumerState<ModelSelectorWidget> createState() => _ModelSelectorWidgetState();
}

class _ModelSelectorWidgetState extends ConsumerState<ModelSelectorWidget> {
  void _onModelSearchChanged() {
    setState(() {});
  }

  List<LLMAgentModel> _filteredAgents(LLMAgentsModel llmAgents, String searchText) {
    if (searchText.isEmpty) {
      return llmAgents.agents.values.toList();
    }
    return llmAgents.agents.values
        .where((agent) => agent.setting.name.toLowerCase().contains(searchText.toLowerCase()))
        .toList();
  }

  bool _isModelSelected(LLMAgentsModel llmAgents, LLMAgentModel agent) {
    return llmAgents.lastUsedLLMAgent?.id == agent.id;
  }

  @override
  Widget build(BuildContext context) {
    // 模型选择工具栏
    final modelToolWidget = _ComposerToolbarPill(
      maxWidth: 120,
      child: Text(
        widget.llmAgents.lastUsedLLMAgent?.setting.name ?? "-",
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );

    return OverlayMenu(
      isAbove: true,
      spacing: kSpacingTiny,
      tabs: [
        for (var agent in _filteredAgents(widget.llmAgents, widget.modelSearchTextController.text))
          OverlayMenuItem(
            height: 24,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(kSpacingSmall, 0, kSpacingSmall, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  children: [
                    // 如果agent是当前选中的模型，则显示选中状态
                    _isModelSelected(widget.llmAgents, agent)
                        ? const Icon(
                            Icons.check_circle,
                            size: kIconSizeSmall,
                            color: Colors.green,
                          )
                        : const Icon(
                            Icons.circle_outlined,
                            size: kIconSizeSmall,
                          ),
                    const SizedBox(width: kSpacingTiny),
                    Expanded(
                      child: TooltipText(text: agent.setting.name, style: Theme.of(context).textTheme.bodySmall),
                    ),
                  ],
                ),
              ),
            ),
            onTabSelected: () {
              ref.read(lLMAgentServiceProvider.notifier).updateLastUsedLLMAgent(agent.id);
            },
          ),
      ],
      header: OverlayMenuHeader(height: 10, child: SizedBox()), // 顶部空间
      footer: OverlayMenuFooter(
        height: 36,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kSpacingSmall, kSpacingTiny, kSpacingSmall, kSpacingTiny),
          child: SearchBarTheme(
            data: SearchBarThemeData(
              textStyle: WidgetStatePropertyAll(Theme.of(context).textTheme.bodySmall),
              backgroundColor: WidgetStatePropertyAll(
                Theme.of(context).colorScheme.surfaceContainerLowest,
              ), // 模型选择工具栏搜索框背景色
              elevation: const WidgetStatePropertyAll(0),
              constraints: const BoxConstraints(minHeight: 24),
            ),
            child: SearchBar(
              side: WidgetStatePropertyAll(
                BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant, // 模型选择工具栏搜索框边框颜色
                ),
              ),
              controller: widget.modelSearchTextController,
              onChanged: (value) {
                _onModelSearchChanged();
              },
              trailing: const [
                Icon(
                  Icons.search,
                  size: kIconSizeSmall,
                ),
              ],
            ),
          ),
        ),
      ),
      child: modelToolWidget,
    );
  }
}

/// 输入框工具栏权限按钮。
///
/// 点击后在输入框上方展开当前 AI 会话的工具权限策略；对话运行中禁用。
class AIChatPermissionButton extends ConsumerWidget {
  static const double _menuWidth = 320;

  final AIChatSessionId sessionId;
  final AIChatSessionModel session;
  final bool enabled;

  const AIChatPermissionButton({
    super.key,
    required this.sessionId,
    required this.session,
    required this.enabled,
  });

  AIChatPermissionDecision _decision(
    AIChatPermissionPolicyModel permissions,
    AIChatPermissionAction action,
  ) {
    return resolveAIChatPermission(
      policy: permissions,
      type: AIChatPermissionTypes.toolCall,
      action: action,
    );
  }

  bool _isDefault(
    AIChatPermissionPolicyModel permissions,
    AIChatPermissionAction action,
  ) {
    return _decision(permissions, action) == defaultAIChatPermissionDecision(AIChatPermissionTypes.toolCall, action);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final permissions = session.permissions;
    final nonDefault = AIChatPermissionAction.values.any((action) => !_isDefault(permissions, action));
    final summary = [
      for (final action in AIChatPermissionAction.values)
        '${aiChatPermissionActionLabel(l10n, action)}: ${aiChatPermissionDecisionLabel(l10n, _decision(permissions, action))}',
    ].join('\n');

    final pill = _ComposerToolbarPill(
      highlighted: nonDefault,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.shield_outlined,
            size: kIconSizeSmall,
            color: enabled ? (nonDefault ? scheme.primary : scheme.onSurface) : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: kSpacingTiny),
          Text(
            l10n.ai_chat_permission_button,
            style: theme.textTheme.bodySmall?.copyWith(
              color: enabled ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
    final trigger = Tooltip(
      message: summary,
      waitDuration: const Duration(milliseconds: 250),
      child: pill,
    );
    if (!enabled) return trigger;

    final sessionService = ref.read(aIChatSessionsServiceProvider.notifier);
    return OverlayMenu(
      isAbove: true,
      spacing: kSpacingTiny,
      maxWidth: _menuWidth,
      maxHeight: 420,
      closeOnSelectItem: false,
      header: OverlayMenuHeader.tile(
        icon: Icons.shield_outlined,
        title: l10n.ai_chat_permissions,
        subtitle: l10n.ai_chat_permission_hint,
      ),
      footer: OverlayMenuFooter(
        height: 36,
        onTap: nonDefault
            ? () {
                sessionService.updateSessionPermissions(
                  sessionId,
                  session.permissions.copyWith(
                    rules: [
                      for (final rule in session.permissions.rules)
                        if (rule.permissionTypeId != AIChatPermissionTypes.toolCall.id) rule,
                    ],
                  ),
                );
              }
            : null,
        child: SizedBox(
          width: _menuWidth,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: kSpacingSmall),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.restart_alt,
                    size: kIconSizeSmall,
                    color: nonDefault ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: kSpacingTiny),
                  Text(
                    l10n.ai_chat_permission_reset,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: nonDefault ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      tabs: [
        for (final action in AIChatPermissionAction.values)
          OverlayMenuItem(
            height: 32,
            child: SizedBox(
              width: _menuWidth,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: kSpacingSmall),
                child: Row(
                  children: [
                    Expanded(child: Text(aiChatPermissionActionLabel(l10n, action), style: theme.textTheme.bodySmall)),
                    _PermissionDecisionSelector(
                      value: _decision(permissions, action),
                      labelOf: (decision) => aiChatPermissionDecisionLabel(l10n, decision),
                      onChanged: (decision) {
                        sessionService.setPermission(
                          sessionId,
                          AIChatPermissionTypes.toolCall,
                          action,
                          decision,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
      child: trigger,
    );
  }
}

class _PermissionDecisionSelector extends StatelessWidget {
  final AIChatPermissionDecision value;
  final String Function(AIChatPermissionDecision) labelOf;
  final ValueChanged<AIChatPermissionDecision> onChanged;

  const _PermissionDecisionSelector({
    required this.value,
    required this.labelOf,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final decision in AIChatPermissionDecision.values)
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

class _PermissionDecisionOption extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PermissionDecisionOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_PermissionDecisionOption> createState() => _PermissionDecisionOptionState();
}

class _PermissionDecisionOptionState extends State<_PermissionDecisionOption> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: widget.selected
                ? scheme.primaryContainer
                : _hovering
                ? scheme.surfaceContainer
                : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            widget.label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: widget.selected ? scheme.onSurface : scheme.onSurfaceVariant,
              fontWeight: widget.selected ? FontWeight.w600 : null,
            ),
          ),
        ),
      ),
    );
  }
}
