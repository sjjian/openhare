// ignore_for_file: invalid_annotation_target

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_chat_permission.dart';
import 'package:client/models/ai_chat_tools.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/models/instances.dart';
import 'package:client/models/sessions.dart';
import 'package:client/models/sql_result_detail.dart';
import 'package:db_driver/db_driver.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:js_sandbox/js_sandbox.dart';

part 'ai_chat.freezed.dart';
part 'ai_chat.g.dart';

/// Persisted metadata, transcript and chat session list operations for AI chats.
abstract class AIChatSessionRepo {
  AIChatSessionModel newSession({String title});

  /// Lists standalone AI chat sessions.
  List<AIChatSessionModel> getSessions();

  /// Persists list order using the given ordered session ids.
  void reorderSessions(List<AIChatSessionId> orderedIds);

  /// Waits pending writes, then removes session metadata and transcript file.
  Future<void> deleteSession(AIChatSessionId sessionId);

  AIChatSessionModel? getSession(AIChatSessionId sessionId);

  void updateSessionTitle(AIChatSessionId sessionId, String title, DateTime updatedAt);

  void updateSessionPermissions(
    AIChatSessionId sessionId,
    AIChatPermissionPolicyModel permissions,
    DateTime updatedAt,
  );

  void updateSessionProgress(
    AIChatSessionId sessionId,
    AIChatSessionProgressModel progress,
    DateTime updatedAt,
  );

  void updateSessionUpdatedAt(AIChatSessionId sessionId, DateTime updatedAt);

  /// Appends one typed message to this session's transcript.
  Future<void> appendMessage(AIChatSessionId sessionId, AgentMessage message);
}

/// Transient interaction state for one running AI chat session.
///
/// Derived from the agent repository state and exposed through the watched
/// session detail model; never persisted.
class AIChatInteractionModel {
  const AIChatInteractionModel({
    this.busy = false,
    this.approval,
    this.compactPrompt = false,
  });

  final bool busy;
  final AIChatSessionApprovalRequestModel? approval;
  final bool compactPrompt;

  bool get hasInteraction => approval != null || compactPrompt;
}

/// One agent turn run request assembled by the service layer.
///
/// The service registers tools, selects the platform LLM provider and prepares
/// prompts/messages; the agent repo owns creating and running the AgentLoop.
class AIChatAgentRunConfig {
  const AIChatAgentRunConfig({
    required this.provider,
    required this.tools,
    required this.messages,
    required this.userText,
    required this.systemPrompt,
    required this.contextWindowTokens,
    required this.maxTurns,
    this.images = const [],
    this.modelText,
    this.initialPromptTokens,
    this.onStarted,
    this.onUpdate,
    this.onUsage,
    this.onCompact,
    this.onCompactPromptChanged,
  });

  final LlmProvider provider;
  final List<AgentTool> tools;
  final List<AgentMessage> messages;
  final String userText;
  final List<LlmImage> images;
  final String? modelText;
  final String systemPrompt;
  final int contextWindowTokens;
  final int maxTurns;
  final int? initialPromptTokens;
  final void Function()? onStarted;
  final void Function(List<AgentMessage> messages)? onUpdate;
  final void Function(LlmUsage usage)? onUsage;
  final void Function(List<AgentMessage> messages)? onCompact;
  final void Function(bool asking)? onCompactPromptChanged;
}

/// Result snapshot of one completed agent turn.
class AIChatAgentRunResultModel {
  const AIChatAgentRunResultModel({required this.messages, this.error});

  final List<AgentMessage> messages;
  final String? error;
}

/// One sandbox/tool descriptor model exposed to the service layer for tool
/// registration.
class AIChatToolDescriptorModel {
  const AIChatToolDescriptorModel({
    required this.name,
    required this.signature,
    required this.description,
    this.resolvePermissionAction,
  });

  final String name;
  final String signature;
  final String description;

  /// Optional per-tool permission resolver. Returning null skips permission
  /// validation for that call; each tool decides whether it needs a check.
  final AIChatPermissionAction? Function(AIChatSessionId sessionId, Map<String, Object?> params)?
  resolvePermissionAction;
}

/// Business capabilities callable as agent tools (database sessions, queries,
/// saved instances). Registered as [AgentTool]s by the service layer.
abstract class AIChatToolRepo {
  List<AIChatToolDescriptorModel> get tools;

