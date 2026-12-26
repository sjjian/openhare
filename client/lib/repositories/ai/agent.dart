import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_chat.dart';
import 'package:client/models/ai_chat_permission.dart';
import 'package:client/models/ai_chat_tools.dart';
import 'package:client/repositories/ai/sandbox_api.dart';
import 'package:js_sandbox/js_sandbox.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'agent.g.dart';

class _PendingApproval {
  _PendingApproval(this.request);

  final AIChatSessionApprovalRequestModel request;
  final Completer<bool> completer = Completer<bool>();
}

typedef _ScriptCallHandler =
    Future<Object?> Function(
      String method,
      Map<String, Object?> params,
      ScriptCallControl control,
    );

class _CurrentScriptRun {
  _CurrentScriptRun(this.onCall);

  final _ScriptCallHandler onCall;
  bool cancelled = false;
}

class _SessionScriptRuntime {
  _SessionScriptRuntime(this.sessionId) {
    runner = ScriptRunner(
      openTransport: () => IsolateTransport(),
      onCall: _onCall,
      timeout: const Duration(seconds: 30),
    );
  }

  final AIChatSessionId sessionId;
  late final ScriptRunner runner;
  _CurrentScriptRun? current;

  Future<Object?> _onCall(
    String scope,
    String method,
    Map<String, Object?> params,
    ScriptCallControl control,
  ) async {
    final run = current;
    if (run == null || run.cancelled || control.isCancelled) {
      throw const ScriptCallException('cancelled', 'The script is no longer running.');
    }
    if (method == 'console/log') return null;
    return run.onCall(method, params, control);
  }

  Future<void> cancel() async {
    current?.cancelled = true;
    current = null;
    await runner.reset();
  }

  Future<void> dispose() async {
    current?.cancelled = true;
    current = null;
    await runner.dispose();
  }
}

class _SessionAgentState {
  _SessionAgentState(this.sessionId);

  final AIChatSessionId sessionId;
  _SessionScriptRuntime? script;
  void Function()? cancelLoop;
  bool starting = false;
  bool cancelRequested = false;
  bool compactPrompt = false;
  final Queue<_PendingApproval> approvals = Queue<_PendingApproval>();
  Completer<AskToolOutputModel>? questionCompleter;
  Completer<bool>? compactCompleter;
}

/// Owns per-session AgentLoop execution, sandbox script runtime and pending
/// question/compact interactions.
class AIChatAgentRepoImpl implements AIChatAgentRepo {
  AIChatAgentRepoImpl(this._sandboxApi);

  final AIChatSandboxApiRepo _sandboxApi;
  final Map<AIChatSessionId, _SessionAgentState> _sessions = {};

  _SessionAgentState _stateFor(AIChatSessionId sessionId) {
    return _sessions.putIfAbsent(sessionId, () => _SessionAgentState(sessionId));
  }

  @override
  Future<AIChatAgentRunResultModel?> runSession(
    AIChatSessionId sessionId,
    AIChatAgentRunConfig config,
  ) async {
    final state = _stateFor(sessionId);
    if (state.starting) return null;
    state.starting = true;
    state.cancelRequested = false;
    state.cancelLoop = null;
    try {
      config.onStarted?.call();
      final conversation = Conversation(config.messages);
      final loop = AgentLoop(
        provider: config.provider,
        tools: config.tools,
        conversation: conversation,
        systemPrompt: config.systemPrompt,
        askCompact: () => _askCompact(sessionId, config.onCompactPromptChanged),
        initialPromptTokens: config.initialPromptTokens,
        contextWindowTokens: config.contextWindowTokens,
        onUpdate: () => config.onUpdate?.call(List<AgentMessage>.unmodifiable(conversation.messages)),
        onUsage: (usage) => config.onUsage?.call(usage),
        onCompact: () => config.onCompact?.call(List<AgentMessage>.unmodifiable(conversation.messages)),
        maxTurns: config.maxTurns,
      );
      state.cancelLoop = loop.cancel;
      if (state.cancelRequested) loop.cancel();
      String? error;
      try {
        final turn = await loop.run(config.userText, images: config.images, modelText: config.modelText);
        error = turn.error;
      } catch (e) {
        error = '$e';
      }
      return AIChatAgentRunResultModel(
        messages: List<AgentMessage>.unmodifiable(conversation.messages),
        error: error,
      );
    } finally {
      state.cancelLoop = null;
      state.starting = false;
      _settleState(state);
    }
  }

  AIChatSessionApprovalRequestModel? _currentApproval(_SessionAgentState state) {
    if (state.approvals.isEmpty) return null;
    return state.approvals.first.request;
  }

  @override
  Future<bool> askApproval(
    AIChatSessionId sessionId,
    AIChatSessionApprovalRequestModel request, {
    required void Function(AIChatSessionApprovalRequestModel? current) onApprovalChanged,
  }) async {
    final state = _stateFor(sessionId);
    final pending = _PendingApproval(request);
    state.approvals.add(pending);
    onApprovalChanged(_currentApproval(state));
    try {
      return await pending.completer.future;
    } finally {
      state.approvals.remove(pending);
      onApprovalChanged(_currentApproval(state));
    }
  }

  @override
  void resolveApproval(AIChatSessionId sessionId, bool approved, {String? requestId}) {
    final state = _sessions[sessionId];
    if (state == null || state.approvals.isEmpty) return;
    final first = state.approvals.first;
    if (requestId != null && first.request.id != requestId) return;
    if (!first.completer.isCompleted) first.completer.complete(approved);
  }

