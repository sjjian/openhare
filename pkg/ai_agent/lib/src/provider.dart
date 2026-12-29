import 'dart:convert';
import 'dart:typed_data';

import 'package:freezed_annotation/freezed_annotation.dart';

part 'provider.freezed.dart';
part 'provider.g.dart';

/// A picture attached to a conversation message.
///
/// The original binary is carried with the message (and serialized as base64
/// inside the transcript); [bytes] is null for images without embedded data.
@Freezed(equal: false)
@JsonSerializable(explicitToJson: true)
class LlmImage with _$LlmImage {
  const LlmImage({required this.id, this.mime = 'image/png', this.bytes});

  @override
  final String id;

  @override
  final String mime;

  @override
  @JsonKey(name: 'data', includeIfNull: false, fromJson: _imageBytesFromJson, toJson: _imageBytesToJson)
  final Uint8List? bytes;

  @JsonKey(includeFromJson: false, includeToJson: false)
  bool get hasBytes => bytes != null && bytes!.isNotEmpty;

  factory LlmImage.fromJson(Map<String, dynamic> json) => _$LlmImageFromJson(json);

  Map<String, Object?> toJson() => _$LlmImageToJson(this);

  @override
  bool operator ==(Object other) => other is LlmImage && other.id == id && other.mime == mime;

  @override
  int get hashCode => Object.hash(id, mime);
}

/// Fixed cost so a picture is not priced by its base64 length.
const imageTokenEstimate = 1100;

/// A message in an LLM conversation.
@freezed
@JsonSerializable(explicitToJson: true)
class LlmMessage with _$LlmMessage {
  const LlmMessage({
    required this.role,
    this.content = '',
    this.reasoningContent,
    this.toolCalls = const [],
    this.toolCallId,
    this.name,
    this.images = const [],
  });

  const LlmMessage.system(this.content)
    : role = LlmRole.system,
      reasoningContent = null,
      toolCalls = const [],
      toolCallId = null,
      name = null,
      images = const [];

  const LlmMessage.user(this.content, {this.images = const []})
    : role = LlmRole.user,
      reasoningContent = null,
      toolCalls = const [],
      toolCallId = null,
      name = null;

  const LlmMessage.assistant(this.content, {this.toolCalls = const [], this.reasoningContent})
    : role = LlmRole.assistant,
      toolCallId = null,
      name = null,
      images = const [];

  const LlmMessage.tool({required this.toolCallId, required this.content, this.name})
    : role = LlmRole.tool,
      reasoningContent = null,
      toolCalls = const [],
      images = const [];

  @override
  final LlmRole role;

  @override
  @JsonKey(includeIfNull: false)
  final String content;

  /// Reasoning / thinking content from the assistant turn; sent back to the
  /// model so prompt caches can hit on the same prefix.
  @override
  @JsonKey(name: 'reasoning_content', includeIfNull: false)
  final String? reasoningContent;

  @override
  @JsonKey(name: 'tool_calls', includeIfNull: false)
  final List<LlmToolCall> toolCalls;

  @override
  @JsonKey(name: 'tool_call_id', includeIfNull: false)
  final String? toolCallId;

  @override
  @JsonKey(includeIfNull: false)
  final String? name;

  @override
  @JsonKey(includeIfNull: false)
  final List<LlmImage> images;

  factory LlmMessage.fromJson(Map<String, dynamic> json) => _$LlmMessageFromJson(json);

  Map<String, Object?> toJson() => _$LlmMessageToJson(this);
}

enum LlmRole { system, user, assistant, tool }

/// A function the model asked to call.
@freezed
@JsonSerializable(explicitToJson: true)
class LlmToolCall with _$LlmToolCall {
  const LlmToolCall({required this.id, required this.name, required this.arguments});

  @override
  final String id;

  @override
  @JsonKey(readValue: _readFunctionField, includeToJson: false)
  final String name;

  /// Raw JSON arguments string produced by the model.
  @override
  @JsonKey(readValue: _readFunctionField, fromJson: _argumentsFromJson, includeToJson: false)
  final String arguments;

  @JsonKey(name: 'type', includeFromJson: false, includeToJson: true)
  String get type => 'function';

  @JsonKey(name: 'function', includeFromJson: false, includeToJson: true)
  Map<String, Object?> get function => {'name': name, 'arguments': arguments};

  factory LlmToolCall.fromJson(Map<String, dynamic> json) => _$LlmToolCallFromJson(json);

  Map<String, Object?> toJson() => _$LlmToolCallToJson(this);
}

/// A tool advertised to the model, usually generated from an [AgentTool].
@freezed
@JsonSerializable(explicitToJson: true)
class LlmTool with _$LlmTool {
  const LlmTool({required this.name, required this.description, required this.parameters});

  @override
  @JsonKey(readValue: _readFunctionField, includeToJson: false)
  final String name;

  @override
  @JsonKey(readValue: _readFunctionField, includeToJson: false)
  final String description;

  @override
  @JsonKey(readValue: _readFunctionField, includeToJson: false)
  final Map<String, Object?> parameters;

  @JsonKey(name: 'type', includeFromJson: false, includeToJson: true)
  String get type => 'function';

