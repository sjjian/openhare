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
        lines.add(
          '- session_id=${dbSession.id.value} (database session), instance=${instance.name} '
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

  /// Loads a completed query result as the JSON-serializable table exposed to
  /// the run_script sandbox.
  Future<Map<String, Object?>> getQueryResult(AISessionId sessionId, int queryId) async {
    final result = queryResult(sessionId, queryId);
    if (result == null) {
      return {
        'columns': <Map<String, Object?>>[],
        'rows': <List<String>>[],
        'rowCount': 0,
      };
    }
    return {
      'columns': [
        for (final column in result.columns) {'name': column.name, 'type': column.dataType().name},
      ],
      'rows': [
        for (final row in result.rows) [for (final value in row.values) value.getString() ?? ''],
      ],
      'rowCount': result.rows.length,
    };
  }

  void cancelQuery(AISessionId sessionId, int queryId) {
    _repoFor(sessionId).cancelQuery(sessionId, queryId);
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