  String documentation();

  Future<Object?> invoke({
    required AIChatSessionId sessionId,
    required String name,
    required Map<String, Object?> params,
  });
}

/// Permission control business capabilities owned by the repository layer.
abstract class AIChatPermissionRepo {
  AIChatSessionApprovalRequestModel approvalRequestFor({
    required AIChatSessionId sessionId,
    required String toolName,
    required AIChatPermissionAction action,
    required Map<String, Object?> params,
  });

  Future<void> authorizeTool({
    required AIChatSessionId sessionId,
    required String toolName,
    required AIChatPermissionAction action,
    required AIChatPermissionPolicyModel permissions,
    required Map<String, Object?> params,
    AIChatPermissionMode mode = AIChatPermissionMode.interactive,
    Future<bool> Function(AIChatSessionApprovalRequestModel request)? requestApproval,
  });
}

/// Pure in-memory sandbox bridge: only exposes fetching query result tables.
abstract class AIChatSandboxApiRepo {
  String documentation();

  Future<Map<String, Object?>> getQueryResult({
    required AIChatSessionId sessionId,
    required int queryId,
  });
}

/// Error raised by AI chat DB session operations before crossing into the sandbox API.
class AIChatDbException implements Exception {
  const AIChatDbException(this.code, this.message, {this.data});

  final String code;
  final String message;
  final Object? data;

  @override
  String toString() => message;
}

/// Runtime database sessions and query jobs owned by AI chat sessions.
///
/// Like `SessionConnRepo` for SQL editor sessions, this repo owns the live
/// connection resources; nothing here is persisted to disk.
abstract class AIChatDbSessionsRepo {
  List<AIChatDbSessionModel> getDbSessions(AIChatSessionId sessionId);

  AIChatDbSessionModel? getDbSession(AIChatSessionId sessionId, SessionId dbSessionId);

  void ensureSession(AIChatSessionId sessionId, {void Function()? onChanged});

  Future<AIChatDbSessionModel> openSession(
    AIChatSessionId sessionId, {
    required InstanceModel instance,
    DatabaseRef? schema,
  });

  Future<void> reconnectSession(AIChatSessionId sessionId, SessionId dbSessionId);

  Future<void> closeSession(AIChatSessionId sessionId, SessionId dbSessionId);

  Future<AIChatDbSessionModel> setSessionSchema(
    AIChatSessionId sessionId,
    SessionId dbSessionId,
    String schemaText,
  );

  SQLResultDetailModel runQuery(AIChatSessionId sessionId, SessionId dbSessionId, String sql);

  SQLResultDetailModel queryOf(AIChatSessionId sessionId, int queryId);

  List<SQLResultDetailModel> listQueries(AIChatSessionId sessionId, {SessionId? dbSessionId});

  Future<SQLResultDetailModel> waitQuery(
    AIChatSessionId sessionId,
    int queryId, {
    int timeoutMs = 30000,
  });

  BaseQueryResult? queryResult(AIChatSessionId sessionId, int queryId);

  void cancelQuery(AIChatSessionId sessionId, int queryId);

  Future<void> disposeSession(AIChatSessionId sessionId);

  Future<void> disposeAll();
}

/// Live agent-run lifecycle per AI chat session.
///
/// Owns per-session AgentLoop execution, sandbox script runtime and pending
/// question/compact interactions. The service layer registers tools
/// and coordinates UI/platform interactions through high-level actions.
abstract class AIChatAgentRepo {
  /// Runs one agent turn; returns null if the session is already busy.
  Future<AIChatAgentRunResultModel?> runSession(
    AIChatSessionId sessionId,
    AIChatAgentRunConfig config,
  );

  void cancelSession(AIChatSessionId sessionId);

  AIChatInteractionModel interactionOf(AIChatSessionId sessionId);

  Future<AskToolOutputModel> askQuestion(AIChatSessionId sessionId);

  void resolveQuestion(AIChatSessionId sessionId, AskToolOutputModel answer);

  void resolveCompact(AIChatSessionId sessionId, bool allowed);

  Future<bool> askApproval(
    AIChatSessionId sessionId,
    AIChatSessionApprovalRequestModel request, {
    required void Function(AIChatSessionApprovalRequestModel? current) onApprovalChanged,
  });

  void resolveApproval(AIChatSessionId sessionId, bool approved, {String? requestId});

