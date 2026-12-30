import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_agent.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/models/ai_tools.dart';
import 'package:client/repositories/ai/agent.dart';
import 'package:client/repositories/ai/permission.dart';
import 'package:client/services/ai/ai_config.dart';
import 'package:client/services/ai/db_session.dart';
import 'package:client/services/ai/prompt.dart';
import 'package:client/services/ai/sessions.dart';
import 'package:client/services/ai/tools.dart';
import 'package:client/services/instances/instances.dart';
import 'package:client/widgets/mention_text.dart';
import 'package:js_sandbox/js_sandbox.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'agent.g.dart';

class _PendingApproval {
  _PendingApproval(this.request);

  final AIAgentApprovalModel request;
  final Completer<bool> completer = Completer<bool>();
}

/// Runs AI conversations: AgentLoop lifecycle, questions/compaction, tool
/// routing and orchestration. Agent run state lives in [AIAgentRepo]; session
/// metadata lives in [AISessionsService]; database sessions live in
/// [AIDBSessionsService].
@Riverpod(keepAlive: true)
class AIAgentService extends _$AIAgentService {
  final Map<AISessionId, AIAgentErrorModel> _errors = {};
  final Map<AISessionId, int> _contextTokens = {};
  final Set<AISessionId> _agentSessions = {};
  final AISandboxRuntime _sandbox = AISandboxRuntime();
  final Map<AISessionId, Completer<AskToolOutputModel>> _questionCompleters = {};
  final Map<AISessionId, AskQuestionModel> _pendingQuestions = {};
  final Map<AISessionId, Queue<_PendingApproval>> _approvals = {};
  final Map<AISessionId, Completer<bool>> _compactCompleters = {};

  @override
  int build() {
    return 0;
  }

  AISessionsService get _sessions => ref.read(aISessionsServiceProvider.notifier);

  AIDBSessionsService get _dbSessions => ref.read(aIDBSessionsServiceProvider.notifier);

  InstancesServices get _instances => ref.read(instancesServicesProvider.notifier);

  AIAgentRepo get _agentRepo => ref.read(aiAgentRepoProvider);

  List<AITool> get tools => kAITools;

  String get toolDocumentation => buildAIToolDocumentation(kAITools);

  void _notifyInteraction() {
    state++;
  }

  /// Full agent read model for one session, overlaying service-cached error
  /// and context usage on the repository runtime/transcript state.
  AIAgentModel getAgent(AISessionId sessionId) {
    final runtime = _agentRepo.getAgent(sessionId);
    return AIAgentModel(
      sessionId: runtime.sessionId,
      messages: runtime.messages,
      busy: runtime.busy,
      contextTokens: _contextTokens[sessionId] ?? 0,
      error: _errors[sessionId],
      hasPendingQuestion: _pendingQuestions.containsKey(sessionId),
      approval: _currentApproval(sessionId),
      compactPrompt: _compactCompleters.containsKey(sessionId),
    );
  }

  AskQuestionModel? pendingQuestion(AISessionId sessionId) => _pendingQuestions[sessionId];

  void clearError(AISessionId sessionId) {
    _errors.remove(sessionId);
    _notifyInteraction();
  }

  void _setError(AISessionId sessionId, AIAgentErrorModel error) {
    _errors[sessionId] = error;
    _notifyInteraction();
  }

  void _onUsage(AISessionId sessionId, LlmUsage usage) {
    if (_sessions.getSession(sessionId) == null) return;
    _contextTokens[sessionId] = usage.promptTokens;
    _notifyInteraction();
  }

  AIAgentApprovalModel? _currentApproval(AISessionId sessionId) {
    final queue = _approvals[sessionId];
    if (queue == null || queue.isEmpty) return null;
    return queue.first.request;
  }

  Future<bool> _askApproval(AISessionId sessionId, AIAgentApprovalModel request) async {
    final queue = _approvals.putIfAbsent(sessionId, () => Queue<_PendingApproval>());
    final pending = _PendingApproval(request);
    queue.add(pending);
    _notifyInteraction();
    try {
      return await pending.completer.future;
    } finally {
      queue.remove(pending);
      if (queue.isEmpty && identical(_approvals[sessionId], queue)) {
        _approvals.remove(sessionId);
      }
      _notifyInteraction();
    }
  }

