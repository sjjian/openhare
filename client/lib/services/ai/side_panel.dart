import 'package:client/models/ai_session.dart';
import 'package:client/models/sessions.dart';
import 'package:client/services/ai/db_session.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'side_panel.g.dart';

/// 单个 AI 会话右侧栏的选中状态与视图模式。
@Riverpod(keepAlive: true)
class AISidePanelServices extends _$AISidePanelServices {
  int? _latestQueryId;

  @override
  AISidePanelModel build(AISessionId sessionId) {
    ref.listen(aIDBSessionsServiceProvider, (_, _) {
      sync(_dbSessionsOf(sessionId));
    });
    return _syncModel(
      AISidePanelModel(sessionId: sessionId),
      _dbSessionsOf(sessionId),
    );
  }

  AIDBSessionsModel _dbSessionsOf(AISessionId sessionId) {
    final service = ref.read(aIDBSessionsServiceProvider.notifier);
    return AIDBSessionsModel(
      dbSessions: service.dbSessionsOf(sessionId),
      queries: service.listQueries(sessionId),
    );
  }

  void selectDbSession(SessionId dbSessionId) {
    if (state.selectedDbSessionId == dbSessionId) return;
    final next = _syncModel(
      state.copyWith(
        selectedDbSessionId: dbSessionId,
        selectedQueryId: null,
      ),
      _dbSessionsOf(state.sessionId),
    );
    state = next;
  }

  void selectQuery(int queryId) {
    if (state.selectedQueryId == queryId) return;
    state = state.copyWith(selectedQueryId: queryId);
  }

  void setShowSqlCode(bool value) {
    if (state.showSqlCode == value) return;
    state = state.copyWith(showSqlCode: value);
  }

  /// 同步数据库会话/查询数据，返回当前选中的 db session 或 query 是否变化。
  bool sync(AIDBSessionsModel dbSessions) {
    final next = _syncModel(state, dbSessions);
    if (identical(next, state)) return false;
    state = next;
    return true;
  }

  AISidePanelModel _syncModel(
    AISidePanelModel current,
    AIDBSessionsModel dbSessions,
  ) {
    final liveDbSessionIds = <int>{
      for (final dbSession in dbSessions.dbSessions) dbSession.id.value,
    };

    var selectedDbSessionId = current.selectedDbSessionId;
    if (selectedDbSessionId == null || !liveDbSessionIds.contains(selectedDbSessionId.value)) {
      selectedDbSessionId = dbSessions.dbSessions.isEmpty ? null : dbSessions.dbSessions.first.id;
    }
    final selectedDbChanged = selectedDbSessionId != current.selectedDbSessionId;
    var selectedQueryId = selectedDbChanged ? null : current.selectedQueryId;

    if (selectedDbSessionId == null) {
      selectedQueryId = null;
      _latestQueryId = null;
    } else {
      final liveQueryIds = <int>{};
      int? latestQueryId;
      for (final query in dbSessions.queries) {
        if (query.resultId.sessionId != selectedDbSessionId) continue;
        final queryId = query.resultId.value;
        liveQueryIds.add(queryId);
        if (latestQueryId == null || queryId > latestQueryId) {
          latestQueryId = queryId;
        }
      }

      if (latestQueryId == null) {
        selectedQueryId = null;
        _latestQueryId = null;
      } else {
        final previousLatest = _latestQueryId;
        if (previousLatest != null && latestQueryId > previousLatest) {
          if (selectedQueryId == null || selectedQueryId == previousLatest) {
            selectedQueryId = latestQueryId;
          }
        }
        if (selectedQueryId == null || !liveQueryIds.contains(selectedQueryId)) {
          selectedQueryId = latestQueryId;
        }
        _latestQueryId = latestQueryId;
      }
    }

    if (selectedDbSessionId == current.selectedDbSessionId && selectedQueryId == current.selectedQueryId) {
      return current;
    }
    return current.copyWith(
      selectedDbSessionId: selectedDbSessionId,
      selectedQueryId: selectedQueryId,
    );
  }
}
