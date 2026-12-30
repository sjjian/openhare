import 'package:ai_agent/ai_agent.dart';
import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/models/ai_tools.dart';
import 'package:client/screens/ai_agent/ai_error_text.dart';
import 'package:client/screens/ai_agent/ai_image.dart';
import 'package:client/screens/ai_agent/composer.dart';
import 'package:client/screens/ai_agent/interaction_cards.dart';
import 'package:client/screens/ai_agent/message_ai.dart';
import 'package:client/screens/ai_agent/message_tool.dart';
import 'package:client/screens/ai_agent/message_user.dart';
import 'package:client/screens/ai_agent/widget_view.dart';
import 'package:client/services/ai/agent.dart';
import 'package:client/services/ai/session_controller.dart';
import 'package:client/services/ai/widget.dart';
import 'package:client/services/instances/instances.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/chat_list_view.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/mention_text.dart';
import 'package:db_driver/db_driver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

bool _shouldDisplayMessage(AgentMessage message) {
  return switch (message) {
    AgentSystemMessage() || AgentCompactMessage() => false,
    AgentAssistantMessage(:final text, :final images, :final reasoningContent) =>
      text.trim().isNotEmpty || images.isNotEmpty || (reasoningContent?.trim().isNotEmpty ?? false),
    _ => true,
  };
}

bool _shouldWaitAfter(AgentMessage message) {
  return switch (message) {
    AgentUserMessage() || AgentToolMessage() || AgentCompactMessage() => true,
    _ => false,
  };
}