  void resolveApproval(AISessionId sessionId, bool approved, {String? requestId}) {
    final queue = _approvals[sessionId];
    if (queue == null || queue.isEmpty) return;
    final first = queue.first;
    if (requestId != null && first.request.permission.id != requestId) return;
    if (!first.completer.isCompleted) first.completer.complete(approved);
  }

  Future<AskToolOutputModel> _askQuestion(AISessionId sessionId, AskQuestionModel question) async {
    final previous = _questionCompleters[sessionId];
    if (previous != null && !previous.isCompleted) {
      previous.complete(const AskToolOutputModel(status: ToolResultStatus.cancelled));
    }
    _pendingQuestions[sessionId] = question;
    final completer = Completer<AskToolOutputModel>();
    _questionCompleters[sessionId] = completer;
    _notifyInteraction();
    try {
      return await completer.future;
    } finally {
      if (identical(_questionCompleters[sessionId], completer)) {
        _questionCompleters.remove(sessionId);
      }
      if (identical(_pendingQuestions[sessionId], question)) {
        _pendingQuestions.remove(sessionId);
        _notifyInteraction();
      }
    }
  }

  void resolveQuestion(AISessionId sessionId, AskToolOutputModel answer) {
    final completer = _questionCompleters[sessionId];
    if (completer == null || completer.isCompleted) return;
    completer.complete(answer);
  }

  void cancelQuestion(AISessionId sessionId) {
    resolveQuestion(sessionId, const AskToolOutputModel(status: ToolResultStatus.cancelled));
  }

  void _cancelPendingQuestion(AISessionId sessionId) {
    final completer = _questionCompleters.remove(sessionId);
    _pendingQuestions.remove(sessionId);
    if (completer != null && !completer.isCompleted) {
      completer.complete(const AskToolOutputModel(status: ToolResultStatus.cancelled));
    }
  }

  Future<bool> _askCompact(AISessionId sessionId) async {
    final previous = _compactCompleters[sessionId];
    if (previous != null && !previous.isCompleted) previous.complete(false);
    final completer = Completer<bool>();
    _compactCompleters[sessionId] = completer;
    _notifyInteraction();
    try {
      return await completer.future;
    } finally {
      if (identical(_compactCompleters[sessionId], completer)) {
        _compactCompleters.remove(sessionId);
        _notifyInteraction();
      }
    }
  }

  void resolveCompact(AISessionId sessionId, bool allowed) {
    final completer = _compactCompleters[sessionId];
    if (completer != null && !completer.isCompleted) completer.complete(allowed);
  }

  void _settleInteractions(AISessionId sessionId) {
    _cancelPendingQuestion(sessionId);
    final approvals = _approvals.remove(sessionId);
    if (approvals != null) {
      for (final pending in approvals) {
        if (!pending.completer.isCompleted) pending.completer.complete(false);
      }
    }
    final compact = _compactCompleters.remove(sessionId);
    if (compact != null && !compact.isCompleted) compact.complete(false);
  }

  Future<ScriptRunResult> _runSessionScript(AISessionId sessionId, String source) async {
    final latestSession = _sessions.getSession(sessionId);
    if (latestSession == null) {
      return const ScriptRunResult.failed('AI session not found.', errorCode: 'session_not_found');
    }
    return runScript(sessionId, source);
  }

  /// Runs JavaScript in the agent sandbox for one session.
  Future<ScriptRunResult> runScript(AISessionId sessionId, String source) {
    return _sandbox.run(
      sessionId: sessionId,
      source: source,
      getQueryResult: (queryId) => _dbSessions.getQueryResult(sessionId, queryId),
    );
  }

  /// Creates the session-scoped agent runtime.
  void createAgentForSession(AISessionModel session) {
    _agentRepo.createAgent(
      session.id,
      systemPrompt: buildAISessionPrompt(toolsDocumentation: toolDocumentation),
      callbacks: AIAgentRunCallbacks(
        onUpdate: _notifyInteraction,
        onUsage: (usage) => _onUsage(session.id, usage),
        onCompact: _notifyInteraction,
        askCompact: () => _askCompact(session.id),
      ),
      initialPromptTokens: _contextTokens[session.id],
    );
    _agentSessions.add(session.id);
  }

