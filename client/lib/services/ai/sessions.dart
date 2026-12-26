import 'dart:async';
import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_chat.dart';
import 'package:client/models/ai_chat_permission.dart';
import 'package:client/models/ai_chat_tools.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/repositories/ai/ai_config.dart';
import 'package:client/repositories/ai/agent.dart';
import 'package:client/repositories/ai/session.dart';
import 'package:client/services/ai/ai_config.dart';
import 'package:client/services/ai/db_session.dart';
import 'package:client/services/instances/instances.dart';
import 'package:client/services/ai/prompt.dart';
import 'package:client/repositories/ai/permission.dart';
import 'package:client/repositories/ai/sandbox_api.dart';
import 'package:client/repositories/ai/tool_api.dart';
import 'package:client/services/ai/tools.dart';
import 'package:client/services/ai/widget.dart';
import 'package:js_sandbox/js_sandbox.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'sessions.g.dart';

/// Owns AI chat session cache, list selection/order, transcript persistence and
/// per-session metadata updates.
///
/// Conversation execution lives in `AIChatSessionService`.
@Riverpod(keepAlive: true)
class AIChatSessionsService extends _$AIChatSessionsService {
  final Map<AIChatSessionId, AIChatSessionModel> _sessions = {};
  final Map<AIChatSessionId, List<AgentMessage>> _savedMessages = {};
  final Set<Future<void>> _pendingSaves = {};
  final List<AIChatSessionId> _sessionListIds = [];
  bool _sessionListLoaded = false;
  AIChatSessionId? _selectedSessionId;

  @override
  AIChatSessionsModel build() {
    _ensureSessionListLoaded();
    _ensureSelection();
    return _snapshot();
  }

