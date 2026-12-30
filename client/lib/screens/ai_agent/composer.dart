import 'package:ai_agent/ai_agent.dart';
import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_agent.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/screens/ai_agent/ai_budget.dart';
import 'package:client/screens/ai_agent/ai_image.dart';
import 'package:client/screens/ai_agent/panel_header.dart';
import 'package:client/screens/ai_agent/permission_ui.dart';
import 'package:client/screens/instances/instance_add.dart';
import 'package:client/screens/settings/llm_api_setting_dialog.dart';
import 'package:client/services/ai/ai_config.dart';
import 'package:client/services/ai/agent.dart';
import 'package:client/services/ai/sessions.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/floating_panel.dart';
import 'package:client/widgets/mention_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 聊天输入框外壳：图片附件、输入框、模型选择、预算、清空/发送/停止。
///
/// Session 和独立 AI 模式共用；`mentionCandidatesBuilder` / `mentionItemBuilder`
/// 由调用方注入各自的 @ 提及逻辑（表名或数据库实例）。
class AIAgentComposerCard extends ConsumerStatefulWidget {
  final AISessionId sessionId;
  final AISessionModel session;
  final AIAgentModel agent;
  final List<LlmImage> pendingImages;
  final ValueChanged<LlmImage> onRemoveImage;
  final Future<void> Function() onPickImages;
  final LLMAgentsModel llmAgents;
  final MentionTextEditingController controller;
  final TextEditingController modelSearchTextController;
  final TextEditingController mentionSearchController;
  final MentionCandidatesBuilder mentionCandidatesBuilder;
  final MentionItemBuilder mentionItemBuilder;
  final List<Widget> toolbarLeading;
  final Future<void> Function() onSubmit;
  final EdgeInsetsGeometry padding;

  /// 可选的输入框上方浮窗内容（例如 ask 提问）。
  final Widget? floatingPanel;

  const AIAgentComposerCard({
    super.key,
    required this.sessionId,
    required this.session,
    required this.agent,
    required this.pendingImages,
    required this.onRemoveImage,
    required this.onPickImages,
    required this.llmAgents,
    required this.controller,
    required this.modelSearchTextController,
    required this.mentionSearchController,
    required this.mentionCandidatesBuilder,
    required this.mentionItemBuilder,
    this.toolbarLeading = const [],
    required this.onSubmit,
    this.padding = const EdgeInsets.fromLTRB(kSpacingSmall - 5, 0, kSpacingSmall, 0),
    this.floatingPanel,
  });

  @override
  ConsumerState<AIAgentComposerCard> createState() => _AIAgentComposerCardState();
}

