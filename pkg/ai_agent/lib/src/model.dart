// ignore_for_file: invalid_annotation_target

import 'package:freezed_annotation/freezed_annotation.dart';

import 'context_compact.dart';
import 'provider.dart';
import 'tools.dart';

part 'model.freezed.dart';
part 'model.g.dart';

/// One typed message in an agent conversation transcript.
///
/// The transcript stores all message types in order; model-facing context and
/// UI rendering are derived from it.
@Freezed(unionKey: 'role')
sealed class AgentMessage with _$AgentMessage {
  @FreezedUnionValue('user')
  @JsonSerializable(explicitToJson: true)
  const factory AgentMessage.user({
    @Default('') String text,
    @JsonKey(includeIfNull: false) String? modelText,
    @Default([]) List<LlmImage> images,
  }) = AgentUserMessage;

  @FreezedUnionValue('assistant')
  @JsonSerializable(explicitToJson: true)
  const factory AgentMessage.assistant({
    @Default('') String text,
    @JsonKey(name: 'reasoning_content', includeIfNull: false) String? reasoningContent,
    @Default([]) List<LlmToolCall> toolCalls,
    @Default([]) List<LlmImage> images,
  }) = AgentAssistantMessage;

  @FreezedUnionValue('tool')
  @JsonSerializable(explicitToJson: true)
  const factory AgentMessage.tool({
    @JsonKey(includeIfNull: false) String? toolName,
    @JsonKey(includeIfNull: false) String? toolCallId,
    @Default(false) bool isError,
    @Default([]) List<LlmImage> images,
    @JsonKey(includeIfNull: false) ToolResult? toolResult,
  }) = AgentToolMessage;

  @FreezedUnionValue('system')
  @JsonSerializable(explicitToJson: true)
  const factory AgentMessage.system({
    @Default('') String text,
  }) = AgentSystemMessage;

  @FreezedUnionValue('compact')
  @JsonSerializable(explicitToJson: true)
  const factory AgentMessage.compact({
    @Default('') String summary,
  }) = AgentCompactMessage;

  factory AgentMessage.fromJson(Map<String, dynamic> json) => _$AgentMessageFromJson(json);
}

extension AgentMessageX on AgentMessage {
  bool get hasImages {
    return switch (this) {
      AgentUserMessage(:final images) => images.isNotEmpty,
      AgentAssistantMessage(:final images) => images.isNotEmpty,
      AgentToolMessage(:final images) => images.isNotEmpty,
      AgentSystemMessage() || AgentCompactMessage() => false,
    };
  }
}

/// The transcript of one agent session.
///
/// Stores typed messages once. [llmMessages] is a derived view: the model
/// context attaches reasoning to assistant messages and applies compaction
/// events, while the UI reads [messages] directly and decides what to display.
@JsonSerializable(explicitToJson: true, constructor: '_fromJson')
class Conversation {
  Conversation([Iterable<AgentMessage>? messages]) {
    if (messages != null) this.messages.addAll(messages);
  }

  Conversation._fromJson({List<AgentMessage>? messages}) {
    if (messages != null) this.messages.addAll(messages);
  }

  final List<AgentMessage> messages = [];
  bool _streamingAssistant = false;

  @JsonKey(includeFromJson: false, includeToJson: false)
  List<LlmMessage> get llmMessages {
    final result = <LlmMessage>[];
    for (final message in messages) {
      switch (message) {
        case AgentUserMessage(:final text, :final modelText, :final images):
          result.add(LlmMessage.user(modelText ?? text, images: images));
        case AgentAssistantMessage(
          :final text,
          :final reasoningContent,
          :final toolCalls,
          :final images,
        ):
          result.add(
            LlmMessage(
              role: LlmRole.assistant,
              content: text,
              reasoningContent: reasoningContent,
              toolCalls: toolCalls,
              images: images,
            ),
          );
        case AgentToolMessage(:final toolName, :final toolCallId, :final toolResult, :final images):
          result.add(
            LlmMessage.tool(
              toolCallId: toolCallId ?? '',
              content: toolResult?.data ?? '',
              name: toolName,
            ),
          );
          if (images.isNotEmpty) {
            result.add(LlmMessage.user('Image returned by the tool.', images: images));
          }
        case AgentSystemMessage(:final text):
          result.add(LlmMessage.system(text));
        case AgentCompactMessage(:final summary):
          final next = _applyCompact(result, summary);
          result
            ..clear()
            ..addAll(next);
      }
    }
    return result;
  }

  List<LlmMessage> _applyCompact(List<LlmMessage> current, String summary) {
    final text = summary.trim();
    if (text.isEmpty) return stubOldToolResults(current);
    final turns = splitLlmTurns(current);
    return [
      LlmMessage.user('Prior conversation summary:\n$text'),
      if (turns.isNotEmpty) ...turns.last,
    ];
  }

  void addUser(String text, {List<LlmImage> images = const [], String? modelText}) {
    if (text.trim().isEmpty && images.isEmpty) return;
    messages.add(
      AgentMessage.user(
        text: text,
        modelText: modelText != null && modelText != text ? modelText : null,
        images: images,
      ),
    );
  }