  AIChatSessionsModel _snapshot() {
    return AIChatSessionsModel(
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
    final list = ref.read(aiChatSessionRepoProvider).getSessions();
    for (final session in list) {
      _sessions[session.id] = session;
      _savedMessages[session.id] = List<AgentMessage>.of(session.messages);
      _sessionListIds.add(session.id);
    }
  }

  AIChatSessionId? get _resolvedSelectedId {
    final selected = _selectedSessionId;
    if (selected != null && _sessionListIds.contains(selected)) return selected;
    return _sessionListIds.isEmpty ? null : _sessionListIds.first;
  }

  AIChatSessionId _ensureSelection() {
    _ensureSessionListLoaded();
    final selected = _selectedSessionId;
    if (selected != null && _sessionListIds.contains(selected)) return selected;
    if (_sessionListIds.isEmpty) {
      return _newSessionInternal();
    }
    _selectedSessionId = _sessionListIds.first;
    return _selectedSessionId!;
  }

  bool containsSession(AIChatSessionId sessionId) => _sessions.containsKey(sessionId);

  AIChatSessionModel? getSession(AIChatSessionId sessionId) {
    final cached = _sessions[sessionId];
    if (cached != null) return cached;
    final loaded = ref.read(aiChatSessionRepoProvider).getSession(sessionId);
    if (loaded == null) return null;
    _sessions[sessionId] = loaded;
    _savedMessages[sessionId] = List<AgentMessage>.of(loaded.messages);
    return loaded;
  }

  AIChatSessionModel requireSession(AIChatSessionId sessionId) {
    final session = getSession(sessionId);
    if (session == null) {
      throw StateError('AI chat session not found: ${sessionId.value}');
    }
    return session;
  }

  void putSession(AIChatSessionModel session, {bool notifyChanges = true}) {
    _sessions[session.id] = session;
    if (notifyChanges) publish();
  }

  void updateSession(
    AIChatSessionId sessionId,
    AIChatSessionModel Function(AIChatSessionModel current) update, {
    bool notifyChanges = true,
  }) {
    final current = requireSession(sessionId);
    final updated = update(current);
    _sessions[sessionId] = updated;
    if (notifyChanges) publish();
  }

  Future<void> saveNow(AIChatSessionId sessionId) {
    final future = _saveNow(sessionId);
    _pendingSaves.add(future);
    unawaited(future.whenComplete(() => _pendingSaves.remove(future)));
    return future;
  }

  Future<void> _saveNow(AIChatSessionId sessionId) async {
    final session = _sessions[sessionId] ?? getSession(sessionId);
    if (session == null) return;
    final updated = session.copyWith(updatedAt: DateTime.now());
    _sessions[sessionId] = updated;
    final repo = ref.read(aiChatSessionRepoProvider);
    repo.updateSessionUpdatedAt(updated.id, updated.updatedAt);
    await _appendNewMessages(repo, updated.id, updated.messages);
  }

  int _commonPrefix<T>(List<T> oldList, List<T> newList) {
    var prefix = 0;
    while (prefix < oldList.length && prefix < newList.length && oldList[prefix] == newList[prefix]) {
      prefix++;
    }
    return prefix;
  }

  Future<void> _appendNewMessages(
    AIChatSessionRepo repo,
    AIChatSessionId sessionId,
    List<AgentMessage> next,
  ) async {
    final old = _savedMessages[sessionId] ?? const <AgentMessage>[];
    final prefix = _commonPrefix(old, next);
    if (prefix != old.length) {
      debugPrint('AI chat transcript is append-only; ignoring non-append write.');
      return;
    }
    final pending = <Future<void>>[
      for (var i = prefix; i < next.length; i++) repo.appendMessage(sessionId, next[i]),
    ];
    _savedMessages[sessionId] = List<AgentMessage>.of(next);
    if (pending.isNotEmpty) await Future.wait(pending);
  }

  Future<void> flushAll() async {
    for (final sessionId in _sessions.keys.toList()) {
      await saveNow(sessionId);
    }
    while (_pendingSaves.isNotEmpty) {
      await Future.wait(_pendingSaves.toList());
    }
  }

  List<AIChatSessionModel> getSessions() {
    _ensureSessionListLoaded();
    final sessions = <AIChatSessionModel>[];
    for (final id in _sessionListIds) {
      final session = _sessions[id];
      if (session != null) sessions.add(session);
    }
    return sessions;
  }

  AIChatSessionId _newSessionInternal() {
    final repo = ref.read(aiChatSessionRepoProvider);
    final session = repo.newSession();
    _sessions[session.id] = session;
    _savedMessages[session.id] = List<AgentMessage>.of(session.messages);
    _sessionListIds.add(session.id);
    _selectedSessionId = session.id;
    return session.id;
  }

  AIChatSessionId newSession() {
    _ensureSessionListLoaded();
    final id = _newSessionInternal();
    publish();
    return id;
  }

  void selectSession(AIChatSessionId sessionId) {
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
    ref.read(aiChatSessionRepoProvider).reorderSessions(_sessionListIds);
    publish();
  }

  void updateSessionTitle(AIChatSessionId sessionId, String title) {
    final session = requireSession(sessionId);
    final updated = session.copyWith(title: title.trim(), updatedAt: DateTime.now());
    _sessions[sessionId] = updated;
    ref
        .read(aiChatSessionRepoProvider)
        .updateSessionTitle(
          sessionId,
          updated.title,
          updated.updatedAt,
        );
    publish();
  }

  void updateSessionProgress(AIChatSessionId sessionId, AIChatSessionProgressModel progress) {
    final session = requireSession(sessionId);
    final updated = session.copyWith(progress: progress, updatedAt: DateTime.now());
    _sessions[sessionId] = updated;
    ref
        .read(aiChatSessionRepoProvider)
        .updateSessionProgress(
          sessionId,
          progress,
          updated.updatedAt,
        );
    publish();
  }

  Future<void> deleteSession(AIChatSessionId sessionId) async {
    _ensureSessionListLoaded();
    final repo = ref.read(aiChatSessionRepoProvider);
    _sessions.remove(sessionId);
    _savedMessages.remove(sessionId);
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
    publish();
  }

  void updateSessionPermissions(
    AIChatSessionId sessionId,
    AIChatPermissionPolicyModel permissions,
  ) {
    final session = requireSession(sessionId);
    final updated = session.copyWith(permissions: permissions, updatedAt: DateTime.now());
    _sessions[sessionId] = updated;
    ref
        .read(aiChatSessionRepoProvider)
        .updateSessionPermissions(
          sessionId,
          permissions,
          updated.updatedAt,
        );
    publish();
  }

  void setPermission(
    AIChatSessionId sessionId,
    AIChatPermissionTypeModel type,
    AIChatPermissionAction action,
    AIChatPermissionDecision decision,
  ) {
    final session = requireSession(sessionId);
    updateSessionPermissions(
      sessionId,
      withPermissionRule(
        session.permissions,
        AIChatPermissionRuleModel(
          permissionTypeId: type.id,
          action: action,
          decision: decision,
        ),
      ),
    );
  }
}

/// One-shot snapshot for the AI Chat detail page (selected session).
@riverpod
AIChatSessionDetailModel? aIChatSessionDetail(Ref ref) {
  final list = ref.watch(aIChatSessionsServiceProvider);
  final sessionId = list.selectedSessionId;
  if (sessionId == null) return null;
  ref.watch(aIChatDbSessionServiceProvider);
  final sessions = ref.read(aIChatSessionsServiceProvider.notifier);
  final session = sessions.getSession(sessionId);
  if (session == null) return null;
  ref.watch(aIChatSessionServiceProvider);
  final dbSessions = ref.read(aIChatDbSessionServiceProvider.notifier);
  return AIChatSessionDetailModel(
    session: session,
    llmAgents: ref.watch(lLMAgentServiceProvider),
    dbSessions: dbSessions.dbSessionsOf(sessionId),
    queries: dbSessions.listQueries(sessionId),
    interaction: ref.read(aiChatAgentRepoProvider).interactionOf(sessionId),
  );
}

/// Runs AI conversations: AgentLoop lifecycle, questions/compaction
/// and tool orchestration. Agent run resources live in [AIChatAgentRepo];
/// session metadata/transcript/scripts live in [AIChatSessionsService];
/// database sessions live in [AIChatDbSessionService].
@Riverpod(keepAlive: true)
class AIChatSessionService extends _$AIChatSessionService {
  @override
  int build() {
    return 0;
  }