  Future<ScriptRunResult> runScript({
    required AIChatSessionId sessionId,
    required String source,
    int maxApiCalls = 100,
    int maxResultBytes = 16384,
  });

  Future<void> disposeSession(AIChatSessionId sessionId);

  Future<void> disposeAll();
}

@freezed
abstract class AIChatSessionId with _$AIChatSessionId {
  @JsonSerializable(explicitToJson: true)
  const factory AIChatSessionId({
    required int value,
  }) = _AIChatSessionId;

  factory AIChatSessionId.fromJson(Map<String, dynamic> json) => _$AIChatSessionIdFromJson(json);
}

@freezed
abstract class AIChatSessionProgressModel with _$AIChatSessionProgressModel {
  const AIChatSessionProgressModel._();

  const factory AIChatSessionProgressModel({
    /// 最近一次请求实际占用的上下文 prompt tokens
    @Default(0) int contextTokens,

    /// 当前模型的上下文硬上限
    @Default(128000) int contextTokenLimit,

    /// 本对话累计 usage tokens
    @Default(0) int totalTokens,
  }) = _AIChatSessionProgressModel;
}

/// In-memory database session owned by one AI chat session.
///
/// Immutable view snapshot of one ephemeral database session owned by an AI
/// chat session. The live resource composition lives in the AI chat DB session
/// service; this model is never stored and is rebuilt from the live session on read.
@freezed
abstract class AIChatDbSessionModel with _$AIChatDbSessionModel {
  const factory AIChatDbSessionModel({
    required SessionId id,
    required InstanceId instanceId,
    required String instanceName,
    required DatabaseType dbType,
    DatabaseRef? schema,
    @Default(SQLConnectState.connecting) SQLConnectState state,
    String? error,
  }) = _AIChatDbSessionModel;
}

abstract final class AIChatSessionErrorCodes {
  static const String noModel = 'no_model';
  static const String visionUnsupported = 'vision_unsupported';
  static const String emptyMessage = 'empty_message';
  static const String maxTurns = 'max_turns';
  static const String unexpected = 'unexpected';
}

@freezed
abstract class AIChatSessionErrorModel with _$AIChatSessionErrorModel {
  const factory AIChatSessionErrorModel({
    required String code,
    String? detail,
  }) = _AIChatSessionErrorModel;
}

/// AI Chat page tab list model.
///
/// Mirrors the session tabs model: session list + selected session id.
@freezed
abstract class AIChatSessionsModel with _$AIChatSessionsModel {
  const AIChatSessionsModel._();

  const factory AIChatSessionsModel({
    @Default([]) List<AIChatSessionModel> sessions,
    AIChatSessionId? selectedSessionId,
  }) = _AIChatSessionsModel;

  AIChatSessionModel? get selectedSession {
    final selected = selectedSessionId;
    if (selected != null) {
      for (final session in sessions) {
        if (session.id == selected) return session;
      }
    }
    return sessions.isEmpty ? null : sessions.first;
  }

  int get selectedIndex {
    final selected = selectedSession;
    if (selected == null) return -1;
    return sessions.indexOf(selected);
  }
}

/// Everything the AI Chat detail page needs for one selected session.
@freezed
abstract class AIChatSessionDetailModel with _$AIChatSessionDetailModel {
  const AIChatSessionDetailModel._();

  const factory AIChatSessionDetailModel({
    required AIChatSessionModel session,
    required LLMAgentsModel llmAgents,
    @Default([]) List<AIChatDbSessionModel> dbSessions,
    @Default([]) List<SQLResultDetailModel> queries,
    @Default(AIChatInteractionModel()) AIChatInteractionModel interaction,
  }) = _AIChatSessionDetailModel;

  AIChatSessionId get sessionId => session.id;
  List<AgentMessage> get messages => session.messages;
  bool get hasImages => messages.any((message) => message.hasImages);
}

@freezed
abstract class AIChatSessionModel with _$AIChatSessionModel {
  const factory AIChatSessionModel({
    required AIChatSessionId id,
    @Default('') String title,
    @Default([]) List<AgentMessage> messages,
    @Default(AIChatPermissionPolicyModel()) AIChatPermissionPolicyModel permissions,
    @Default(AIChatSessionProgressModel()) AIChatSessionProgressModel progress,
    AIChatSessionErrorModel? error,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) = _AIChatSessionModel;
}