  /// True when the person can see a picture in this thread.
  @JsonKey(includeFromJson: false, includeToJson: false)
  bool get hasImages => messages.any((message) => message.hasImages);

  void addAssistant(String text) {
    if (text.trim().isEmpty) return;
    messages.add(AgentMessage.assistant(text: text));
  }

  /// Grows reasoning content on the streaming assistant message.
  void appendReasoningDelta(String delta) {
    if (delta.isEmpty) return;
    _streamingAssistant = true;
    if (messages.isNotEmpty && messages.last is AgentAssistantMessage) {
      final last = messages.removeLast() as AgentAssistantMessage;
      messages.add(last.copyWith(reasoningContent: '${last.reasoningContent ?? ''}$delta'));
      return;
    }
    messages.add(AgentMessage.assistant(reasoningContent: delta));
  }

  /// Grows the last assistant bubble as tokens arrive. Creates one if needed.
  void appendAssistantDelta(String delta) {
    if (delta.isEmpty) return;
    _streamingAssistant = true;
    if (messages.isNotEmpty && messages.last is AgentAssistantMessage) {
      final last = messages.removeLast() as AgentAssistantMessage;
      messages.add(last.copyWith(text: last.text + delta));
      return;
    }
    messages.add(AgentMessage.assistant(text: delta));
  }

  /// Replaces a streamed assistant bubble after a non-stream fallback.
  void replaceLastAssistant(String text) {
    _streamingAssistant = true;
    if (messages.isNotEmpty && messages.last is AgentAssistantMessage) {
      final last = messages.removeLast() as AgentAssistantMessage;
      final updated = last.copyWith(text: text);
      final hasReasoning = updated.reasoningContent?.trim().isNotEmpty ?? false;
      if (text.trim().isEmpty && !hasReasoning) return;
      messages.add(updated);
      return;
    }
    if (text.trim().isEmpty) return;
    messages.add(AgentMessage.assistant(text: text));
  }

  String? _combineReasoning(Iterable<String?> parts) {
    var result = '';
    for (final raw in parts) {
      final part = raw?.trim() ?? '';
      if (part.isEmpty) continue;
      if (result.isEmpty) {
        result = part;
      } else if (result.contains(part)) {
        continue;
      } else if (part.contains(result)) {
        result = part;
      } else {
        result = '$result\n$part';
      }
    }
    return result.isEmpty ? null : result;
  }

  void addAssistantLlm(LlmMessage message) {
    final peeled = peelAssistantThinkBlocks(message.content);
    String? streamingReasoning;
    if (_streamingAssistant && messages.isNotEmpty && messages.last is AgentAssistantMessage) {
      final last = messages.removeLast() as AgentAssistantMessage;
      streamingReasoning = last.reasoningContent;
    }
    _streamingAssistant = false;
    final reasoning = _combineReasoning([
      streamingReasoning,
      message.reasoningContent,
      peeled.think.trim(),
    ]);
    messages.add(
      AgentMessage.assistant(
        text: peeled.reply,
        reasoningContent: reasoning,
        toolCalls: message.toolCalls,
        images: message.images,
      ),
    );
  }

  void addToolResult({
    required LlmToolCall call,
    required ToolResult result,
    bool isError = false,
    String? toolName,
  }) {
    messages.add(
      AgentMessage.tool(
        toolName: toolName ?? call.name,
        toolCallId: call.id,
        isError: isError,
        toolResult: result,
      ),
    );
  }

  void clear() {
    messages.clear();
    _streamingAssistant = false;
  }

  /// Appends a context compaction event. [summary] is empty when compaction
  /// only stubbed old payloads; otherwise it contains the summary text used
  /// for the compacted LLM context.
  void addCompactMessage({String summary = ''}) {
    messages.add(AgentMessage.compact(summary: summary));
  }

  Map<String, Object?> toJson() => _$ConversationToJson(this);

  factory Conversation.fromJson(Map<String, dynamic> raw) => _$ConversationFromJson(raw);
}

/// Leftover `think` fences in ordinary content become a thinking card.
({String think, String reply}) peelAssistantThinkBlocks(String text) {
  const openTag = '\u003cthink\u003e';
  const closeTag = '\u003c/think\u003e';
  final matches = RegExp('$openTag([\\s\\S]*?)$closeTag', caseSensitive: false).allMatches(text);
  if (matches.isEmpty) {
    final open = RegExp(openTag, caseSensitive: false).firstMatch(text);
    if (open == null) return (think: '', reply: text);
    return (think: text.substring(open.end), reply: text.substring(0, open.start));
  }
  final think = StringBuffer();
  final reply = StringBuffer();
  var last = 0;
  for (final match in matches) {
    reply.write(text.substring(last, match.start));
    think.write(match.group(1));
    last = match.end;
  }
  reply.write(text.substring(last));
  return (think: think.toString(), reply: reply.toString());
}
