import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/repositories/ai/session.dart';
import 'package:client/services/ai/agent.dart';
import 'package:client/services/ai/ai_config.dart';
import 'package:client/services/ai/db_session.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'sessions.g.dart';

/// Owns AI session cache, list selection/order and per-session metadata updates.
///
/// Conversation execution lives in [AIAgentService]; bound runtime resources
/// live in [AIDBSessionsService].
@Riverpod(keepAlive: true)
class AISessionsService extends _$AISessionsService {
  final Map<AISessionId, AISessionModel> _sessions = {};
  final List<AISessionId> _sessionListIds = [];
  bool _sessionListLoaded = false;
  AISessionId? _selectedSessionId;

  @override
  AISessionsModel build() {
    _ensureSessionListLoaded();
    _ensureSelection();
    return _snapshot();
  }

  AISessionsModel _snapshot() {
    return AISessionsModel(
      sessions: getSessions(),
      selectedSessionId: _resolvedSelectedId,
    );
  }

  /// Rebuilds the exposed list model after in-memory session state changes.
  void publish() {
    state = _snapshot();
  }

  void _ensureSessionListLoaded() {
    if (_sessionListLoaded) return;
    _sessionListLoaded = true;
    final list = ref.read(aiSessionRepoProvider).getSessions();
    for (final session in list) {
      _sessions[session.id] = session;
      _sessionListIds.add(session.id);
    }
    final agentService = ref.read(aIAgentServiceProvider.notifier);
    for (final session in list) {
      agentService.createAgentForSession(session);
    }
  }

  AISessionId? get _resolvedSelectedId {
    final selected = _selectedSessionId;
    if (selected != null && _sessionListIds.contains(selected)) return selected;
    return _sessionListIds.isEmpty ? null : _sessionListIds.first;
  }

  AISessionId _ensureSelection() {
    _ensureSessionListLoaded();
    final selected = _selectedSessionId;
    if (selected != null && _sessionListIds.contains(selected)) return selected;
    if (_sessionListIds.isEmpty) {
      return _newSessionInternal();
    }
    _selectedSessionId = _sessionListIds.first;
    return _selectedSessionId!;
  }

  bool containsSession(AISessionId sessionId) => _sessions.containsKey(sessionId);

  AISessionModel? getSession(AISessionId sessionId) {
    final cached = _sessions[sessionId];
    if (cached != null) return cached;
    final loaded = ref.read(aiSessionRepoProvider).getSession(sessionId);
    if (loaded == null) return null;
    _sessions[sessionId] = loaded;
    ref.read(aIAgentServiceProvider.notifier).createAgentForSession(loaded);
    return loaded;
  }

  AISessionModel requireSession(AISessionId sessionId) {
    final session = getSession(sessionId);
    if (session == null) {
      throw StateError('AI session not found: ${sessionId.value}');
    }
    return session;
  }

  List<AISessionModel> getSessions() {
    _ensureSessionListLoaded();
    final sessions = <AISessionModel>[];
    for (final id in _sessionListIds) {
      final session = _sessions[id];
      if (session != null) sessions.add(session);
    }
    return sessions;
  }

  AISessionId _newSessionInternal() {
    final repo = ref.read(aiSessionRepoProvider);
    final session = repo.newSession();
    _sessions[session.id] = session;
    _sessionListIds.add(session.id);
    _selectedSessionId = session.id;
    ref.read(aIAgentServiceProvider.notifier).createAgentForSession(session);
    return session.id;
  }

  AISessionId newSession() {
    _ensureSessionListLoaded();
    final id = _newSessionInternal();
    publish();
    return id;
  }

  void selectSession(AISessionId sessionId) {
    _ensureSessionListLoaded();
    if (!_sessionListIds.contains(sessionId) || _selectedSessionId == sessionId) return;
    _selectedSessionId = sessionId;
    publish();
  }

  void selectByIndex(int index) {
    final sessions = state.sessions;
    if (index < 0 || index >= sessions.length) return;
    selectSession(sessions[index].id);
  }

  void reorderSessions(int oldIndex, int newIndex) {
    _ensureSessionListLoaded();
    if (oldIndex < newIndex) newIndex -= 1;
    if (oldIndex < 0 || oldIndex >= _sessionListIds.length) return;
    final id = _sessionListIds.removeAt(oldIndex);
    final target = newIndex.clamp(0, _sessionListIds.length);
    _sessionListIds.insert(target, id);
    ref.read(aiSessionRepoProvider).reorderSessions(_sessionListIds);
    publish();
  }

