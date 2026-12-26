import 'dart:async';

import 'package:client/models/ai_chat.dart';
import 'package:client/models/instances.dart';
import 'package:client/models/sessions.dart';
import 'package:client/models/sql_result_detail.dart';
import 'package:client/repositories/instances/session_conn.dart';
import 'package:db_driver/db_driver.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'db_session.g.dart';

/// One live database session owned by an AI chat session.
///
/// Like [SessionConn] for SQL editor sessions, this is a composition wrapper
/// around the underlying instance/connection resource.
class AIChatDbSession {
  AIChatDbSession({
    required this.id,
    required InstanceModel instance,
    DatabaseRef? schema,
  }) : conn = SessionConn(model: instance, currentSchema: schema);

  final SessionId id;
  final SessionConn conn;
  Future<void>? _connecting;

  InstanceId get instanceId => conn.model.id;
  String get instanceName => conn.model.name;
  DatabaseType get dbType => conn.model.dbType;
  DatabaseRef? get schema => conn.currentSchema;
  SQLConnectState get state => conn.state;
  String? get error => conn.errorMsg;
  bool get isConnected => conn.conn2 != null && SQLConnectState.isConnected(conn.state);

  AIChatDbSessionModel toModel() => AIChatDbSessionModel(
    id: id,
    instanceId: instanceId,
    instanceName: instanceName,
    dbType: dbType,
    schema: schema,
    state: state,
    error: error,
  );

  Future<void> connect({required void Function() onChanged}) async {
    await conn.connect(
      onStateChangedCallback: onChanged,
      onSchemaChangedCallback: (_) => onChanged(),
    );
  }

  Future<void> ensureConnected({required void Function() onChanged}) async {
    if (isConnected) return;
    final pending = _connecting;
    if (pending != null) {
      await pending;
      if (isConnected) return;
      throw const AIChatDbException('session_not_connected', 'Database session is not connected.');
    }
    final future = connect(onChanged: onChanged);
    _connecting = future;
    try {
      await future;
    } finally {
      if (identical(_connecting, future)) _connecting = null;
    }
    if (!isConnected) {
      throw const AIChatDbException('session_not_connected', 'Database session is not connected.');
    }
  }

  Future<void> close() => conn.close();
}

class _QueryJob {
  _QueryJob(this.queryId, this.dbSessionId);

  final int queryId;
  final SessionId dbSessionId;
  bool cancelRequested = false;
  final Completer<void> done = Completer<void>();

  void complete() {
    if (!done.isCompleted) done.complete();
  }
}

class _SessionDbState {
  _SessionDbState(this.sessionId, this.onChanged);

  final AIChatSessionId sessionId;
  void Function()? onChanged;
  final Map<SessionId, AIChatDbSession> sessions = {};
  final Map<int, SQLResultDetailModel> queries = {};
  final Map<int, _QueryJob> jobs = {};
  int nextSessionId = 1;
  int nextQueryId = 1;
  bool disposed = false;

  void notify() => onChanged?.call();
}

class AIChatDbSessionsRepoImpl implements AIChatDbSessionsRepo {
  final Map<AIChatSessionId, _SessionDbState> _states = {};

  _SessionDbState _stateFor(AIChatSessionId sessionId) {
    return _states.putIfAbsent(sessionId, () => _SessionDbState(sessionId, null));
  }

  @override
  void ensureSession(AIChatSessionId sessionId, {void Function()? onChanged}) {
    final state = _stateFor(sessionId);
    if (onChanged != null) state.onChanged = onChanged;
  }

  @override
  List<AIChatDbSessionModel> getDbSessions(AIChatSessionId sessionId) {
    final state = _states[sessionId];
    if (state == null) return const [];
    return [for (final session in state.sessions.values) session.toModel()];
  }

  @override
  AIChatDbSessionModel? getDbSession(AIChatSessionId sessionId, SessionId dbSessionId) {
    return _states[sessionId]?.sessions[dbSessionId]?.toModel();
  }

  AIChatDbSession _requireSession(_SessionDbState state, SessionId dbSessionId) {
    final session = state.sessions[dbSessionId];
    if (session == null) {
      throw AIChatDbException('session_not_found', 'Unknown database session: ${dbSessionId.value}');
    }
    return session;
  }

  void _onSessionChanged(AIChatSessionId sessionId, SessionId dbSessionId) {
    final state = _states[sessionId];
    if (state == null || !state.sessions.containsKey(dbSessionId)) return;
    state.notify();
  }

