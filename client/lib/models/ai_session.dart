// ignore_for_file: invalid_annotation_target

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_agent.dart';
import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/models/instances.dart';
import 'package:client/models/sessions.dart';
import 'package:client/models/sql_result_detail.dart';
import 'package:db_driver/db_driver.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'ai_session.freezed.dart';
part 'ai_session.g.dart';

/// Persisted metadata and list operations for AI sessions.
abstract class AISessionRepo {
  AISessionModel newSession({String title});

  List<AISessionModel> getSessions();

  /// Persists list order using the given ordered session ids.
  void reorderSessions(List<AISessionId> orderedIds);

  /// Removes persisted session metadata only. The service layer coordinates
  /// deleting the agent/transcript and disposing bound runtime resources.
  Future<void> deleteSession(AISessionId sessionId);

  AISessionModel? getSession(AISessionId sessionId);

  void updateTitle(AISessionId sessionId, String title, DateTime updatedAt);

  void updatePermissions(
    AISessionId sessionId,
    AIPermissionPolicyModel permissions,
    DateTime updatedAt,
  );

  void updateUpdatedAt(AISessionId sessionId, DateTime updatedAt);
}

/// Message returned to the model when the user cancels a running query.
const kAIQueryCancelledByUserMessage = 'The user manually cancelled this query.';

/// 每个数据库会话最多保留的查询记录数，超出后淘汰最早的已结束记录。
const int kAIDBQueriesPerSessionLimit = 50;

/// Error raised by AI DB session operations before crossing into the sandbox API.
class AIDBException implements Exception {
  const AIDBException(this.code, this.message, {this.data});

  final String code;
  final String message;
  final Object? data;

  @override
  String toString() => message;
}

/// Runtime database sessions and query jobs bound to one AI session.
///
/// Like `SessionConnRepo` for SQL editor sessions, this repo owns the live
/// connection resources; nothing here is persisted to disk.
abstract class AIDBSessionsRepo {
  List<AIDBSessionModel> getDbSessions(AISessionId sessionId);

  AIDBSessionModel? getDbSession(AISessionId sessionId, SessionId dbSessionId);

  void ensureSession(AISessionId sessionId, {void Function()? onChanged});

  Future<AIDBSessionModel> openSession(
    AISessionId sessionId, {
    required InstanceModel instance,
    DatabaseRef? schema,
  });

  Future<void> reconnectSession(AISessionId sessionId, SessionId dbSessionId);

  Future<void> closeSession(AISessionId sessionId, SessionId dbSessionId);

  Future<AIDBSessionModel> setSessionSchema(
    AISessionId sessionId,
    SessionId dbSessionId,
    String schemaText,
  );

  /// Public opaque ids exposed to the AI tools for one in-memory state.
  String publicSessionId(AISessionId sessionId, SessionId dbSessionId);

  SessionId? resolvePublicSessionId(AISessionId sessionId, String publicSessionId);

  String publicQueryId(AISessionId sessionId, int queryId);

  int? resolvePublicQueryId(AISessionId sessionId, String publicQueryId);

  SQLResultDetailModel runQuery(AISessionId sessionId, SessionId dbSessionId, String sql);

  SQLResultDetailModel queryOf(AISessionId sessionId, int queryId);

  List<SQLResultDetailModel> listQueries(AISessionId sessionId, {SessionId? dbSessionId});

  Future<SQLResultDetailModel> waitQuery(
    AISessionId sessionId,
    int queryId, {
    int timeoutMs = 30000,
  });

  BaseQueryResult? queryResult(AISessionId sessionId, int queryId);

  void cancelQuery(AISessionId sessionId, int queryId);

  void cancelQueries(AISessionId sessionId);

  Future<void> disposeSession(AISessionId sessionId);

  Future<void> disposeAll();
}

@freezed
abstract class AISessionId with _$AISessionId {
  @JsonSerializable(explicitToJson: true)
  const factory AISessionId({
    required int value,
  }) = _AISessionId;

  factory AISessionId.fromJson(Map<String, dynamic> json) => _$AISessionIdFromJson(json);
}

/// In-memory database session owned by one AI session.
///
/// Immutable view snapshot of one ephemeral database session owned by an AI
/// session. The live resource composition lives in [AIDBSessionsRepo]; this
/// model is never stored and is rebuilt from the live session on read.
@freezed
abstract class AIDBSessionModel with _$AIDBSessionModel {
  const factory AIDBSessionModel({
    required SessionId id,
    required InstanceId instanceId,
    required String instanceName,
    required DatabaseType dbType,
    DatabaseRef? schema,
    @Default(SQLConnectState.connecting) SQLConnectState state,
    String? error,
  }) = _AIDBSessionModel;
}

/// Runtime resources bound to one AI session.
@freezed
abstract class AIDBSessionsModel with _$AIDBSessionsModel {
  const factory AIDBSessionsModel({
    @Default([]) List<AIDBSessionModel> dbSessions,
    @Default([]) List<SQLResultDetailModel> queries,
  }) = _AIDBSessionsModel;
}

/// AI session page tab list model.
///
/// Mirrors the session tabs model: session list + selected session id.
@freezed
abstract class AISessionsModel with _$AISessionsModel {
  const AISessionsModel._();

  const factory AISessionsModel({
    @Default([]) List<AISessionModel> sessions,
    AISessionId? selectedSessionId,
  }) = _AISessionsModel;

  AISessionModel? get selectedSession {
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

/// AI 会话右侧栏展开状态。
@freezed
abstract class AISessionDrawerModel with _$AISessionDrawerModel {
  const factory AISessionDrawerModel({
    required AISessionId sessionId,
    required bool isRightPageOpen,
  }) = _AISessionDrawerModel;
}

/// AI 会话右侧栏的选中状态与视图模式。
@freezed
abstract class AISidePanelModel with _$AISidePanelModel {
  const AISidePanelModel._();

  const factory AISidePanelModel({
    required AISessionId sessionId,
    SessionId? selectedDbSessionId,
    int? selectedQueryId,
    @Default(false) bool showSqlCode,
  }) = _AISidePanelModel;
}

/// Everything the AI session detail page needs for one selected session.
@freezed
abstract class AISessionDetailModel with _$AISessionDetailModel {
  const AISessionDetailModel._();

  const factory AISessionDetailModel({
    required AISessionModel session,
    required AIAgentModel agent,
    required AIDBSessionsModel dbSessions,
    required LLMAgentsModel llmAgents,
  }) = _AISessionDetailModel;

  AISessionId get sessionId => session.id;
  List<AgentMessage> get messages => agent.messages;
  bool get hasImages => messages.any((message) => message.hasImages);
}

@freezed
abstract class AISessionModel with _$AISessionModel {
  const factory AISessionModel({
    required AISessionId id,
    @Default('') String title,
    @Default(AIPermissionPolicyModel()) AIPermissionPolicyModel permissions,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) = _AISessionModel;
}
