import 'dart:async';

import 'package:client/models/ai_session.dart';
import 'package:client/models/instances.dart';
import 'package:client/models/sessions.dart';
import 'package:client/models/sql_result_detail.dart';
import 'package:client/repositories/instances/session_conn.dart';
import 'package:db_driver/db_driver.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

part 'db_session.g.dart';

/// One live database session owned by an AI session.
///
/// Like [SessionConn] for SQL editor sessions, this is a composition wrapper
/// around the underlying instance/connection resource.
class AIDBSession {
  AIDBSession({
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

  AIDBSessionModel toModel() => AIDBSessionModel(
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
      throw const AIDBException('session_not_connected', 'Database session is not connected.');
    }
    final future = connect(onChanged: onChanged);
    _connecting = future;
    try {
      await future;
    } finally {
      if (identical(_connecting, future)) _connecting = null;
    }
    if (!isConnected) {
      throw const AIDBException('session_not_connected', 'Database session is not connected.');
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
  _SessionDbState(this.sessionId, this.onChanged)
    : publicToken = const Uuid().v4().replaceAll('-', '').substring(0, 12) {
    // Internal ids only live for this process and are used by the UI models.
    // Seed them from the current time to avoid stale UI bundle keys, while the
    // AI-facing ids use the per-state public token below and never depend on
    // the clock for uniqueness across app restarts.
    final seed = DateTime.now().microsecondsSinceEpoch;
    nextSessionId = seed;
    nextQueryId = seed;
  }

  final AISessionId sessionId;
  void Function()? onChanged;
  final String publicToken;
  final Map<SessionId, AIDBSession> sessions = {};
  final Map<int, SQLResultDetailModel> queries = {};
  final Map<int, _QueryJob> jobs = {};
  final Map<SessionId, String> sessionPublicIds = {};
  final Map<String, SessionId> publicSessionIds = {};
  final Map<int, String> queryPublicIds = {};
  final Map<String, int> publicQueryIds = {};
  int nextPublicSessionSeq = 1;
  int nextPublicQuerySeq = 1;
  late int nextSessionId;
  late int nextQueryId;
  bool disposed = false;

  void notify() => onChanged?.call();

  /// Keeps only the newest [kAIDBQueriesPerSessionLimit] query records for one
  /// database session so old results can be garbage collected. In-flight
  /// queries are never evicted.
  void trimQueriesForSession(SessionId dbSessionId) {
    final queryIds = <int>[
      for (final entry in queries.entries)
        if (entry.value.resultId.sessionId == dbSessionId) entry.key,
    ]..sort();
    var excess = queryIds.length - kAIDBQueriesPerSessionLimit;
    if (excess <= 0) return;
    for (final queryId in queryIds) {
      if (excess <= 0) break;
      final model = queries[queryId];
      if (model == null) continue;
      final finished =
          model.state == SQLExecuteState.done ||
          model.state == SQLExecuteState.error ||
          model.state == SQLExecuteState.cancel;
      if (!finished) continue;
      queries.remove(queryId);
      jobs.remove(queryId);
      final publicId = queryPublicIds.remove(queryId);
      if (publicId != null) publicQueryIds.remove(publicId);
      excess--;
    }
  }
}

class AIDBSessionsRepoImpl implements AIDBSessionsRepo {
  final Map<AISessionId, _SessionDbState> _states = {};

  _SessionDbState _stateFor(AISessionId sessionId) {
    return _states.putIfAbsent(sessionId, () => _SessionDbState(sessionId, null));
  }

  @override
  void ensureSession(AISessionId sessionId, {void Function()? onChanged}) {
    final state = _stateFor(sessionId);
    if (onChanged != null) state.onChanged = onChanged;
  }

  @override
  List<AIDBSessionModel> getDbSessions(AISessionId sessionId) {
    final state = _states[sessionId];
    if (state == null) return const [];
    return [for (final session in state.sessions.values) session.toModel()];
  }

  @override
  AIDBSessionModel? getDbSession(AISessionId sessionId, SessionId dbSessionId) {
    return _states[sessionId]?.sessions[dbSessionId]?.toModel();
  }

  AIDBSession _requireSession(_SessionDbState state, SessionId dbSessionId) {
    final session = state.sessions[dbSessionId];
    if (session == null) {
      throw AIDBException('session_not_found', 'Unknown database session: ${dbSessionId.value}');
    }
    return session;
  }

  void _onSessionChanged(AISessionId sessionId, SessionId dbSessionId) {
    final state = _states[sessionId];
    if (state == null || !state.sessions.containsKey(dbSessionId)) return;
    state.notify();
  }

  @override
  Future<AIDBSessionModel> openSession(
    AISessionId sessionId, {
    required InstanceModel instance,
    DatabaseRef? schema,
  }) async {
    final state = _stateFor(sessionId);
    if (state.disposed) {
      throw const AIDBException('session_disposed', 'AI session database state has been disposed.');
    }
    for (final existing in state.sessions.values) {
      if (existing.instanceId.value == instance.id.value && existing.schema == schema) {
        return existing.toModel();
      }
    }
    final session = AIDBSession(
      id: SessionId(value: state.nextSessionId++),
      instance: instance,
      schema: schema,
    );
    final publicId = 's_${state.publicToken}_${state.nextPublicSessionSeq++}';
    state.sessions[session.id] = session;
    state.sessionPublicIds[session.id] = publicId;
    state.publicSessionIds[publicId] = session.id;
    state.notify();
    try {
      await session.connect(onChanged: () => _onSessionChanged(sessionId, session.id));
      _onSessionChanged(sessionId, session.id);
      return session.toModel();
    } catch (error) {
      _onSessionChanged(sessionId, session.id);
      throw AIDBException('session_connect_failed', '$error');
    }
  }

  @override
  Future<void> reconnectSession(AISessionId sessionId, SessionId dbSessionId) async {
    final state = _stateFor(sessionId);
    final session = state.sessions[dbSessionId];
    if (session == null) {
      throw const AIDBException('session_not_found', 'Unknown database session.');
    }
    try {
      await session.connect(onChanged: () => _onSessionChanged(sessionId, session.id));
      _onSessionChanged(sessionId, session.id);
    } catch (error) {
      _onSessionChanged(sessionId, session.id);
      throw AIDBException('session_connect_failed', '$error');
    }
  }

  @override
  Future<void> closeSession(AISessionId sessionId, SessionId dbSessionId) async {
    final state = _stateFor(sessionId);
    final session = state.sessions[dbSessionId];
    if (session == null) {
      throw const AIDBException('session_not_found', 'Unknown database session.');
    }
    for (final job in state.jobs.values) {
      if (job.dbSessionId == dbSessionId) {
        _cancelRecord(state, job);
      }
    }
    await session.close();
    state.sessions.remove(dbSessionId);
    // Keep the public id mapping so historical query results still report
    // their original DB session id and closed ids are never reused.
    state.notify();
  }

  @override
  Future<AIDBSessionModel> setSessionSchema(
    AISessionId sessionId,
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
  String publicSessionId(AISessionId sessionId, SessionId dbSessionId) {
    final publicId = _states[sessionId]?.sessionPublicIds[dbSessionId];
    if (publicId == null) {
      throw AIDBException('session_not_found', 'Unknown database session.');
    }
    return publicId;
  }

  @override
  SessionId? resolvePublicSessionId(AISessionId sessionId, String publicSessionId) {
    return _states[sessionId]?.publicSessionIds[publicSessionId];
  }

  @override
  String publicQueryId(AISessionId sessionId, int queryId) {
    final publicId = _states[sessionId]?.queryPublicIds[queryId];
    if (publicId == null) {
      throw AIDBException('query_not_found', 'Unknown query.');
    }
    return publicId;
  }

  @override
  int? resolvePublicQueryId(AISessionId sessionId, String publicQueryId) {
    return _states[sessionId]?.publicQueryIds[publicQueryId];
  }

  @override
  SQLResultDetailModel runQuery(AISessionId sessionId, SessionId dbSessionId, String sql) {
    final state = _stateFor(sessionId);
    final session = _requireSession(state, dbSessionId);
    final trimmed = sql.trim();
    if (trimmed.isEmpty) {
      throw const AIDBException('sql_empty', 'SQL statement is empty.');
    }
    final queryValue = state.nextQueryId++;
    final model = SQLResultDetailModel(
      resultId: ResultId(sessionId: session.id, value: queryValue),
      state: SQLExecuteState.init,
      query: trimmed,
      canKill: session.isConnected && session.conn.supportsKillQuery,
    );
    final publicId = 'q_${state.publicToken}_${state.nextPublicQuerySeq++}';
    state.queries[queryValue] = model;
    state.queryPublicIds[queryValue] = publicId;
    state.publicQueryIds[publicId] = queryValue;
    state.trimQueriesForSession(session.id);
    final job = _QueryJob(queryValue, session.id);
    state.jobs[queryValue] = job;
    state.notify();
    unawaited(_executeQuery(state, session, job));
    return model;
  }

  Future<void> _executeQuery(
    _SessionDbState state,
    AIDBSession session,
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
        throw const AIDBException('cancelled', 'AI session database state has been disposed.');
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
      final canKill = currentSession.conn.supportsKillQuery;
      if (canKill != model.canKill) {
        model = model.copyWith(canKill: canKill);
        state.queries[job.queryId] = model;
        state.notify();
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
    } on AIDBException catch (error) {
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
      error: kAIQueryCancelledByUserMessage,
      errorCode: 'cancelled',
    );
    job.complete();
    state.notify();
  }

  SQLResultDetailModel _requireQuery(AISessionId sessionId, int queryId) {
    final query = _states[sessionId]?.queries[queryId];
    if (query == null) {
      throw AIDBException('query_not_found', 'Unknown query: $queryId');
    }
    return query;
  }

  @override
  SQLResultDetailModel queryOf(AISessionId sessionId, int queryId) => _requireQuery(sessionId, queryId);

  @override
  List<SQLResultDetailModel> listQueries(AISessionId sessionId, {SessionId? dbSessionId}) {
    final queries = _states[sessionId]?.queries.values ?? const <SQLResultDetailModel>[];
    if (dbSessionId == null) return queries.toList(growable: false);
    return [
      for (final query in queries)
        if (query.resultId.sessionId == dbSessionId) query,
    ];
  }

  @override
  Future<SQLResultDetailModel> waitQuery(
    AISessionId sessionId,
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
  BaseQueryResult? queryResult(AISessionId sessionId, int queryId) {
    final model = _requireQuery(sessionId, queryId);
    if (model.state == SQLExecuteState.error) {
      throw AIDBException(
        'query_failed',
        model.error ?? 'Query failed.',
        data: {'errorCode': model.errorCode},
      );
    }
    if (model.state == SQLExecuteState.cancel) {
      throw const AIDBException(
        'query_cancelled',
        kAIQueryCancelledByUserMessage,
        data: {'cancelledBy': 'user'},
      );
    }
    if (model.state != SQLExecuteState.done) {
      throw AIDBException('query_not_done', 'Query is not finished yet.', data: {'state': model.state.name});
    }
    return model.data;
  }

  @override
  void cancelQuery(AISessionId sessionId, int queryId) {
    _requireQuery(sessionId, queryId);
    final state = _stateFor(sessionId);
    final job = state.jobs[queryId];
    if (job != null) _cancelRecord(state, job);
  }

  @override
  void cancelQueries(AISessionId sessionId) {
    final state = _states[sessionId];
    if (state == null) return;
    for (final job in state.jobs.values.toList()) {
      _cancelRecord(state, job);
    }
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
  Future<void> disposeSession(AISessionId sessionId) async {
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
    state.sessionPublicIds.clear();
    state.publicSessionIds.clear();
    state.queryPublicIds.clear();
    state.publicQueryIds.clear();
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
AIDBSessionsRepo aiDBSessionsRepo(Ref ref) {
  final repo = AIDBSessionsRepoImpl();
  ref.onDispose(() {
    unawaited(repo.disposeAll());
  });
  return repo;
}