class _AIChatGuide extends StatelessWidget {
  const _AIChatGuide();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context)!;
    Widget capability(IconData icon, String text) {
      return Padding(
        padding: const EdgeInsets.only(bottom: kSpacingTiny),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, size: kIconSizeSmall, color: scheme.primary),
            ),
            const SizedBox(width: kSpacingSmall),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurface, height: 1.4),
              ),
            ),
          ],
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, size: kIconSizeMedium, color: scheme.primary),
                const SizedBox(width: kSpacingSmall),
                Text(l10n.ai_chat_guide_title, style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: kSpacingTiny),
            Text(
              l10n.ai_chat_guide_desc,
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: kSpacingMedium),
            capability(Icons.dns_outlined, l10n.ai_chat_guide_capability_instances),
            capability(Icons.storage_outlined, l10n.ai_chat_guide_capability_sessions),
            capability(Icons.play_circle_outline_rounded, l10n.ai_chat_guide_capability_queries),
            capability(Icons.terminal, l10n.ai_chat_guide_capability_scripts),
            const SizedBox(height: kSpacingTiny),
            Padding(
              padding: const EdgeInsets.only(left: kIconSizeSmall + kSpacingSmall),
              child: Text(
                l10n.ai_chat_guide_hint,
                style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AISessionView extends ConsumerStatefulWidget {
  final AISessionDetailModel detail;

  const AISessionView({
    super.key,
    required this.detail,
  });

  @override
  ConsumerState<AISessionView> createState() => _AISessionViewState();
}

class _AISessionViewState extends ConsumerState<AISessionView> {
  late AISessionController _sessionController;
  final TextEditingController _modelSearchController = TextEditingController();
  final TextEditingController _mentionSearchController = TextEditingController();

  AIInputController get _inputController => _sessionController.inputController;
  ChatScrollController get _scrollController => _sessionController.chatScrollController;
  MentionTextEditingController get _textController => _inputController.textController;

  @override
  void initState() {
    super.initState();
    _attachSession(widget.detail.sessionId);
  }

  @override
  void didUpdateWidget(covariant AISessionView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.detail.sessionId != widget.detail.sessionId) {
      _detachSession();
      _attachSession(widget.detail.sessionId);
      return;
    }
    if (_hasChatContentChanged(oldWidget.detail, widget.detail)) {
      _scrollController.onContentChanged();
    }
  }

  bool _hasChatContentChanged(AISessionDetailModel oldDetail, AISessionDetailModel newDetail) {
    if (oldDetail.agent.busy != newDetail.agent.busy ||
        oldDetail.agent.hasInteraction != newDetail.agent.hasInteraction) {
      return true;
    }
    final oldMessages = oldDetail.messages;
    final newMessages = newDetail.messages;
    if (oldMessages.length != newMessages.length) return true;
    if (newMessages.isEmpty) return false;
    return !identical(oldMessages.last, newMessages.last);
  }

  void _attachSession(AISessionId sessionId) {
    _sessionController = AISessionController.getSessionController(sessionId);
    _inputController.addListener(_onInputChanged);
  }

  void _detachSession() {
    _inputController.removeListener(_onInputChanged);
  }

  void _onInputChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _detachSession();
    _modelSearchController.dispose();
    _mentionSearchController.dispose();
    super.dispose();
  }

  List<MentionCandidate> _mentionCandidates(String query) {
    final q = query.trim().toLowerCase();
    final search = _mentionSearchController.text.trim().toLowerCase();
    final instances = ref
        .read(instancesServicesProvider.notifier)
        .instances('', pageNumber: 1, pageSize: 200)
        .instances;
    bool matches(String haystack, String needle) => needle.isEmpty || haystack.contains(needle);
    final matched = [
      for (final instance in instances)
        if (matches(instance.name.toLowerCase(), q) ||
            matches(instance.desc.toLowerCase(), q) ||
            matches(instance.dbType.name.toLowerCase(), q))
          if (matches(instance.name.toLowerCase(), search) ||
              matches(instance.desc.toLowerCase(), search) ||
              matches(instance.dbType.name.toLowerCase(), search))
            instance,
    ];
    return [for (final instance in matched.take(12)) MentionCandidate(label: instance.name)];
  }

  Widget _mentionName(BuildContext context, String name, String keyword) {
    final theme = Theme.of(context);
    final baseStyle = theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500);
    if (keyword.isEmpty) {
      return Text(name, style: baseStyle, maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    final lowerName = name.toLowerCase();
    final lowerKeyword = keyword.toLowerCase();
    final spans = <InlineSpan>[];
    var start = 0;
    while (start < name.length) {
      final index = lowerName.indexOf(lowerKeyword, start);
      if (index < 0) {
        spans.add(TextSpan(text: name.substring(start)));
        break;
      }
      if (index > start) {
        spans.add(TextSpan(text: name.substring(start, index)));
      }
      spans.add(
        TextSpan(
          text: name.substring(index, index + keyword.length),
          style: TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.w600),
        ),
      );
      start = index + keyword.length;
    }
    return Text.rich(
      TextSpan(style: baseStyle, children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _mentionItemBuilder(BuildContext context, MentionCandidate candidate, String query) {
    final instance = ref.read(instancesServicesProvider.notifier).getInstanceByName(candidate.label);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final desc = instance?.desc.trim() ?? '';
    final queryText = query.trim();
    final searchText = _mentionSearchController.text.trim();
    final nameLower = candidate.label.toLowerCase();
    final keyword = searchText.isNotEmpty && nameLower.contains(searchText.toLowerCase()) ? searchText : queryText;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kSpacingSmall),
      child: Row(
        children: [
          SizedBox(
            width: kIconSizeMedium,
            height: kIconSizeMedium,
            child: instance == null
                ? Icon(Icons.storage_outlined, size: kIconSizeSmall, color: scheme.onSurfaceVariant)
                : Image.asset(
                    connectionMetaMap[instance.dbType]!.logoAssertPath,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (_, _, _) =>
                        Icon(Icons.storage_outlined, size: kIconSizeSmall, color: scheme.onSurfaceVariant),
                  ),
          ),
          const SizedBox(width: kSpacingSmall),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: _mentionName(context, candidate.label, keyword),
          ),
          if (desc.isNotEmpty) ...[
            const SizedBox(width: kSpacingSmall),
            Expanded(
              child: Text(
                desc,
                style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ] else
            const Spacer(),
        ],
      ),
    );
  }

  Future<void> _pickImages() async {
    final vision = widget.detail.llmAgents.lastUsedLLMAgent?.setting.vision ?? false;
    final images = await pickAIImages(context, vision: vision);
    if (!mounted || images.isEmpty) return;
    _inputController.addImages(images);
    ref.read(aIAgentServiceProvider.notifier).clearError(widget.detail.sessionId);
  }

  void _removePendingImage(LlmImage image) {
    _inputController.removeImage(image);
  }

  Future<void> _sendMessage() async {
    final text = _textController.displayText;
    final pendingImages = List<LlmImage>.of(_inputController.pendingImages);
    if (text.trim().isEmpty && pendingImages.isEmpty) return;
    final agent = widget.detail.llmAgents.lastUsedLLMAgent;
    if (agent == null) return;
    if ((pendingImages.isNotEmpty || widget.detail.hasImages) && !agent.setting.vision) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.ai_vision_required)),
        );
      }
      return;
    }
    final names = [
      for (final segment in _textController.segments.whereType<MentionSegment>()) segment.label,
    ];
    final message = AgentUserMessage(text: text, images: pendingImages);
    _inputController.clearDraft();
    // 发送时立即回到底部并恢复自动滚动，后续流式输出继续吸底。
    _scrollController.goToBottom();
    await ref
        .read(aIAgentServiceProvider.notifier)
        .chat(
          widget.detail.sessionId,
          agent.id,
          message: message,
          mentionedInstanceNames: names,
        );
  }

  Widget _buildMessage(
    AgentMessage message,
    int index,
    int rawIndex,
    int visibleLength,
    AIWidgetDisplay widgetDisplay,
    Map<String, LlmToolCall> toolCallsById,
  ) {
    final sessions = widget.detail.dbSessions.dbSessions;
    final dbType = sessions.isEmpty ? DatabaseType.mysql : sessions.first.dbType;
    switch (message) {
      case AgentUserMessage():
        return UserMessage(message: message);
      case AgentAssistantMessage():
        final active = widget.detail.agent.busy && index == visibleLength - 1;
        final reasoning = message.reasoningContent?.trim() ?? '';
        if (reasoning.isEmpty && !active) {
          return AIMessage(message: message, dbType: dbType);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AIReasoningMessage(message: message, active: active),
            AIMessage(message: message, dbType: dbType),
          ],
        );
      case AgentToolMessage():
        if (message.toolResult?.kind == showWidgetToolName) {
          final ownerSpec = widgetDisplay.byOwnerMessageIndex[rawIndex];
          if (ownerSpec != null) {
            return AIWidgetCard(
              sessionId: widget.detail.sessionId,
              meta: ownerSpec,
              busy: widget.detail.agent.busy,
            );
          }
          if (widgetDisplay.hiddenUpdateMessageIndices.contains(rawIndex)) {
            return const SizedBox.shrink();
          }
        }
        final toolCall = message.toolCallId == null ? null : toolCallsById[message.toolCallId];
        return ToolCallWidget(message: message, toolCall: toolCall);
      case AgentSystemMessage():
      case AgentCompactMessage():
        return const SizedBox.shrink();
    }
  }

  Widget _centeredContent(
    Widget child, {
    required double horizontalPadding,
    double top = 0,
    double bottom = 0,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kAIContentMaxWidth),
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: EdgeInsets.fromLTRB(horizontalPadding, top, horizontalPadding, bottom),
            child: child,
          ),
        ),
      ),
    );
  }

  double _horizontalPaddingForWidth(double width) {
    final t = ((width - kAIContentWidthStart) / (kAIContentWidthEnd - kAIContentWidthStart)).clamp(0.0, 1.0);
    final eased = t * t * (3 - 2 * t);
    return kAIContentPaddingMin + (kAIContentPaddingMax - kAIContentPaddingMin) * eased;
  }

  @override
  Widget build(BuildContext context) {
    final rawMessages = widget.detail.messages;
    final displayMessages = <AgentMessage>[];
    final displayRawIndices = <int>[];
    for (var i = 0; i < rawMessages.length; i++) {
      final message = rawMessages[i];
      if (_shouldDisplayMessage(message)) {
        displayMessages.add(message);
        displayRawIndices.add(i);
      }
    }
    final agent = widget.detail.agent;
    final error = widget.detail.agent.error;
    final pendingQuestion = ref.watch(aiPendingQuestionProvider(widget.detail.sessionId));
    final service = ref.read(aIAgentServiceProvider.notifier);
    final showWaiting =
        agent.busy && !agent.hasInteraction && (displayMessages.isEmpty || _shouldWaitAfter(displayMessages.last));
    final itemCount = displayMessages.length + (showWaiting ? 1 : 0);
    // 解析 widget 时需要使用完整消息列表，因为只包含 toolCalls 的 assistant 消息
    // 不会出现在 displayMessages 中，但仍承载 show_widget 的参数。
    final widgetDisplay = resolveWidgetDisplay(rawMessages);
    final toolCallsById = <String, LlmToolCall>{};
    // Assistant messages with only tool calls are hidden from displayMessages,
    // but their calls are still needed to render tool input details.
    for (final message in widget.detail.messages) {
      if (message is AgentAssistantMessage) {
        for (final call in message.toolCalls) {
          if (call.id.isNotEmpty) toolCallsById[call.id] = call;
        }
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPadding = _horizontalPaddingForWidth(constraints.maxWidth);
        return SizedBox(
          width: double.infinity,
          height: double.infinity,
          child: Column(
            children: [
              Expanded(
                child: itemCount == 0
                    ? _centeredContent(const _AIChatGuide(), horizontalPadding: horizontalPadding)
                    : ChatListView(
                        chatScrollController: _scrollController,
                        itemCount: itemCount,
                        bottomAnchorHeight: 80,
                        itemBuilder: (context, index) {
                          if (index >= displayMessages.length) {
                            return _centeredContent(
                              const AIWaitingIndicator(),
                              horizontalPadding: horizontalPadding,
                            );
                          }
                          return _centeredContent(
                            _buildMessage(
                              displayMessages[index],
                              index,
                              displayRawIndices[index],
                              displayMessages.length,
                              widgetDisplay,
                              toolCallsById,
                            ),
                            horizontalPadding: horizontalPadding,
                          );
                        },
                      ),
              ),
              if (error != null)
                _centeredContent(
                  Container(
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.fromLTRB(kSpacingSmall, kSpacingTiny, kSpacingTiny, kSpacingTiny),
                    child: Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            aiErrorMessage(context, error),
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context).colorScheme.onErrorContainer,
                            ),
                          ),
                        ),
                        RectangleIconButton.tiny(
                          tooltip: AppLocalizations.of(context)!.ai_dismiss,
                          icon: Icons.close,
                          iconColor: Theme.of(context).colorScheme.onErrorContainer,
                          onPressed: () => service.clearError(widget.detail.sessionId),
                        ),
                      ],
                    ),
                  ),
                  horizontalPadding: horizontalPadding,
                  bottom: kSpacingSmall,
                ),
              _centeredContent(
                AIAgentComposerCard(
                  sessionId: widget.detail.sessionId,
                  session: widget.detail.session,
                  agent: agent,
                  pendingImages: _inputController.pendingImages,
                  onRemoveImage: _removePendingImage,
                  onPickImages: _pickImages,
                  llmAgents: widget.detail.llmAgents,
                  controller: _textController,
                  modelSearchTextController: _modelSearchController,
                  mentionSearchController: _mentionSearchController,
                  mentionCandidatesBuilder: _mentionCandidates,
                  mentionItemBuilder: _mentionItemBuilder,
                  floatingPanel: agent.approval != null
                      ? AIAgentApprovalCard(
                          approval: agent.approval!,
                          sessionId: widget.detail.sessionId,
                          onResolve: (approved) => service.resolveApproval(
                            widget.detail.sessionId,
                            approved,
                            requestId: agent.approval!.permission.id,
                          ),
                        )
                      : pendingQuestion != null
                      ? AIAgentAskCard(
                          question: pendingQuestion,
                          onSubmit: (answer) => service.resolveQuestion(widget.detail.sessionId, answer),
                          onCancel: () => service.cancelQuestion(widget.detail.sessionId),
                        )
                      : agent.compactPrompt
                      ? AIAgentCompactCard(
                          onResolve: (allowed) => service.resolveCompact(widget.detail.sessionId, allowed),
                        )
                      : null,
                  onSubmit: _sendMessage,
                  padding: EdgeInsets.zero,
                ),
                horizontalPadding: horizontalPadding,
                bottom: kSpacingMedium,
              ),
            ],
          ),
        );
      },
    );
  }
}