  AIChatSessionsService get _sessions => ref.read(aIChatSessionsServiceProvider.notifier);

  AIChatDbSessionService get _dbSessions => ref.read(aIChatDbSessionServiceProvider.notifier);

  AIChatSandboxApiRepo get _sandboxApi => ref.read(aiChatSandboxApiRepoProvider);

  AIChatAgentRepo get _agentRepo => ref.read(aiChatAgentRepoProvider);

  void _notifyInteraction() {
    state++;
  }

  void clearError(AIChatSessionId sessionId) {
    _sessions.updateSession(sessionId, (session) => session.copyWith(error: null));
  }

  void _setError(AIChatSessionId sessionId, AIChatSessionErrorModel error) {
    _sessions.updateSession(sessionId, (session) => session.copyWith(error: error));
  }

  AIChatSessionErrorModel _errorFromTurnError(String message) {
    return switch (message) {
      'max_turns' => const AIChatSessionErrorModel(code: AIChatSessionErrorCodes.maxTurns),
      'The message was empty.' => const AIChatSessionErrorModel(code: AIChatSessionErrorCodes.emptyMessage),
      _ => AIChatSessionErrorModel(code: AIChatSessionErrorCodes.unexpected, detail: message),
    };
  }

  void _syncMessages(
    AIChatSessionId sessionId,
    List<AgentMessage> messages, {
    bool notifyChanges = true,
  }) {
    final session = _sessions.getSession(sessionId);
    if (session == null) return;
    _sessions.putSession(
      session.copyWith(messages: List<AgentMessage>.of(messages)),
      notifyChanges: notifyChanges,
    );
  }

  void _onLoopUpdate(AIChatSessionId sessionId, List<AgentMessage> messages) {
    final session = _sessions.getSession(sessionId);
    if (session == null) return;
    _syncMessages(sessionId, messages);
    unawaited(_sessions.saveNow(sessionId));
  }

  void _onUsage(AIChatSessionId sessionId, LlmUsage usage, int contextWindow) {
    final session = _sessions.getSession(sessionId);
    if (session == null) return;
    final progress = session.progress.copyWith(
      contextTokens: usage.promptTokens,
      contextTokenLimit: contextWindow > 0 ? contextWindow : 128000,
      totalTokens: session.progress.totalTokens + usage.totalTokens,
    );
    _sessions.updateSessionProgress(sessionId, progress);
  }

  void _onCompact(AIChatSessionId sessionId, List<AgentMessage> messages) {
    _syncMessages(sessionId, messages, notifyChanges: false);
    _sessions.publish();
    unawaited(_sessions.saveNow(sessionId));
  }

  Future<bool> _askApproval(AIChatSessionId sessionId, AIChatSessionApprovalRequestModel request) {
    return _agentRepo.askApproval(
      sessionId,
      request,
      onApprovalChanged: (_) => _notifyInteraction(),
    );
  }

  void resolveApproval(AIChatSessionId sessionId, bool approved, {String? requestId}) {
    _agentRepo.resolveApproval(sessionId, approved, requestId: requestId);
  }

  Future<AskToolOutputModel> _askQuestion(AIChatSessionId sessionId) {
    return _agentRepo.askQuestion(sessionId);
  }

  void resolveQuestion(AIChatSessionId sessionId, AskToolOutputModel answer) {
    _agentRepo.resolveQuestion(sessionId, answer);
  }

