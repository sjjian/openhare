import 'package:client/models/ai_session.dart';
import 'package:client/models/instances.dart';
import 'package:client/models/sessions.dart';
import 'package:client/models/sql_result_detail.dart';
import 'package:client/repositories/ai/db_session.dart';
import 'package:client/services/instances/instances.dart';
import 'package:db_driver/db_driver.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'db_session.g.dart';

/// High-level AI database-session actions over [AIDBSessionsRepo].
@Riverpod(keepAlive: true)
class AIDBSessionsService extends _$AIDBSessionsService {
  AIDBSessionsRepo get _repo => ref.read(aiDBSessionsRepoProvider);

  @override
  int build() {
    return 0;
  }

  void _notify() {
    state++;
  }

  AIDBSessionsRepo _repoFor(AISessionId sessionId) {
    final repo = _repo;
    repo.ensureSession(sessionId, onChanged: _notify);
    return repo;
  }

  /// Creates the per-session state if needed. Safe to call repeatedly.
  void ensureSession(AISessionId sessionId) {
    _repoFor(sessionId);
  }

  List<AIDBSessionModel> dbSessionsOf(AISessionId sessionId) => _repo.getDbSessions(sessionId);

  AIDBSessionModel? dbSessionOf(AISessionId sessionId, SessionId dbSessionId) =>
      _repo.getDbSession(sessionId, dbSessionId);

  /// Opaque AI-facing id for a database session; stable until that session is
  /// closed, unique per app-run state.
  String publicSessionId(AISessionId sessionId, SessionId dbSessionId) => _repo.publicSessionId(sessionId, dbSessionId);

  SessionId? resolveSessionId(AISessionId sessionId, String publicSessionId) =>
      _repo.resolvePublicSessionId(sessionId, publicSessionId);

  AIDBSessionModel? dbSessionByPublicId(AISessionId sessionId, String publicSessionId) {
    final resolved = resolveSessionId(sessionId, publicSessionId);
    return resolved == null ? null : dbSessionOf(sessionId, resolved);
  }

  String publicQueryId(AISessionId sessionId, int queryId) => _repo.publicQueryId(sessionId, queryId);

  int? resolveQueryId(AISessionId sessionId, String publicQueryId) =>
      _repo.resolvePublicQueryId(sessionId, publicQueryId);

  Future<AIDBSessionModel> openSession(
    AISessionId sessionId, {
    required InstanceId instanceId,
    DatabaseRef? schema,
  }) async {
    final instance = ref.read(instancesServicesProvider.notifier).getInstanceById(instanceId);
    if (instance == null) {
      throw AIDBException('instance_not_found', 'Database instance not found: ${instanceId.value}');
    }
    final result = await _repoFor(sessionId).openSession(sessionId, instance: instance, schema: schema);
    _notify();
    return result;
  }

  /// Opens each mentioned database instance as a database session and returns
  /// reference lines for the model. Opening failures fall back to instance
  /// metadata so the model can still ask for an explicit session.
  Future<List<String>> describeMentionedInstances(
    AISessionId sessionId,
    Iterable<String> names,
  ) async {
    final lines = <String>[];
    final instances = ref.read(instancesServicesProvider.notifier);
    for (final name in names) {
      final instance = instances.getInstanceByName(name);
      if (instance == null) continue;
      try {
        final dbSession = await openSession(sessionId, instanceId: instance.id);
        final publicId = publicSessionId(sessionId, dbSession.id);
        lines.add(
          '- session_id=$publicId (database session), instance=${instance.name} '
          '(instance_id=${instance.id.value}), db_type=${dbSession.dbType.name}, ${instance.desc}',
        );
      } catch (_) {
        lines.add(
          '- instance=${instance.name} (instance_id=${instance.id.value}), db_type=${instance.dbType.name}, ${instance.desc}',
        );
      }
    }
    return lines;
  }

  Future<void> reconnectSession(AISessionId sessionId, SessionId dbSessionId) async {
    await _repoFor(sessionId).reconnectSession(sessionId, dbSessionId);
    _notify();
  }

  Future<void> closeSession(AISessionId sessionId, SessionId dbSessionId) async {
    await _repoFor(sessionId).closeSession(sessionId, dbSessionId);
    _notify();
  }

  Future<AIDBSessionModel> setSessionSchema(
    AISessionId sessionId,
    SessionId dbSessionId,
    String schemaText,
  ) async {
    final result = await _repoFor(sessionId).setSessionSchema(sessionId, dbSessionId, schemaText);
    _notify();
    return result;
  }

  SQLResultDetailModel runQuery(AISessionId sessionId, SessionId dbSessionId, String sql) {
    final result = _repoFor(sessionId).runQuery(sessionId, dbSessionId, sql);
    _notify();
    return result;
  }

  SQLResultDetailModel queryOf(AISessionId sessionId, int queryId) => _repo.queryOf(sessionId, queryId);

  List<SQLResultDetailModel> listQueries(AISessionId sessionId, {SessionId? dbSessionId}) {
    return _repo.listQueries(sessionId, dbSessionId: dbSessionId);
  }

  Future<SQLResultDetailModel> waitQuery(
    AISessionId sessionId,
    int queryId, {
    int timeoutMs = 30000,
  }) async {
    final result = await _repoFor(sessionId).waitQuery(sessionId, queryId, timeoutMs: timeoutMs);
    _notify();
    return result;
  }

  BaseQueryResult? queryResult(AISessionId sessionId, int queryId) => _repo.queryResult(sessionId, queryId);

  /// Loads one query result as the JSON-serializable detail exposed to the
  /// run_script sandbox. This is also the query detail interface: it waits
  /// briefly for an in-flight query and returns metadata, columns and rows.
  Future<Map<String, Object?>> getQueryResult(AISessionId sessionId, String publicQueryId) async {
    final queryId = resolveQueryId(sessionId, publicQueryId);
    if (queryId == null) {
      throw AIDBException(
        'query_not_found',
        'Unknown query: $publicQueryId. Query ids are only valid for the current app run; call queries_list to get current ids.',
      );
    }
    var query = queryOf(sessionId, queryId);
    if (query.state == SQLExecuteState.init || query.state == SQLExecuteState.executing) {
      query = await waitQuery(sessionId, queryId, timeoutMs: 25000);
    }
    final result = queryResult(sessionId, queryId);
    return {
      'queryId': publicQueryId,
      'sessionId': publicSessionId(sessionId, query.resultId.sessionId),
      'state': query.state.name,
      'columns': [
        for (final column in result?.columns ?? const <BaseQueryColumn>[])
          {'name': column.name, 'type': column.dataType().name},
      ],
      'rows': [
        for (final row in result?.rows ?? const <QueryResultRow>[])
          [for (final value in row.values) value.getString() ?? ''],
      ],
      'rowCount': result?.rows.length ?? 0,
      if (result != null) 'affectedRows': result.affectedRows.toString(),
    };
  }

  void cancelQuery(AISessionId sessionId, int queryId) {
    _repoFor(sessionId).cancelQuery(sessionId, queryId);
    _notify();
  }

  void cancelQueries(AISessionId sessionId) {
    _repo.cancelQueries(sessionId);
    _notify();
  }

  Future<void> disposeSession(AISessionId sessionId) async {
    await _repo.disposeSession(sessionId);
    _notify();
  }

  Future<void> disposeAll() async {
    await _repo.disposeAll();
    _notify();
  }
}