  @JsonKey(name: 'function', includeFromJson: false, includeToJson: true)
  Map<String, Object?> get function => {
    'name': name,
    'description': description,
    'parameters': parameters,
  };

  factory LlmTool.fromJson(Map<String, dynamic> json) => _$LlmToolFromJson(json);

  Map<String, Object?> toJson() => _$LlmToolToJson(this);
}

/// One request to a language model.
@immutable
class LlmRequest {
  const LlmRequest({
    required this.messages,
    this.tools = const [],
    this.model,
    this.temperature,
    this.maxTokens,
    this.stream = true,
  });

  final List<LlmMessage> messages;
  final List<LlmTool> tools;
  final String? model;
  final double? temperature;
  final int? maxTokens;
  final bool stream;

  LlmRequest copyWith({bool? stream}) => LlmRequest(
    messages: messages,
    tools: tools,
    model: model,
    temperature: temperature,
    maxTokens: maxTokens,
    stream: stream ?? this.stream,
  );
}

/// Incremental events from a completion.
sealed class LlmEvent {
  const LlmEvent();
}

final class LlmTextDelta extends LlmEvent {
  const LlmTextDelta(this.text);
  final String text;
}

/// Chain-of-thought tokens. Visible in the pane and attached to the assistant
/// message in the derived model context.
final class LlmReasoningDelta extends LlmEvent {
  const LlmReasoningDelta(this.text);
  final String text;
}

final class LlmToolCalls extends LlmEvent {
  const LlmToolCalls(this.calls);
  final List<LlmToolCall> calls;
}

final class LlmFinished extends LlmEvent {
  const LlmFinished({this.finishReason = 'stop', this.usage});
  final String finishReason;
  final LlmUsage? usage;
}

final class LlmError extends LlmEvent {
  const LlmError(this.message);
  final String message;
}

/// Prompt / completion counts from a `usage` object.
@immutable
class LlmUsage {
  const LlmUsage({this.promptTokens = 0, this.completionTokens = 0, this.totalTokens = 0});

  final int promptTokens;
  final int completionTokens;
  final int totalTokens;

  /// Default context window when the endpoint does not advertise one.
  static const int contextWindowTokens = 128000;
}

/// The assembled result of one completion.
@immutable
class LlmCompletion {
  const LlmCompletion({this.text = '', this.toolCalls = const [], this.finishReason = 'stop', this.usage});

  final String text;
  final List<LlmToolCall> toolCalls;
  final String finishReason;
  final LlmUsage? usage;

  bool get wantsTools => toolCalls.isNotEmpty;
}

/// Talks to a language model.
abstract class LlmProvider {
  int _totalTokens = 0;

  String get name;

  /// Context window configured for this LLM endpoint/model.
  int get contextWindowTokens => LlmUsage.contextWindowTokens;

  /// Cumulative tokens reported by completed requests for this provider.
  int get totalTokens => _totalTokens;

  /// Records usage returned by the remote endpoint for one request.
  void recordUsage(LlmUsage usage) {
    final total = usage.totalTokens > 0 ? usage.totalTokens : usage.promptTokens + usage.completionTokens;
    if (total > 0) _totalTokens += total;
  }

  /// Completes [request], yielding text deltas and then either tool calls or
  /// a finished event. A provider that cannot stream still yields one text
  /// delta with the whole reply.
  Stream<LlmEvent> complete(LlmRequest request);

  /// A single-shot helper for callers that do not want to stream.
  Future<LlmCompletion> completeOnce(LlmRequest request) async {
    final buffer = StringBuffer();
    var collected = const <LlmToolCall>[];
    var finish = 'stop';
    LlmUsage? usage;
    await for (final event in complete(request.copyWith(stream: false))) {
      switch (event) {
        case LlmTextDelta(text: final delta):
          buffer.write(delta);
        case LlmReasoningDelta():
          break;
        case LlmToolCalls(calls: final seenCalls):
          collected = seenCalls;
        case LlmFinished(finishReason: final reason, usage: final seen):
          finish = reason;
          if (seen != null) usage = seen;
        case LlmError(message: final message):
          throw LlmException(message);
      }
    }
    return LlmCompletion(text: buffer.toString(), toolCalls: collected, finishReason: finish, usage: usage);
  }

  /// Releases resources held by the provider.
  void dispose() {}
}

/// A provider failed in a way the agent should report, not crash over.
class LlmException implements Exception {
  const LlmException(this.message);
  final String message;

  @override
  String toString() => 'LlmException: $message';
}

String _argumentsFromJson(Object? raw) {
  if (raw is String) {
    final text = raw.trim();
    return text.isEmpty ? '{}' : text;
  }
  if (raw is Map) {
    return jsonEncode({for (final entry in raw.entries) '${entry.key}': entry.value});
  }
  return '{}';
}

Uint8List? _imageBytesFromJson(Object? raw) {
  if (raw == null) return null;
  if (raw is! String) throw const FormatException('Image data must be a base64 string.');
  return raw.isEmpty ? null : base64Decode(raw);
}

String? _imageBytesToJson(Uint8List? bytes) => bytes == null || bytes.isEmpty ? null : base64Encode(bytes);

Object? _readFunctionField(Map json, String key) => (json['function'] as Map)[key];