  List<AgentTool> _buildAgentTools(AISessionId sessionId) {
    return [
      for (final tool in kAITools)
        buildAgentTool(
          tool: tool,
          execute: (call, params) => executeTool(
            name: call.name,
            params: params,
            toolCall: call,
            sessionId: sessionId,
            permissions: _sessions.requireSession(sessionId).permissions,
            requestApproval: (request) => _askApproval(sessionId, request),
            askQuestion: (question) => _askQuestion(sessionId, question),
            runScript: (source) => _runSessionScript(sessionId, source),
          ),
        ),
    ];
  }

  /// Validates and executes one registered business tool.
  Future<Object?> executeTool({
    required String name,
    required Map<String, Object?> params,
    required AISessionId sessionId,
    required AIPermissionPolicyModel permissions,
    LlmToolCall? toolCall,
    AIPermissionMode permissionMode = AIPermissionMode.interactive,
    AIToolApprovalHandler? requestApproval,
    AskQuestionHandler? askQuestion,
    Future<ScriptRunResult> Function(String source)? runScript,
  }) {
    return executeAITool(
      tools: kAITools,
      name: name,
      params: params,
      sessionId: sessionId,
      permissions: permissions,
      toolCall: toolCall,
      permissionMode: permissionMode,
      requestApproval: requestApproval,
      askQuestion: askQuestion,
      runScript: runScript,
      dbSessions: _dbSessions,
      instances: _instances,
      permissionRepo: ref.read(aiPermissionRepoProvider),
    );
  }

  Future<void> sendWidgetAction(
    AISessionId sessionId,
    String widgetId,
    Map<String, Object?> action,
  ) async {
    final sessionModel = _sessions.getSession(sessionId);
    if (sessionModel == null) return;
    final agent = ref.read(lLMAgentServiceProvider.notifier).getLastUsedAgent();
    if (agent == null) {
      _setError(sessionId, const AIAgentErrorModel(code: AIAgentErrorCodes.noModel));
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
      message: AgentUserMessage(text: 'Action: $label', modelText: payload),
    );
  }

  /// 进行 AI 对话：流式增量更新 conversation，完成后落盘。
  Future<void> chat(
    AISessionId sessionId,
    LLMAgentId agentId, {
    required AgentUserMessage message,
    List<String>? mentionedInstanceNames,
  }) async {
    _sessions.requireSession(sessionId);
    await _runChat(
      sessionId,
      agentId,
      message: message,
      mentionedInstanceNames: mentionedInstanceNames,
    );
  }

  Future<void> _runChat(
    AISessionId sessionId,
    LLMAgentId agentId, {
    required AgentUserMessage message,
    List<String>? mentionedInstanceNames,
  }) async {
    _dbSessions.ensureSession(sessionId);
    if (_agentRepo.getAgent(sessionId).busy) return;
    if (message.text.trim().isEmpty && message.images.isEmpty) {
      _setError(sessionId, const AIAgentErrorModel(code: AIAgentErrorCodes.emptyMessage));
      return;
    }

    final llmAgents = ref.read(lLMAgentServiceProvider.notifier);
    final agent = llmAgents.getAgent(agentId) ?? llmAgents.getLastUsedAgent();
    if (agent == null) {
      _setError(sessionId, const AIAgentErrorModel(code: AIAgentErrorCodes.noModel));
      return;
    }

    final sendImages = message.images;
    final conversationHasImages = _agentRepo
        .getAgent(sessionId)
        .messages
        .any(
          (message) => message.hasImages,
        );
    if ((sendImages.isNotEmpty || conversationHasImages) && !agent.setting.vision) {
      _setError(sessionId, const AIAgentErrorModel(code: AIAgentErrorCodes.visionUnsupported));
      return;
    }

    final mentionLines = mentionedInstanceNames == null || mentionedInstanceNames.isEmpty
        ? const <String>[]
        : await _dbSessions.describeMentionedInstances(sessionId, mentionedInstanceNames);

    final provider = createLLMProvider(agent.setting);
    final tools = _buildAgentTools(sessionId);
    final combinedRef = mentionLines.isEmpty ? '' : 'Referenced database instances:\n${mentionLines.join('\n')}';
    final effectiveModelText =
        message.modelText ??
        (message.text.trim().isNotEmpty && combinedRef.isNotEmpty ? '${message.text}\n\nref:\n$combinedRef' : null);
    final userMessage = AgentUserMessage(
      text: message.text,
      modelText: effectiveModelText == null || effectiveModelText == message.text ? null : effectiveModelText,
      images: sendImages,
    );
    _errors.remove(sessionId);
    _sessions.touchSession(sessionId);
    final currentSession = _sessions.requireSession(sessionId);
    if (currentSession.title.trim().isEmpty && message.text.trim().isNotEmpty) {
      _sessions.updateTitle(sessionId, aiSessionTitleFromMessage(message.text));
    }
    _notifyInteraction();
    AIAgentRunResultModel? result;
    try {
      result = await _agentRepo.run(sessionId, userMessage, tools: tools, provider: provider);
      if (result == null) return;
      if (result.error != null) {
        _setError(sessionId, result.error!);
      }
    } catch (error) {
      _setError(sessionId, AIAgentErrorModel(code: AIAgentErrorCodes.unexpected, detail: '$error'));
      _settleInteractions(sessionId);
    } finally {
      if (result != null) _settleInteractions(sessionId);
      provider.dispose();
      if (result != null && _sessions.getSession(sessionId) != null) {
        _sessions.touchSession(sessionId);
        _notifyInteraction();
      }
    }
  }