  @override
  Future<AskToolOutputModel> askQuestion(AIChatSessionId sessionId) async {
    final state = _stateFor(sessionId);
    final completer = Completer<AskToolOutputModel>();
    state.questionCompleter = completer;
    try {
      return await completer.future;
    } finally {
      if (identical(state.questionCompleter, completer)) state.questionCompleter = null;
    }
  }

  @override
  void resolveQuestion(AIChatSessionId sessionId, AskToolOutputModel answer) {
    final completer = _sessions[sessionId]?.questionCompleter;
    if (completer == null || completer.isCompleted) return;
    completer.complete(answer);
  }

  @override
  void resolveCompact(AIChatSessionId sessionId, bool allowed) {
    final completer = _sessions[sessionId]?.compactCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete(allowed);
    }
  }

  Future<bool> _askCompact(
    AIChatSessionId sessionId,
    void Function(bool asking)? onCompactPromptChanged,
  ) async {
    final state = _stateFor(sessionId);
    final completer = Completer<bool>();
    state.compactCompleter = completer;
    onCompactPromptChanged?.call(true);
    try {
      return await completer.future;
    } finally {
      if (identical(state.compactCompleter, completer)) state.compactCompleter = null;
      onCompactPromptChanged?.call(false);
    }
  }

  @override
  Future<ScriptRunResult> runScript({
    required AIChatSessionId sessionId,
    required String source,
    int maxApiCalls = 100,
    int maxResultBytes = 16384,
  }) async {
    final state = _stateFor(sessionId);
    final script = state.script ??= _SessionScriptRuntime(sessionId);
    if (script.current != null) {
      return const ScriptRunResult.failed(
        'A script is already running in this chat.',
        errorCode: 'script_busy',
      );
    }
    var apiCalls = 0;
    final run = _CurrentScriptRun((method, params, control) async {
      if (control.isCancelled) {
        throw const ScriptCallException('cancelled', 'The script is no longer running.');
      }
      if (method != 'getQueryResult') {
        throw ScriptCallException('method_not_found', 'Unknown sandbox API: $method');
      }
      if (apiCalls >= maxApiCalls) {
        throw ScriptCallException(
          'api_call_limit',
          'Sandbox API call limit reached ($maxApiCalls) for one script run.',
        );
      }
      apiCalls++;
      final rawQueryId = params['queryId'];
      final queryId = rawQueryId is num ? rawQueryId.toInt() : int.tryParse('$rawQueryId');
      if (queryId == null) {
        throw const ScriptCallException('invalid_arguments', '"queryId" must be a number.');
      }
      try {
        return await _sandboxApi.getQueryResult(sessionId: sessionId, queryId: queryId);
      } on AIChatDbException catch (error) {
        throw ScriptCallException(error.code, error.message, data: error.data);
      } on ScriptCallException {
        rethrow;
      } catch (error) {
        throw ScriptCallException('internal_error', '$error');
      }
    });
    script.current = run;
    try {
      final result = await script.runner.run(source);
      if (run.cancelled || result.cancelled) {
        return const ScriptRunResult.failed(
          'The script was stopped.',
          errorCode: 'cancelled',
          cancelled: true,
        );
      }
      if (result.ok) {
        return ScriptRunResult.ok(_capValue(result.value, maxResultBytes));
      }
      return result;
    } finally {
      if (identical(script.current, run)) script.current = null;
    }
  }

  Object? _capValue(Object? value, int maxBytes) {
    try {
      final encoded = jsonEncode(value);
      if (utf8.encode(encoded).length <= maxBytes) return value;
      final previewLength = maxBytes > 1024 ? maxBytes - 1024 : maxBytes ~/ 2;
      final preview = encoded.length > previewLength ? encoded.substring(0, previewLength) : encoded;
      return {'truncated': true, 'maxBytes': maxBytes, 'preview': preview};
    } catch (_) {
      return '$value';
    }
  }

  void _settleState(_SessionAgentState state) {
    final approvals = state.approvals.toList();
    state.approvals.clear();
    for (final pending in approvals) {
      if (!pending.completer.isCompleted) pending.completer.complete(false);
    }
    final question = state.questionCompleter;
    if (question != null && !question.isCompleted) {
      question.complete(const AskToolOutputModel(status: ToolResultStatus.cancelled));
    }
    final compact = state.compactCompleter;
    if (compact != null && !compact.isCompleted) compact.complete(false);
  }

  @override
  void cancelSession(AIChatSessionId sessionId) {
    final state = _sessions[sessionId];
    if (state == null) return;
    state.cancelRequested = true;
    state.cancelLoop?.call();
    _settleState(state);
    unawaited(state.script?.cancel());
  }

  @override
  AIChatInteractionModel interactionOf(AIChatSessionId sessionId) {
    final state = _sessions[sessionId];
    if (state == null) return const AIChatInteractionModel();
    return AIChatInteractionModel(
      busy: state.starting,
      approval: _currentApproval(state),
      compactPrompt: state.compactPrompt,
    );
  }

  @override
  Future<void> disposeSession(AIChatSessionId sessionId) async {
    final state = _sessions.remove(sessionId);
    if (state == null) return;
    state.cancelLoop?.call();
    _settleState(state);
    await state.script?.dispose();
  }

  @override
  Future<void> disposeAll() async {
    for (final sessionId in _sessions.keys.toList()) {
      await disposeSession(sessionId);
    }
  }
}

@Riverpod(keepAlive: true)
AIChatAgentRepo aiChatAgentRepo(Ref ref) {
  final repo = AIChatAgentRepoImpl(ref.watch(aiChatSandboxApiRepoProvider));
  ref.onDispose(() {
    unawaited(repo.disposeAll());
  });
  return repo;
}