  @override
  Future<AIChatDbSessionModel> openSession(
    AIChatSessionId sessionId, {
    required InstanceModel instance,
    DatabaseRef? schema,
  }) async {
    final state = _stateFor(sessionId);
    if (state.disposed) {
      throw const AIChatDbException('session_disposed', 'AI chat session database state has been disposed.');
    }
    for (final existing in state.sessions.values) {
      if (existing.instanceId.value == instance.id.value && existing.schema == schema) {
        return existing.toModel();
      }
    }
    final session = AIChatDbSession(
      id: SessionId(value: state.nextSessionId++),
      instance: instance,
      schema: schema,
    );
    state.sessions[session.id] = session;
    state.notify();
    try {
      await session.connect(onChanged: () => _onSessionChanged(sessionId, session.id));
      _onSessionChanged(sessionId, session.id);
      return session.toModel();
    } catch (error) {
      _onSessionChanged(sessionId, session.id);
      throw AIChatDbException('session_connect_failed', '$error');
    }
  }

  @override
  Future<void> reconnectSession(AIChatSessionId sessionId, SessionId dbSessionId) async {
    final state = _stateFor(sessionId);
    final session = state.sessions[dbSessionId];
    if (session == null) {
      throw const AIChatDbException('session_not_found', 'Unknown database session.');
    }
    try {
      await session.connect(onChanged: () => _onSessionChanged(sessionId, session.id));
      _onSessionChanged(sessionId, session.id);
    } catch (error) {
      _onSessionChanged(sessionId, session.id);
      throw AIChatDbException('session_connect_failed', '$error');
    }
  }

  @override
  Future<void> closeSession(AIChatSessionId sessionId, SessionId dbSessionId) async {
    final state = _stateFor(sessionId);
    final session = state.sessions[dbSessionId];
    if (session == null) {
      throw const AIChatDbException('session_not_found', 'Unknown database session.');
    }
    for (final job in state.jobs.values) {
      if (job.dbSessionId == dbSessionId) {
        _cancelRecord(state, job);
      }
    }
    await session.close();
    state.sessions.remove(dbSessionId);
    state.notify();
  }

  @override
  Future<AIChatDbSessionModel> setSessionSchema(
    AIChatSessionId sessionId,
    SessionId dbSessionId,
    String schemaText,
  ) async {
    final state = _stateFor(sessionId);
    final session = _requireSession(state, dbSessionId);
    final schema = DatabaseRef.fromString(schemaText);
    await session.ensureConnected(onChanged: () => _onSessionChanged(sessionId, session.id));
    await session.conn.setCurrentSchema(schema);
    _onSessionChanged(sessionId, session.id);
    return session.toModel();
  }

  @override
  SQLResultDetailModel runQuery(AIChatSessionId sessionId, SessionId dbSessionId, String sql) {
    final state = _stateFor(sessionId);
    final session = _requireSession(state, dbSessionId);
    final trimmed = sql.trim();
    if (trimmed.isEmpty) {
      throw const AIChatDbException('sql_empty', 'SQL statement is empty.');
    }
    final queryValue = state.nextQueryId++;
    final model = SQLResultDetailModel(
      resultId: ResultId(sessionId: session.id, value: queryValue),
      state: SQLExecuteState.init,
      query: trimmed,
    );
    state.queries[queryValue] = model;
    final job = _QueryJob(queryValue, session.id);
    state.jobs[queryValue] = job;
    state.notify();
    unawaited(_executeQuery(state, session, job));
    return model;
  }

  Future<void> _executeQuery(
    _SessionDbState state,
    AIChatDbSession session,
    _QueryJob job,
  ) async {
    final sessionId = state.sessionId;
    var model = state.queries[job.queryId];
    if (model == null) return;
    final initial = model;
    BaseQueryResult? queryResult;
    String? failedCode;
    String? failedMessage;
    Duration? duration;
    try {
      if (state.disposed) {
        throw const AIChatDbException('cancelled', 'AI chat session database state has been disposed.');
      }
      if (job.cancelRequested) {
        _markQueryCancelled(state, job);
        return;
      }
      model = initial.copyWith(state: SQLExecuteState.executing);
      state.queries[job.queryId] = model;
      state.notify();
      final currentSession = state.sessions[session.id] ?? session;
      await currentSession.ensureConnected(onChanged: () => _onSessionChanged(sessionId, session.id));
      if (job.cancelRequested) {
        _markQueryCancelled(state, job);
        return;
      }
      final start = DateTime.now();
      queryResult = await currentSession.conn.query(model.query ?? '', limit: 1000);
      duration = DateTime.now().difference(start);
      if (job.cancelRequested) {
        _markQueryCancelled(state, job, duration: duration);
        return;
      }
    } on QueryCancelledException {
      _markQueryCancelled(state, job, duration: duration);
      return;
    } on AIChatDbException catch (error) {
      failedCode = error.code;
      failedMessage = error.message;
    } catch (error) {
      failedCode = 'query_failed';
      failedMessage = '$error';
    }
    if (state.disposed) return;
    if (job.cancelRequested) {
      _markQueryCancelled(state, job, duration: duration);
      return;
    }
    final latest = state.queries[job.queryId];
    if (latest == null) return;
    if (failedMessage != null) {
      state.queries[job.queryId] = latest.copyWith(
        state: SQLExecuteState.error,
        executeTime: duration,
        error: failedMessage,
        errorCode: failedCode,
      );
      job.complete();
      state.notify();
      return;
    }
    state.queries[job.queryId] = latest.copyWith(
      state: SQLExecuteState.done,
      queryId: queryResult?.queryId,
      executeTime: duration,
      error: null,
      errorCode: null,
      data: queryResult,
    );
    job.complete();
    state.notify();
  }