  /// 用户主动取消当前对话
  void cancelChat(AISessionId sessionId) {
    _settleInteractions(sessionId);
    _dbSessions.cancelQueries(sessionId);
    unawaited(_sandbox.cancelSession(sessionId));
    unawaited(_agentRepo.cancel(sessionId));
    _notifyInteraction();
  }

  /// Cancels active work and disposes sandbox/database resources for one
  /// session without deleting its agent runtime, transcript or metadata.
  Future<void> disposeSessionResources(AISessionId sessionId) async {
    _settleInteractions(sessionId);
    await Future.wait([
      _sandbox.cancelSession(sessionId),
      _agentRepo.cancel(sessionId),
    ]);
    await _sandbox.disposeSession(sessionId);
    await _dbSessions.disposeSession(sessionId);
    _errors.remove(sessionId);
    _notifyInteraction();
  }

  /// Releases all session-scoped agent runtime resources and transcript.
  ///
  /// Session metadata and list membership are owned by [AISessionsService],
  /// which calls this when a session is deleted.
  Future<void> deleteAgentForSession(AISessionId sessionId) async {
    _settleInteractions(sessionId);
    await Future.wait([
      _sandbox.cancelSession(sessionId),
      _agentRepo.deleteAgent(sessionId),
    ]);
    await _sandbox.disposeSession(sessionId);
    await _dbSessions.disposeSession(sessionId);
    _errors.remove(sessionId);
    _contextTokens.remove(sessionId);
    _agentSessions.remove(sessionId);
    _notifyInteraction();
  }

  /// 应用退出前：取消运行中的对话、释放 db session/沙盒并落盘。
  Future<void> shutdown() async {
    final interactionSessions = <AISessionId>{
      ..._questionCompleters.keys,
      ..._approvals.keys,
      ..._compactCompleters.keys,
    };
    for (final sessionId in interactionSessions) {
      _settleInteractions(sessionId);
    }
    final sessionIds = <AISessionId>{
      ..._agentSessions,
      ..._errors.keys,
      for (final session in _sessions.getSessions()) session.id,
    };
    await Future.wait([
      for (final sessionId in sessionIds) _sandbox.cancelSession(sessionId),
      for (final sessionId in sessionIds) _agentRepo.cancel(sessionId),
    ]);
    await _sandbox.disposeAll();
    await _dbSessions.disposeAll();
  }
}

/// Builds the initial title for an AI chat from the first user message.
///
/// Mentions are rendered as their labels via [MentionSegmentSerializer.plainText]
/// before truncating so the tab title never contains internal mention tokens.
String aiSessionTitleFromMessage(String message) {
  final withoutMentions = MentionSegmentSerializer.plainText(message);
  final normalized = withoutMentions.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
  final firstLine = normalized.split('\n').first.trim();
  if (firstLine.isEmpty) return '';
  if (firstLine.length <= 40) return firstLine;
  return '${firstLine.substring(0, 39)}…';
}

@riverpod
AskQuestionModel? aiPendingQuestion(Ref ref, AISessionId sessionId) {
  ref.watch(aIAgentServiceProvider);
  return ref.read(aIAgentServiceProvider.notifier).pendingQuestion(sessionId);
}
