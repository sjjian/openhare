import 'package:client/models/ai_chat.dart';
import 'package:client/models/instances.dart';
import 'package:client/models/sessions.dart';
import 'package:client/models/sql_result_detail.dart';
import 'package:client/repositories/ai/db_session.dart';
import 'package:client/services/instances/instances.dart';
import 'package:db_driver/db_driver.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'db_session.g.dart';

/// High-level AI chat database-session actions over [AIChatDbSessionsRepo].
@Riverpod(keepAlive: true)
class AIChatDbSessionService extends _$AIChatDbSessionService {
  AIChatDbSessionsRepo get _repo => ref.read(aiChatDbSessionsRepoProvider);

  @override
  int build() {
    return 0;
  }

  void _notify() {
    state++;
  }

  AIChatDbSessionsRepo _repoFor(AIChatSessionId sessionId) {
    final repo = _repo;
    repo.ensureSession(sessionId, onChanged: _notify);
    return repo;
  }

  /// Creates the per-session state if needed. Safe to call repeatedly.
  void ensureSession(AIChatSessionId sessionId) {
    _repoFor(sessionId);
  }

  List<AIChatDbSessionModel> dbSessionsOf(AIChatSessionId sessionId) => _repo.getDbSessions(sessionId);

  AIChatDbSessionModel? dbSessionOf(AIChatSessionId sessionId, SessionId dbSessionId) =>
      _repo.getDbSession(sessionId, dbSessionId);

  Future<AIChatDbSessionModel> openSession(
    AIChatSessionId sessionId, {
    required InstanceId instanceId,
    DatabaseRef? schema,
  }) async {
    final instance = ref.read(instancesServicesProvider.notifier).getInstanceById(instanceId);
    if (instance == null) {
      throw AIChatDbException('instance_not_found', 'Database instance not found: ${instanceId.value}');
    }
    final result = await _repoFor(sessionId).openSession(sessionId, instance: instance, schema: schema);
    _notify();
    return result;
  }

  Future<void> reconnectSession(AIChatSessionId sessionId, SessionId dbSessionId) async {
    await _repoFor(sessionId).reconnectSession(sessionId, dbSessionId);
    _notify();
  }

  Future<void> closeSession(AIChatSessionId sessionId, SessionId dbSessionId) async {
    await _repoFor(sessionId).closeSession(sessionId, dbSessionId);
    _notify();
  }

  Future<AIChatDbSessionModel> setSessionSchema(
    AIChatSessionId sessionId,
    SessionId dbSessionId,
    String schemaText,
  ) async {
    final result = await _repoFor(sessionId).setSessionSchema(sessionId, dbSessionId, schemaText);
    _notify();
    return result;
  }

  SQLResultDetailModel runQuery(AIChatSessionId sessionId, SessionId dbSessionId, String sql) {
    final result = _repoFor(sessionId).runQuery(sessionId, dbSessionId, sql);
    _notify();
    return result;
  }

  SQLResultDetailModel queryOf(AIChatSessionId sessionId, int queryId) => _repo.queryOf(sessionId, queryId);

  List<SQLResultDetailModel> listQueries(AIChatSessionId sessionId, {SessionId? dbSessionId}) {
    return _repo.listQueries(sessionId, dbSessionId: dbSessionId);
  }

  Future<SQLResultDetailModel> waitQuery(
    AIChatSessionId sessionId,
    int queryId, {
    int timeoutMs = 30000,
  }) async {
    final result = await _repoFor(sessionId).waitQuery(sessionId, queryId, timeoutMs: timeoutMs);
    _notify();
    return result;
  }

  BaseQueryResult? queryResult(AIChatSessionId sessionId, int queryId) => _repo.queryResult(sessionId, queryId);

  void cancelQuery(AIChatSessionId sessionId, int queryId) {
    _repoFor(sessionId).cancelQuery(sessionId, queryId);
    _notify();
  }

  Future<void> disposeSession(AIChatSessionId sessionId) async {
    await _repo.disposeSession(sessionId);
    _notify();
  }

  Future<void> disposeAll() async {
    await _repo.disposeAll();
    _notify();
  }
}
