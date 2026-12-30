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

List<AgentMessage> _displayMessages(List<AgentMessage> messages) {
  return [
    for (final message in messages)
      if (_shouldDisplayMessage(message)) message,
  ];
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
  final MentionTextEditingController _inputController = MentionTextEditingController();
  final TextEditingController _modelSearchController = TextEditingController();
  final ChatScrollController _scrollController = ChatScrollController();
  final List<LlmImage> _pendingImages = [];

  @override
  void dispose() {
    _inputController.dispose();
    _modelSearchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  List<MentionCandidate> _mentionCandidates(String query) {
    final q = query.trim().toLowerCase();
    final instances = ref
        .read(instancesServicesProvider.notifier)
        .instances('', pageNumber: 1, pageSize: 200)
        .instances;
    final matched = [
      for (final instance in instances)
        if (q.isEmpty ||
            instance.name.toLowerCase().contains(q) ||
            instance.desc.toLowerCase().contains(q) ||
            instance.dbType.name.toLowerCase().contains(q))
          instance,
    ];
    return [for (final instance in matched.take(12)) MentionCandidate(label: instance.name)];
  }

  Widget _mentionItemBuilder(BuildContext context, MentionCandidate candidate, String query) {
    final instance = ref.read(instancesServicesProvider.notifier).getInstanceByName(candidate.label);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final desc = instance?.desc.trim() ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kSpacingSmall),
      child: Row(
        children: [
          Icon(Icons.storage_outlined, size: kIconSizeSmall, color: scheme.onSurfaceVariant),
          const SizedBox(width: kSpacingSmall),
          Flexible(
            child: Text(
              candidate.label,
              style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w500),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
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
          if (instance != null) ...[
            const SizedBox(width: kSpacingTiny),
            Text(
              instance.dbType.name,
              style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _pickImages() async {
    final vision = widget.detail.llmAgents.lastUsedLLMAgent?.setting.vision ?? false;
    final images = await pickAIImages(context, vision: vision);
    if (!mounted || images.isEmpty) return;
    setState(() => _pendingImages.addAll(images));
    ref.read(aIAgentServiceProvider.notifier).clearError(widget.detail.sessionId);
  }

  void _removePendingImage(LlmImage image) {
    setState(() => _pendingImages.removeWhere((item) => item.id == image.id));
  }

  Future<void> _sendMessage() async {
    final text = _inputController.displayText;
    final pendingImages = List<LlmImage>.of(_pendingImages);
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
      for (final segment in _inputController.segments.whereType<MentionSegment>()) segment.label,
    ];
    final message = AgentUserMessage(text: text, images: pendingImages);
    _inputController.clear();
    if (pendingImages.isNotEmpty) {
      setState(() => _pendingImages.clear());
    }
    await ref
        .read(aIAgentServiceProvider.notifier)
        .chat(
          widget.detail.sessionId,
          agent.id,
          message: message,
          mentionedInstanceNames: names,
        );
    _scrollController.goToBottom();
  }

  Widget _buildMessage(
    AgentMessage message,
    int index,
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
          final ownerSpec = widgetDisplay.byOwnerMessageIndex[index];
          if (ownerSpec != null) {
            return AIWidgetCard(
              sessionId: widget.detail.sessionId,
              meta: ownerSpec,
              busy: widget.detail.agent.busy,
            );
          }
          if (widgetDisplay.hiddenUpdateMessageIndices.contains(index)) {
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
    final displayMessages = _displayMessages(widget.detail.messages);
    final agent = widget.detail.agent;
    final error = widget.detail.agent.error;
    final pendingQuestion = ref.watch(aiPendingQuestionProvider(widget.detail.sessionId));
    final service = ref.read(aIAgentServiceProvider.notifier);
    final showWaiting =
        agent.busy && !agent.hasInteraction && (displayMessages.isEmpty || _shouldWaitAfter(displayMessages.last));
    final itemCount = displayMessages.length + (showWaiting ? 1 : 0);
    final widgetDisplay = resolveWidgetDisplay(displayMessages);
    final toolCallsById = <String, LlmToolCall>{};
    for (final message in displayMessages) {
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
                child: ChatListView(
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
              if (agent.approval != null)
                _centeredContent(
                  AIAgentApprovalCard(
                    request: agent.approval!,
                    onResolve: (approved) => service.resolveApproval(
                      widget.detail.sessionId,
                      approved,
                      requestId: agent.approval!.id,
                    ),
                  ),
                  horizontalPadding: horizontalPadding,
                  bottom: kSpacingSmall,
                )
              else if (agent.compactPrompt)
                _centeredContent(
                  AIAgentCompactCard(
                    onResolve: (allowed) => service.resolveCompact(widget.detail.sessionId, allowed),
                  ),
                  horizontalPadding: horizontalPadding,
                  bottom: kSpacingSmall,
                ),
              _centeredContent(
                AIAgentComposerCard(
                  sessionId: widget.detail.sessionId,
                  session: widget.detail.session,
                  agent: agent,
                  pendingImages: _pendingImages,
                  onRemoveImage: _removePendingImage,
                  onPickImages: _pickImages,
                  llmAgents: widget.detail.llmAgents,
                  controller: _inputController,
                  modelSearchTextController: _modelSearchController,
                  mentionCandidatesBuilder: _mentionCandidates,
                  mentionItemBuilder: _mentionItemBuilder,
                  floatingPanel: pendingQuestion == null
                      ? null
                      : AIAgentAskCard(
                          question: pendingQuestion,
                          onSubmit: (answer) => service.resolveQuestion(widget.detail.sessionId, answer),
                          onCancel: () => service.cancelQuestion(widget.detail.sessionId),
                        ),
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