  void resolveCompact(AIChatSessionId sessionId, bool allowed) {
    _agentRepo.resolveCompact(sessionId, allowed);
  }

  AgentTool _buildRunScriptTool(AIChatSessionId sessionId) {
    return buildRunScriptTool(
      apiDocumentation: _sandboxApi.documentation(),
      runScript: (source) => _runScript(sessionId, source),
    );
  }

  Future<ScriptRunResult> _runScript(AIChatSessionId sessionId, String source) async {
    final latestSession = _sessions.getSession(sessionId);
    if (latestSession == null) {
      return const ScriptRunResult.failed('AI chat session not found.', errorCode: 'session_not_found');
    }
    return _agentRepo.runScript(sessionId: sessionId, source: source);
  }

  List<AgentTool> _buildSandboxTools(
    AIChatSessionId sessionId,
    AIChatPermissionPolicyModel permissions,
  ) {
    final toolRepo = ref.read(aiChatToolRepoProvider);
    final permissionRepo = ref.read(aiChatPermissionRepoProvider);
    return [
      for (final descriptor in toolRepo.tools)
        buildSandboxTool(
          descriptor: descriptor,
          permissionCheck: descriptor.resolvePermissionAction == null
              ? null
              : (params) {
                  final action = descriptor.resolvePermissionAction!(sessionId, params);
                  if (action == null) return Future<void>.value();
                  return permissionRepo.authorizeTool(
                    sessionId: sessionId,
                    toolName: descriptor.name,
                    action: action,
                    permissions: permissions,
                    params: params,
                    requestApproval: (request) => _askApproval(sessionId, request),
                  );
                },
          invoke: (name, params) => toolRepo.invoke(sessionId: sessionId, name: name, params: params),
        ),
    ];
  }

  AgentTool _buildShowWidgetTool() {
    return buildShowWidgetTool(
      normalizeInput: parseAndNormalizeWidgetInput,
    );
  }

  Future<void> sendWidgetAction(
    AIChatSessionId sessionId,
    String widgetId,
    Map<String, Object?> action,
  ) async {
    final sessionModel = _sessions.getSession(sessionId);
    if (sessionModel == null) return;
    final agent = ref.read(lLMAgentRepoProvider).getLastUsedLLMAgent();
    if (agent == null) {
      _setError(sessionId, const AIChatSessionErrorModel(code: AIChatSessionErrorCodes.noModel));
      return;
    }
    final payload = jsonEncode({
      'widgetId': widgetId,
      'action': action,
    });
    final rawName = '${action['name'] ?? ''}'.trim();
    final label = rawName.isEmpty ? widgetId : rawName;
    await chat(
      sessionId,
      agent.id,
      message: AgentMessage.user(text: 'Action: $label'),
      modelText: payload,
    );
  }

  /// 进行 AI 对话：流式增量更新 conversation，完成后落盘。
  Future<void> chat(
    AIChatSessionId sessionId,
    LLMAgentId agentId, {
    required AgentMessage message,
    String? modelText,
    List<String>? mentionedInstanceNames,
  }) async {
    _sessions.requireSession(sessionId);
    await _runChat(
      sessionId,
      agentId,
      message: message,
      modelText: modelText,
      mentionedInstanceNames: mentionedInstanceNames,
    );
  }