  void _markQueryCancelled(_SessionDbState state, _QueryJob job, {Duration? duration}) {
    final model = state.queries[job.queryId];
    if (model == null || model.state == SQLExecuteState.cancel) return;
    state.queries[job.queryId] = model.copyWith(
      state: SQLExecuteState.cancel,
      executeTime: duration,
      error: 'Query cancelled.',
      errorCode: 'cancelled',
    );
    job.complete();
    state.notify();
  }

  SQLResultDetailModel _requireQuery(AIChatSessionId sessionId, int queryId) {
    final query = _states[sessionId]?.queries[queryId];
    if (query == null) {
      throw AIChatDbException('query_not_found', 'Unknown query: $queryId');
    }
    return query;
  }

  @override
  SQLResultDetailModel queryOf(AIChatSessionId sessionId, int queryId) => _requireQuery(sessionId, queryId);

  @override
  List<SQLResultDetailModel> listQueries(AIChatSessionId sessionId, {SessionId? dbSessionId}) {
    final queries = _states[sessionId]?.queries.values ?? const <SQLResultDetailModel>[];
    if (dbSessionId == null) return queries.toList(growable: false);
    return [
      for (final query in queries)
        if (query.resultId.sessionId == dbSessionId) query,
    ];
  }

  @override
  Future<SQLResultDetailModel> waitQuery(
    AIChatSessionId sessionId,
    int queryId, {
    int timeoutMs = 30000,
  }) async {
    final model = _requireQuery(sessionId, queryId);
    if (model.state == SQLExecuteState.done ||
        model.state == SQLExecuteState.error ||
        model.state == SQLExecuteState.cancel) {
      return model;
    }
    final state = _stateFor(sessionId);
    final job = state.jobs[queryId];
    if (job == null) return model;
    final timeout = timeoutMs.clamp(1, 120000);
    await Future.any<void>([
      job.done.future,
      Future<void>.delayed(Duration(milliseconds: timeout)),
    ]);
    return _states[sessionId]?.queries[queryId] ?? model;
  }

  @override
  BaseQueryResult? queryResult(AIChatSessionId sessionId, int queryId) {
    final model = _requireQuery(sessionId, queryId);
    if (model.state == SQLExecuteState.error) {
      throw AIChatDbException(
        'query_failed',
        model.error ?? 'Query failed.',
        data: {'errorCode': model.errorCode},
      );
    }
    if (model.state == SQLExecuteState.cancel) {
      throw const AIChatDbException('query_cancelled', 'Query was cancelled.');
    }
    if (model.state != SQLExecuteState.done) {
      throw AIChatDbException('query_not_done', 'Query is not finished yet.', data: {'state': model.state.name});
    }
    return model.data;
  }

  @override
  void cancelQuery(AIChatSessionId sessionId, int queryId) {
    _requireQuery(sessionId, queryId);
    final state = _stateFor(sessionId);
    final job = state.jobs[queryId];
    if (job != null) _cancelRecord(state, job);
  }

  void _cancelRecord(_SessionDbState state, _QueryJob job) {
    final model = state.queries[job.queryId];
    if (model == null ||
        model.state == SQLExecuteState.done ||
        model.state == SQLExecuteState.error ||
        model.state == SQLExecuteState.cancel) {
      return;
    }
    job.cancelRequested = true;
    final session = state.sessions[job.dbSessionId];
    if (model.state == SQLExecuteState.executing && session != null && session.isConnected) {
      unawaited(session.conn.killQuery());
    }
    _markQueryCancelled(state, job);
  }

  @override
  Future<void> disposeSession(AIChatSessionId sessionId) async {
    final state = _states.remove(sessionId);
    if (state == null) return;
    state.disposed = true;
    for (final job in state.jobs.values) {
      job.cancelRequested = true;
      job.complete();
    }
    for (final session in state.sessions.values.toList()) {
      await session.close();
    }
    state.sessions.clear();
    state.queries.clear();
    state.jobs.clear();
    state.notify();
  }

  @override
  Future<void> disposeAll() async {
    for (final sessionId in _states.keys.toList()) {
      await disposeSession(sessionId);
    }
  }
}

@Riverpod(keepAlive: true)
AIChatDbSessionsRepo aiChatDbSessionsRepo(Ref ref) {
  final repo = AIChatDbSessionsRepoImpl();
  ref.onDispose(() {
    unawaited(repo.disposeAll());
  });
  return repo;
}