  void updateTitle(AISessionId sessionId, String title) {
    final session = requireSession(sessionId);
    final updated = session.copyWith(title: title.trim(), updatedAt: DateTime.now());
    _sessions[sessionId] = updated;
    ref
        .read(aiSessionRepoProvider)
        .updateTitle(
          sessionId,
          updated.title,
          updated.updatedAt,
        );
    publish();
  }

  void updateSessionProgress(AISessionId sessionId, AISessionProgressModel progress) {
    final session = requireSession(sessionId);
    final updated = session.copyWith(progress: progress, updatedAt: DateTime.now());
    _sessions[sessionId] = updated;
    ref
        .read(aiSessionRepoProvider)
        .updateProgress(
          sessionId,
          progress,
          updated.updatedAt,
        );
    publish();
  }

  void touchSession(AISessionId sessionId, {bool notifyChanges = true}) {
    final session = getSession(sessionId);
    if (session == null) return;
    final updated = session.copyWith(updatedAt: DateTime.now());
    _sessions[sessionId] = updated;
    ref.read(aiSessionRepoProvider).updateUpdatedAt(sessionId, updated.updatedAt);
    if (notifyChanges) publish();
  }

  Future<void> deleteSession(AISessionId sessionId) async {
    _ensureSessionListLoaded();
    await ref.read(aIAgentServiceProvider.notifier).deleteAgentForSession(sessionId);
    final repo = ref.read(aiSessionRepoProvider);
    _sessions.remove(sessionId);
    final sessionListIndex = _sessionListIds.indexOf(sessionId);
    if (sessionListIndex >= 0) {
      _sessionListIds.removeAt(sessionListIndex);
      if (_selectedSessionId == sessionId) {
        _selectedSessionId = _sessionListIds.isEmpty
            ? null
            : _sessionListIds[sessionListIndex.clamp(0, _sessionListIds.length - 1)];
      }
    }
    await repo.deleteSession(sessionId);
    if (_sessionListIds.isEmpty) {
      _newSessionInternal();
    }
    publish();
  }

  void updateSessionPermissions(
    AISessionId sessionId,
    AIPermissionPolicyModel permissions,
  ) {
    final session = requireSession(sessionId);
    final updated = session.copyWith(permissions: permissions, updatedAt: DateTime.now());
    _sessions[sessionId] = updated;
    ref
        .read(aiSessionRepoProvider)
        .updatePermissions(
          sessionId,
          permissions,
          updated.updatedAt,
        );
    publish();
  }

  void setPermission(
    AISessionId sessionId,
    AIPermissionTypeModel type,
    AIPermissionAction action,
    AIPermissionDecision decision,
  ) {
    final session = requireSession(sessionId);
    updateSessionPermissions(
      sessionId,
      withAIPermissionRule(
        session.permissions,
        AIPermissionRuleModel(
          permissionTypeId: type.id,
          action: action,
          decision: decision,
        ),
      ),
    );
  }

  void setToolPermission(
    AISessionId sessionId,
    AIPermissionAction action,
    AIPermissionDecision decision,
  ) {
    setPermission(sessionId, AIPermissionTypes.toolCall, action, decision);
  }

  void resetPermissions(AISessionId sessionId) {
    final session = requireSession(sessionId);
    updateSessionPermissions(
      sessionId,
      AIPermissionPolicyModel(
        rules: [
          for (final rule in session.permissions.rules)
            if (rule.permissionTypeId != AIPermissionTypes.toolCall.id) rule,
        ],
      ),
    );
  }
}

/// Snapshot for the AI session detail page (selected session).
@riverpod
AISessionDetailModel? aISessionDetail(Ref ref) {
  final list = ref.watch(aISessionsServiceProvider);
  final sessionId = list.selectedSessionId;
  if (sessionId == null) return null;
  final session = ref.read(aISessionsServiceProvider.notifier).getSession(sessionId);
  if (session == null) return null;
  ref.watch(aIAgentServiceProvider);
  ref.watch(aIDBSessionsServiceProvider);
  final dbSessions = ref.read(aIDBSessionsServiceProvider.notifier);
  dbSessions.ensureSession(sessionId);
  return AISessionDetailModel(
    session: session,
    agent: ref.read(aIAgentServiceProvider.notifier).getAgent(sessionId),
    dbSessions: AIDBSessionsModel(
      dbSessions: dbSessions.dbSessionsOf(sessionId),
      queries: dbSessions.listQueries(sessionId),
    ),
    llmAgents: ref.watch(lLMAgentServiceProvider),
  );
}