  Future<void> _runChat(
    AIChatSessionId sessionId,
    LLMAgentId agentId, {
    required AgentMessage message,
    String? modelText,
    List<String>? mentionedInstanceNames,
  }) async {
    _dbSessions.ensureSession(sessionId);

    final agentRepo = ref.read(lLMAgentRepoProvider);
    final agent = agentRepo.getLLMAgentById(agentId) ?? agentRepo.getLastUsedLLMAgent();
    if (agent == null) {
      _setError(sessionId, const AIChatSessionErrorModel(code: AIChatSessionErrorCodes.noModel));
      return;
    }

    if (message is! AgentUserMessage) {
      throw ArgumentError('chat requires a user message');
    }
    final sendImages = message.images;
    final conversationHasImages = _sessions.requireSession(sessionId).messages.any((message) => message.hasImages);
    if ((sendImages.isNotEmpty || conversationHasImages) && !agent.setting.vision) {
      _setError(sessionId, const AIChatSessionErrorModel(code: AIChatSessionErrorCodes.visionUnsupported));
      return;
    }

    final mentionLines = <String>[];
    if (mentionedInstanceNames != null && mentionedInstanceNames.isNotEmpty) {
      final instances = ref.read(instancesServicesProvider.notifier);
      for (final name in mentionedInstanceNames) {
        final instance = instances.getInstanceByName(name);
        if (instance == null) continue;
        try {
          final dbSession = await _dbSessions.openSession(sessionId, instanceId: instance.id);
          mentionLines.add(
            '- session_id=${dbSession.id.value} (database session), instance=${instance.name} '
            '(instance_id=${instance.id.value}), db_type=${dbSession.dbType.name}, ${instance.desc}',
          );
        } catch (_) {
          mentionLines.add(
            '- instance=${instance.name} (instance_id=${instance.id.value}), db_type=${instance.dbType.name}, ${instance.desc}',
          );
        }
      }
    }

    final latestSession = _sessions.requireSession(sessionId);
    final provider = createLLMProvider(agent.setting);
    final tools = <AgentTool>[
      _buildRunScriptTool(sessionId),
      _buildShowWidgetTool(),
      buildAskTool(askQuestion: (_) => _askQuestion(sessionId)),
      ..._buildSandboxTools(sessionId, latestSession.permissions),
    ];
    final effectiveSystemPrompt = buildAIChatPrompt(ref, latestSession);
    final contextWindow = agent.setting.contextWindow > 0 ? agent.setting.contextWindow : 128000;
    final combinedRef = mentionLines.isEmpty ? '' : 'Referenced database instances:\n${mentionLines.join('\n')}';
    final effectiveModelText =
        modelText ??
        (message.text.trim().isNotEmpty && combinedRef.isNotEmpty ? '${message.text}\n\nref:\n$combinedRef' : null);
    AIChatAgentRunResultModel? result;
    try {
      result = await _agentRepo.runSession(
        sessionId,
        AIChatAgentRunConfig(
          provider: provider,
          tools: tools,
          messages: latestSession.messages,
          userText: message.text,
          images: sendImages,
          modelText: effectiveModelText,
          systemPrompt: effectiveSystemPrompt,
          contextWindowTokens: contextWindow,
          maxTurns: 50,
          initialPromptTokens: latestSession.progress.contextTokens > 0 ? latestSession.progress.contextTokens : null,
          onStarted: () {
            final current = _sessions.requireSession(sessionId);
            _sessions.putSession(current.copyWith(updatedAt: DateTime.now(), error: null));
            if (current.title.trim().isEmpty && message.text.trim().isNotEmpty) {
              _sessions.updateSessionTitle(sessionId, _titleFromMessage(message.text));
            }
            _notifyInteraction();
          },
          onUpdate: (messages) => _onLoopUpdate(sessionId, messages),
          onUsage: (usage) => _onUsage(sessionId, usage, contextWindow),
          onCompact: (messages) => _onCompact(sessionId, messages),
          onCompactPromptChanged: (_) => _notifyInteraction(),
        ),
      );
      if (result == null) return;
      if (result.error != null) {
        _setError(sessionId, _errorFromTurnError(result.error!));
      }
    } catch (error) {
      _setError(sessionId, AIChatSessionErrorModel(code: AIChatSessionErrorCodes.unexpected, detail: '$error'));
    } finally {
      provider.dispose();
      if (result != null && _sessions.getSession(sessionId) != null) {
        final latest = _sessions.requireSession(sessionId);
        _sessions.putSession(
          latest.copyWith(
            messages: List<AgentMessage>.of(result.messages),
            updatedAt: DateTime.now(),
          ),
          notifyChanges: false,
        );
        await _sessions.saveNow(sessionId);
        _sessions.publish();
        _notifyInteraction();
      }
    }
  }

  /// 用户主动取消当前 chat
  void cancelChat(AIChatSessionId sessionId) {
    _agentRepo.cancelSession(sessionId);
    _notifyInteraction();
  }

  Future<void> _deleteSession(AIChatSessionId sessionId) async {
    await _agentRepo.disposeSession(sessionId);
    await _dbSessions.disposeSession(sessionId);
    await _sessions.deleteSession(sessionId);
    _notifyInteraction();
  }

  Future<void> deleteSession(AIChatSessionId sessionId) async {
    await _deleteSession(sessionId);
    if (_sessions.getSessions().isEmpty) {
      _sessions.newSession();
    }
  }

  /// 应用退出前：取消运行中的对话、释放 db session/沙盒并落盘。
  Future<void> shutdown() async {
    await _agentRepo.disposeAll();
    await _dbSessions.disposeAll();
    await _sessions.flushAll();
  }

  String _titleFromMessage(String message) {
    final firstLine = message.trim().split('\n').first.trim();
    if (firstLine.isEmpty) return '';
    if (firstLine.length <= 40) return firstLine;
    return '${firstLine.substring(0, 39)}…';
  }
}
