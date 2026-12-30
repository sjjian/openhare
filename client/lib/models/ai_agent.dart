// ignore_for_file: invalid_annotation_target

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_session.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'ai_agent.freezed.dart';

/// Callbacks supplied by the service when creating an agent.
class AIAgentRunCallbacks {
  const AIAgentRunCallbacks({
    this.onUpdate,
    this.onUsage,
    this.onCompact,
    this.askCompact,
  });

  final void Function()? onUpdate;
  final void Function(LlmUsage usage)? onUsage;
  final void Function()? onCompact;
  final Future<bool> Function()? askCompact;
}

/// Transcript + current loop runtime state returned by [AIAgentRepo].
@freezed
abstract class AIAgentRuntimeModel with _$AIAgentRuntimeModel {
  const factory AIAgentRuntimeModel({
    required AISessionId sessionId,
    @Default([]) List<AgentMessage> messages,
    @Default(false) bool busy,
  }) = _AIAgentRuntimeModel;
}

/// Live agent-run lifecycle per AI session.
///
/// Owns per-session transcript, AgentLoop runtime state and execution. One
/// agent exists for the lifetime of its [AISessionId].
abstract class AIAgentRepo {
  /// Transcript + current loop runtime state for one session.
  AIAgentRuntimeModel getAgent(AISessionId sessionId);

  /// Creates the agent runtime for one session with [systemPrompt] and
  /// [callbacks].
  void createAgent(
    AISessionId sessionId, {
    required String systemPrompt,
    required AIAgentRunCallbacks callbacks,
    int? initialPromptTokens,
  });

  /// Runs one agent turn with [message], [tools] and [provider]; returns null
  /// if the session is already busy. Throws if [createAgent] was not called.
  Future<AIAgentRunResultModel?> run(
    AISessionId sessionId,
    AgentUserMessage message, {
    required List<AgentTool> tools,
    required LlmProvider provider,
  });

  /// Requests cancellation and waits for the active run (if any) to finish.
  Future<void> cancel(AISessionId sessionId);

  /// Cancels the loop, clears runtime state, waits pending writes and
  /// deletes the transcript.
  Future<void> deleteAgent(AISessionId sessionId);
}

/// Result of one completed agent turn. Transcript messages are read through
/// [AIAgentRepo.getAgent] rather than duplicated here.
class AIAgentRunResultModel {
  const AIAgentRunResultModel({this.error, this.cancelled = false});

  final AIAgentErrorModel? error;
  final bool cancelled;
}

abstract final class AIAgentErrorCodes {
  static const String noModel = 'no_model';
  static const String visionUnsupported = 'vision_unsupported';
  static const String emptyMessage = 'empty_message';
  static const String unexpected = 'unexpected';
}

@freezed
abstract class AIAgentErrorModel with _$AIAgentErrorModel {
  const factory AIAgentErrorModel({
    required String code,
    String? detail,
  }) = _AIAgentErrorModel;
}

/// One pending tool approval: generic permission request plus the original
/// tool call that triggered it. The UI derives presentation from [toolCall].
@freezed
abstract class AIAgentApprovalModel with _$AIAgentApprovalModel {
  const factory AIAgentApprovalModel({
    required AIPermissionApprovalRequestModel permission,
    required LlmToolCall toolCall,
  }) = _AIAgentApprovalModel;
}

/// Service-level read model of one AI session's agent.
///
/// Combines [AIAgentRuntimeModel] from the repository with service-owned
/// interaction state ([approval], [compactPrompt], [hasPendingQuestion],
/// [error]) and the latest provider-reported context usage. Nothing here is
/// persisted.
@freezed
abstract class AIAgentModel with _$AIAgentModel {
  const AIAgentModel._();

  const factory AIAgentModel({
    required AISessionId sessionId,
    @Default([]) List<AgentMessage> messages,
    @Default(false) bool busy,
    @Default(0) int contextTokens,
    AIAgentApprovalModel? approval,
    @Default(false) bool compactPrompt,
    @Default(false) bool hasPendingQuestion,
    AIAgentErrorModel? error,
  }) = _AIAgentModel;

  bool get hasInteraction => approval != null || compactPrompt || hasPendingQuestion;
}
