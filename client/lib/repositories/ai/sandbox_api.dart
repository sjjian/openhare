import 'package:client/models/ai_chat.dart';
import 'package:client/repositories/ai/db_session.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'sandbox_api.g.dart';

/// Repository exposing the only host call available inside run_script:
/// fetching a completed query result table into in-memory JS.
class SandboxApiRepoImpl implements AIChatSandboxApiRepo {
  SandboxApiRepoImpl(this._dbSessions);

  final AIChatDbSessionsRepo _dbSessions;

  @override
  Future<Map<String, Object?>> getQueryResult({
    required AIChatSessionId sessionId,
    required int queryId,
  }) async {
    final result = _dbSessions.queryResult(sessionId, queryId);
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

  @override
  String documentation() {
    return 'getQueryResult(queryId) — Load the rows and columns of a completed query as an in-memory table.';
  }
}

@Riverpod(keepAlive: true)
AIChatSandboxApiRepo aiChatSandboxApiRepo(Ref ref) {
  return SandboxApiRepoImpl(ref.watch(aiChatDbSessionsRepoProvider));
}