class _AIAgentComposerCardState extends ConsumerState<AIAgentComposerCard> {
  final LayerLink _floatingPanelLink = LayerLink();
  final GlobalKey _composerAnchorKey = GlobalKey();
  final OverlayPortalController _floatingPanelController = OverlayPortalController();
  final ValueNotifier<int> _mentionRefresh = ValueNotifier(0);
  bool _floatingPanelShown = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onInputChanged);
    _syncFloatingPanel();
  }

  @override
  void didUpdateWidget(covariant AIAgentComposerCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.floatingPanel != null) != (widget.floatingPanel != null)) {
      _syncFloatingPanel();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onInputChanged);
    _mentionRefresh.dispose();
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

  Future<void> _openAddInstance() async {
    await showAddInstanceDialog(context);
    if (!mounted) return;
    _mentionRefresh.value++;
  }

  Widget _buildMentionHeader(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(kSpacingSmall, kSpacingSmall, kSpacingSmall, kSpacingSmall),
      child: AIPanelHeader(
        icon: Icons.storage_outlined,
        title: l10n.ai_mention_db_resources,
        subtitle: l10n.ai_mention_db_resources_hint,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _PanelSearchField(
              fieldKey: const Key('ai-mention-search'),
              controller: widget.mentionSearchController,
              hintText: l10n.ai_mention_search_hint,
            ),
            const SizedBox(width: kSpacingTiny),
            Semantics(
              label: l10n.add_db_instance,
              button: true,
              child: RectangleIconButton.small(
                icon: Icons.add,
                onPressed: _openAddInstance,
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _hasInputContent() {
    final text = widget.controller.displayText;
    return text.trim().isNotEmpty || widget.pendingImages.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context)!;
    final services = ref.read(aIAgentServiceProvider.notifier);
    final contextTokens = widget.agent.contextTokens;
    final interaction = widget.agent;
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
              color: Theme.of(context).colorScheme.surfaceContainerLowest, // 输入框背景色，与上方浮窗一致
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant, // 输入框边框颜色
              ),
              boxShadow: [
                BoxShadow(
                  color: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.06),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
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
                            AIImageThumbnail(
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
                    hintText: AppLocalizations.of(context)!.ai_input_tip,
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: kSpacingSmall, horizontal: kSpacingTiny),
                  ),
                  mentionCandidatesBuilder: widget.mentionCandidatesBuilder,
                  mentionItemBuilder: widget.mentionItemBuilder,
                  mentionOverlayLink: _floatingPanelLink,
                  mentionOverlayAnchorKey: _composerAnchorKey,
                  mentionSearchController: widget.mentionSearchController,
                  mentionRefreshListenable: _mentionRefresh,
                  mentionOverlayHeader: _buildMentionHeader(context),
                  mentionOverlayEmpty: Padding(
                    padding: const EdgeInsets.symmetric(vertical: kSpacingMedium),
                    child: Center(
                      child: Text(
                        l10n.ai_mention_no_match,
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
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
                      floatingPanelLink: _floatingPanelLink,
                      floatingPanelAnchorKey: _composerAnchorKey,
                    ),
                    for (final leading in widget.toolbarLeading) ...[
                      const SizedBox(width: kSpacingTiny),
                      leading,
                    ],
                    const SizedBox(width: kSpacingTiny),
                    RectangleIconButton.small(
                      tooltip: AppLocalizations.of(context)!.ai_attach_image,
                      icon: Icons.add_photo_alternate_outlined,
                      onPressed: (interaction.busy || !vision) ? null : widget.onPickImages,
                    ),
                    const Spacer(),
                    AIAgentBudgetIndicator(
                      contextTokens: contextTokens,
                      contextWindowTokens:
                          llmAgents.lastUsedLLMAgent?.setting.contextWindow ?? LlmUsage.contextWindowTokens,
                    ),
                    const SizedBox(width: kSpacingTiny),
                    AIPermissionButton(
                      sessionId: sessionId,
                      session: widget.session,
                      enabled: !interaction.busy,
                      floatingPanelLink: _floatingPanelLink,
                      floatingPanelAnchorKey: _composerAnchorKey,
                    ),
                    const SizedBox(width: kSpacingTiny),
                    // 发送消息 / 中止生成
                    interaction.busy
                        ? _ComposerSendButton(
                            tooltip: AppLocalizations.of(context)!.button_tooltip_stop_chat,
                            icon: Icons.stop_rounded,
                            onPressed: () => services.cancelChat(sessionId),
                          )
                        : _ComposerSendButton(
                            tooltip: AppLocalizations.of(context)!.button_tooltip_send_message,
                            icon: Icons.arrow_upward_rounded,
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

/// 输入框右下角的圆形发送/停止按钮（Codex 风格）。
class _ComposerSendButton extends StatefulWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  const _ComposerSendButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  @override
  State<_ComposerSendButton> createState() => _ComposerSendButtonState();
}

class _ComposerSendButtonState extends State<_ComposerSendButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = widget.onPressed != null;
    final backgroundColor = enabled
        ? (_hovering ? Color.alphaBlend(scheme.onPrimary.withValues(alpha: 0.12), scheme.primary) : scheme.primary)
        : scheme.onSurface.withValues(alpha: 0.25);
    final iconColor = enabled ? scheme.onPrimary : scheme.surfaceContainerLowest;

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) {
          if (enabled && !_hovering) setState(() => _hovering = true);
        },
        onExit: (_) {
          if (_hovering) setState(() => _hovering = false);
        },
        child: GestureDetector(
          onTap: widget.onPressed,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Container(
              width: kIconButtonSizeSmall - 4,
              height: kIconButtonSizeSmall - 4,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: backgroundColor,
              ),
              child: Icon(
                widget.icon,
                size: kIconSizeSmall,
                color: iconColor,
              ),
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

class _PanelSearchField extends StatelessWidget {
  final Key? fieldKey;
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String>? onChanged;

  const _PanelSearchField({
    this.fieldKey,
    required this.controller,
    required this.hintText,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: scheme.outlineVariant),
    );
    return SizedBox(
      width: 200,
      height: 30,
      child: TextField(
        key: fieldKey,
        controller: controller,
        onChanged: onChanged,
        style: theme.textTheme.bodySmall,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          prefixIcon: Icon(Icons.search, size: kIconSizeSmall, color: scheme.onSurfaceVariant),
          prefixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          isDense: true,
          filled: true,
          fillColor: scheme.surfaceContainerLowest,
          contentPadding: const EdgeInsets.symmetric(vertical: 5, horizontal: kSpacingTiny),
          border: border,
          enabledBorder: border,
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: scheme.primary),
          ),
        ),
      ),
    );
  }
}

/// 模型选择器组件
class ModelSelectorWidget extends ConsumerStatefulWidget {
  final LLMAgentsModel llmAgents;
  final TextEditingController modelSearchTextController;
  final LayerLink floatingPanelLink;
  final GlobalKey floatingPanelAnchorKey;

  const ModelSelectorWidget({
    super.key,
    required this.llmAgents,
    required this.modelSearchTextController,
    required this.floatingPanelLink,
    required this.floatingPanelAnchorKey,
  });

  @override
  ConsumerState<ModelSelectorWidget> createState() => _ModelSelectorWidgetState();
}

class _ModelSelectorWidgetState extends ConsumerState<ModelSelectorWidget> {
  final OverlayPortalController _overlayController = OverlayPortalController();
  bool _showing = false;

  @override
  void dispose() {
    if (_showing && _overlayController.isShowing) {
      _overlayController.hide();
    }
    super.dispose();
  }

  void _toggle() {
    if (_showing) {
      _hide();
    } else {
      _showing = true;
      _overlayController.show();
    }
  }

  void _hide() {
    if (!_showing) return;
    _showing = false;
    if (_overlayController.isShowing) {
      _overlayController.hide();
    }
    if (widget.modelSearchTextController.text.isNotEmpty) {
      widget.modelSearchTextController.clear();
    }
  }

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

  void _openAddModelDialog() {
    final l10n = AppLocalizations.of(context)!;
    showLLMApiSettingDialog(
      context,
      l10n.create,
      null,
      (setting) {
        ref.read(lLMAgentServiceProvider.notifier).create(setting);
      },
    );
  }

  Widget _buildOverlay(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context)!;
    final agents = _filteredAgents(widget.llmAgents, widget.modelSearchTextController.text);
    return FloatingPanelOverlay(
      link: widget.floatingPanelLink,
      anchorKey: widget.floatingPanelAnchorKey,
      onDismiss: _hide,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(kSpacingSmall, kSpacingSmall, kSpacingSmall, kSpacingSmall),
            child: AIPanelHeader(
              icon: Icons.auto_awesome,
              title: l10n.ai_model_picker_title,
              subtitle: l10n.ai_model_picker_hint,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _PanelSearchField(
                    fieldKey: const Key('ai-model-search'),
                    controller: widget.modelSearchTextController,
                    hintText: l10n.ai_model_search_hint,
                    onChanged: (_) => _onModelSearchChanged(),
                  ),
                  const SizedBox(width: kSpacingTiny),
                  Semantics(
                    label: l10n.ai_add_model,
                    button: true,
                    child: RectangleIconButton.small(
                      icon: Icons.add,
                      onPressed: _openAddModelDialog,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Flexible(
            child: agents.isEmpty
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(
                      kSpacingSmall,
                      kSpacingTiny,
                      kSpacingSmall,
                      kSpacingMedium,
                    ),
                    child: Center(
                      child: Text(
                        l10n.ai_model_no_match,
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(
                      kSpacingTiny,
                      0,
                      kSpacingTiny,
                      kSpacingTiny,
                    ),
                    shrinkWrap: true,
                    itemCount: agents.length,
                    itemBuilder: (context, index) {
                      final agent = agents[index];
                      final selected = _isModelSelected(widget.llmAgents, agent);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 1),
                        child: Material(
                          color: selected ? scheme.primaryContainer : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(6),
                            hoverColor: scheme.surfaceContainerHigh,
                            onTap: () {
                              ref.read(lLMAgentServiceProvider.notifier).updateLastUsedLLMAgent(agent.id);
                              _hide();
                            },
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 40),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: kSpacingSmall),
                                child: Row(
                                  children: [
                                    if (selected)
                                      Icon(Icons.check, size: kIconSizeSmall, color: scheme.primary)
                                    else
                                      const SizedBox(width: kIconSizeSmall),
                                    const SizedBox(width: kSpacingTiny),
                                    Expanded(
                                      child: Text(
                                        agent.setting.name,
                                        style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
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

    return OverlayPortal(
      controller: _overlayController,
      overlayLocation: OverlayChildLocation.rootOverlay,
      overlayChildBuilder: _buildOverlay,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggle,
        child: modelToolWidget,
      ),
    );
  }
}

/// 输入框工具栏权限按钮。
///
/// 点击后在输入框上方展开当前 AI 会话的工具权限策略；对话运行中禁用。
class AIPermissionButton extends ConsumerStatefulWidget {
  final AISessionId sessionId;
  final AISessionModel session;
  final bool enabled;
  final LayerLink floatingPanelLink;
  final GlobalKey floatingPanelAnchorKey;

  const AIPermissionButton({
    super.key,
    required this.sessionId,
    required this.session,
    required this.enabled,
    required this.floatingPanelLink,
    required this.floatingPanelAnchorKey,
  });

  @override
  ConsumerState<AIPermissionButton> createState() => _AIPermissionButtonState();
}

class _AIPermissionButtonState extends ConsumerState<AIPermissionButton> {
  final OverlayPortalController _overlayController = OverlayPortalController();
  bool _showing = false;

  @override
  void dispose() {
    if (_showing && _overlayController.isShowing) {
      _overlayController.hide();
    }
    super.dispose();
  }

  void _toggle() {
    if (_showing) {
      _hide();
    } else {
      _showing = true;
      _overlayController.show();
    }
  }

  void _hide() {
    if (!_showing) return;
    _showing = false;
    if (_overlayController.isShowing) {
      _overlayController.hide();
    }
  }

  AIPermissionDecision _decision(
    AIPermissionPolicyModel permissions,
    AIPermissionAction action,
  ) {
    return resolveAIPermission(
      policy: permissions,
      type: AIPermissionTypes.toolCall,
      action: action,
    );
  }

  bool _isDefault(
    AIPermissionPolicyModel permissions,
    AIPermissionAction action,
  ) {
    return _decision(permissions, action) == defaultAIPermissionDecision(AIPermissionTypes.toolCall, action);
  }

  Widget _buildOverlay(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final permissions = widget.session.permissions;
    final nonDefault = AIPermissionAction.values.any((action) => !_isDefault(permissions, action));
    final sessionService = ref.read(aISessionsServiceProvider.notifier);

    return FloatingPanelOverlay(
      link: widget.floatingPanelLink,
      anchorKey: widget.floatingPanelAnchorKey,
      onDismiss: _hide,
      child: Padding(
        padding: const EdgeInsets.all(kSpacingSmall),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AIPanelHeader(
              icon: Icons.shield_outlined,
              title: l10n.ai_permissions,
              subtitle: l10n.ai_permission_hint,
            ),
            const SizedBox(height: kSpacingSmall),
            for (final action in AIPermissionAction.values)
              SizedBox(
                height: 32,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(aiPermissionActionLabel(l10n, action), style: theme.textTheme.bodySmall),
                    ),
                    _PermissionDecisionSelector(
                      value: _decision(permissions, action),
                      labelOf: (decision) => aiPermissionDecisionLabel(l10n, decision),
                      onChanged: (decision) {
                        sessionService.setToolPermission(widget.sessionId, action, decision);
                      },
                    ),
                  ],
                ),
              ),
            const SizedBox(height: kSpacingTiny),
            Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                hoverColor: scheme.surfaceContainerLow,
                onTap: nonDefault ? () => sessionService.resetPermissions(widget.sessionId) : null,
                child: SizedBox(
                  height: 32,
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
                            l10n.ai_permission_reset,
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
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final permissions = widget.session.permissions;
    final nonDefault = AIPermissionAction.values.any((action) => !_isDefault(permissions, action));
    final summary = [
      for (final action in AIPermissionAction.values)
        '${aiPermissionActionLabel(l10n, action)}: ${aiPermissionDecisionLabel(l10n, _decision(permissions, action))}',
    ].join('\n');

    final pill = _ComposerToolbarPill(
      highlighted: nonDefault,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.shield_outlined,
            size: kIconSizeSmall,
            color: widget.enabled ? (nonDefault ? scheme.primary : scheme.onSurface) : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: kSpacingTiny),
          Text(
            l10n.ai_permission_button,
            style: theme.textTheme.bodySmall?.copyWith(
              color: widget.enabled ? scheme.onSurface : scheme.onSurfaceVariant,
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
    if (!widget.enabled) return trigger;

    return OverlayPortal(
      controller: _overlayController,
      overlayLocation: OverlayChildLocation.rootOverlay,
      overlayChildBuilder: _buildOverlay,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggle,
        child: trigger,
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
