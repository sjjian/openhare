import 'dart:async';
import 'dart:convert';

import 'approval.dart';
import 'context_compact.dart';
import 'model.dart';
import 'provider.dart';
import 'tools.dart';

/// One completed agent turn.
class AgentTurn {
  AgentTurn({required this.reply, required this.toolCalls, required this.cancelled, this.error});

  final String reply;
  final List<LlmToolCall> toolCalls;
  final bool cancelled;
  final String? error;

  bool get isOk => error == null && !cancelled;
}

/// Whether to compact a full model window and keep the turn going.
typedef CompactAsker = Future<bool> Function();

/// The agent loop: complete, run tools, complete again.
///
/// The loop is product-agnostic. Hosts provide [AgentTool]s, an optional
/// [ApprovalPolicy] and a compaction asker.
class AgentLoop {
  AgentLoop({
    required this.provider,
    required this.tools,
    required this.conversation,
    required this.systemPrompt,
    this.policy = const ApprovalPolicy(),
    this.askApproval,
    this.onDelta,
    this.onUpdate,
    this.onUsage,
    this.onCompact,
    this.contextWindowTokens = LlmUsage.contextWindowTokens,
    this.askCompact,
    this.summaryPrompt = compactSummarySystemPrompt,
    this.maxTurns = 50,
    this.temperature,
    this.maxTokens,
    int? initialPromptTokens,
  }) : _lastPromptTokens = initialPromptTokens;

  final LlmProvider provider;
  final List<AgentTool> tools;
  final Conversation conversation;
  final String systemPrompt;
  final ApprovalPolicy policy;
  final ApprovalAsker? askApproval;
  final void Function(String delta)? onDelta;
  final void Function()? onUpdate;
  final void Function(LlmUsage usage)? onUsage;
  final void Function()? onCompact;
  final int contextWindowTokens;

  /// Asks the user whether to compact when reported prompt tokens exceed the window.
  ///
  /// When null, compaction happens automatically from the local estimate.
  final CompactAsker? askCompact;
  final String summaryPrompt;
  final int maxTurns;
  final double? temperature;
  final int? maxTokens;

  bool _cancelled = false;
  int? _lastPromptTokens;

  /// Last reported prompt size the user already agreed to compact past.
  int? _roomConsent;

  /// Asks the loop to stop after the in-flight model reply or tool call.
  void cancel() => _cancelled = true;

  bool get isCancelled => _cancelled;

  List<LlmTool> get advertisedTools => [for (final tool in tools) tool.definition];

  /// Runs one user message to completion.
  Future<AgentTurn> run(String userMessage, {List<LlmImage> images = const [], String? modelText}) async {
    if (userMessage.trim().isEmpty && images.isEmpty) {
      return AgentTurn(reply: '', toolCalls: const [], cancelled: false, error: 'The message was empty.');
    }
    final convo = conversation;
    convo.addUser(userMessage, images: images, modelText: modelText);
    onUpdate?.call();

    final byName = {for (final tool in tools) tool.name: tool};
    final advertised = advertisedTools;
    final collectedCalls = <LlmToolCall>[];
    String? error;

    for (var turn = 0; ; turn++) {
      if (_cancelled) {
        return _stopped(convo, collectedCalls);
      }
      if (maxTurns > 0 && turn >= maxTurns) {
        return AgentTurn(reply: _currentReply(convo), toolCalls: collectedCalls, cancelled: false, error: 'max_turns');
      }
      final system = systemPrompt.trim().isEmpty ? null : LlmMessage.system(systemPrompt);
      if (askCompact == null) {
        await _compactTranscript(convo, system);
      } else if (!await _askIfUsageOver(convo, system)) {
        return _stopped(convo, collectedCalls);
      }
      if (_cancelled) {
        return _stopped(convo, collectedCalls);
      }

      final request = _request(system, advertised);
      LlmCompletion completion;
      try {
        completion = await _complete(request, convo, byName);
      } on LlmException catch (caught) {
        if (!isContextOverflowMessage(caught.message)) {
          error = caught.message;
          break;
        }
        if (!await _askOnOverflow(convo, system)) {
          return _stopped(convo, collectedCalls);
        }
        final retried = _request(system, advertised);
        try {
          completion = await _complete(retried, convo, byName);
        } on LlmException catch (retry) {
          error = retry.message;
          break;
        }
      }
      if (_cancelled) {
        return _stopped(convo, collectedCalls);
      }

      if (!completion.wantsTools) {
        convo.addAssistantLlm(LlmMessage.assistant(completion.text));
        onUpdate?.call();
        return AgentTurn(reply: completion.text, toolCalls: collectedCalls, cancelled: false);
      }

      convo.addAssistantLlm(LlmMessage.assistant(completion.text, toolCalls: completion.toolCalls));
      collectedCalls.addAll(completion.toolCalls);
      onUpdate?.call();

      final pending = policy.pendingOf(completion.toolCalls, byName);
      if (pending != null) {
        final asker = askApproval;
        final allowed = asker == null ? false : await asker(pending);
        if (!allowed) {
          final declinedIds = {for (final item in pending.items) item.call.id};
          for (final item in pending.items) {
            _addCancelledResult(convo, item.call, 'The user declined this action.');
          }
          onUpdate?.call();
          final remainder = [
            for (final call in completion.toolCalls)
              if (!declinedIds.contains(call.id)) call,
          ];
          if (remainder.isEmpty) {
            return AgentTurn(reply: _currentReply(convo), toolCalls: collectedCalls, cancelled: true);
          }
          await _runCalls(remainder, convo, byName);
          if (_cancelled) {
            return _stopped(convo, collectedCalls);
          }
          continue;
        }
      }

      await _runCalls(completion.toolCalls, convo, byName);
      if (_cancelled) {
        return _stopped(convo, collectedCalls);
      }
    }

    onUpdate?.call();
    return AgentTurn(reply: _currentReply(convo), toolCalls: collectedCalls, cancelled: false, error: error);
  }

  LlmRequest _request(LlmMessage? system, List<LlmTool> advertised) {
    return LlmRequest(
      messages: [?system, ...conversation.llmMessages],
      tools: advertised,
      temperature: temperature,
      maxTokens: maxTokens,
    );
  }

  Future<bool> _askIfUsageOver(Conversation convo, LlmMessage? system) async {
    final reported = _lastPromptTokens;
    if (reported == null || reported <= contextWindowTokens) return true;
    if (_roomConsent != null && reported <= _roomConsent!) return true;
    return _confirmAndCompact(convo, system, reported);
  }

  /// A context-length rejection has no usage. Ask, then compact and retry.
  Future<bool> _askOnOverflow(Conversation convo, LlmMessage? system) async {
    if (askCompact == null) {
      await _compactTranscript(convo, system, force: true);
      return !_cancelled;
    }
    return _confirmAndCompact(convo, system, _lastPromptTokens);
  }

  Future<bool> _confirmAndCompact(Conversation convo, LlmMessage? system, int? reported) async {
    final asker = askCompact;
    if (asker == null || _cancelled) return false;
    final allowed = await asker();
    if (!allowed || _cancelled) return false;
    if (reported != null) _roomConsent = reported;
    await _compactTranscript(convo, system, force: true);
    return !_cancelled;
  }

  AgentTurn _stopped(Conversation convo, List<LlmToolCall> collectedCalls) {
    return AgentTurn(reply: _currentReply(convo), toolCalls: collectedCalls, cancelled: true);
  }

  String _currentReply(Conversation convo) {
    final reply = <String>[];
    for (var i = convo.messages.length - 1; i >= 0; i--) {
      final message = convo.messages[i];
      if (message is AgentUserMessage) break;
      if (message is AgentAssistantMessage && message.text.trim().isNotEmpty) {
        reply.add(message.text);
      }
    }
    return reply.reversed.join('\n');
  }

  /// Streams tokens into the visible transcript, then falls back once if a
  /// tool call arrived without its required arguments.
  Future<LlmCompletion> _complete(LlmRequest request, Conversation convo, Map<String, AgentTool> byName) async {
    var streamedText = '';
    var calls = const <LlmToolCall>[];
    var finish = 'stop';
    LlmUsage? usage;
    await for (final event in provider.complete(request)) {
      if (_cancelled) break;
      switch (event) {
        case LlmTextDelta(text: final delta):
          streamedText += delta;
          convo.appendAssistantDelta(delta);
          onDelta?.call(delta);
        case LlmReasoningDelta(text: final delta):
          convo.appendReasoningDelta(delta);
          onDelta?.call(delta);
        case LlmToolCalls(calls: final seenCalls):
          calls = seenCalls;
        case LlmFinished(finishReason: final reason, usage: final seen):
          finish = reason;
          if (seen != null) {
            usage = seen;
            _lastPromptTokens = seen.promptTokens;
            onUsage?.call(seen);
          }
        case LlmError(message: final message):
          throw LlmException(message);
      }
    }

    if (!_cancelled && _shouldRetryTools(calls, finish, byName)) {
      try {
        final fallback = await provider.completeOnce(request);
        if (fallback.toolCalls.isNotEmpty) calls = fallback.toolCalls;
        if (fallback.text.isNotEmpty && fallback.text != streamedText) {
          streamedText = fallback.text;
          convo.replaceLastAssistant(streamedText);
        }
        finish = fallback.finishReason;
        if (fallback.usage != null) {
          usage = fallback.usage;
          _lastPromptTokens = fallback.usage!.promptTokens;
          onUsage?.call(fallback.usage!);
        }
      } catch (_) {
        // Keep the streamed calls if the one-shot retry fails.
      }
    }

    return LlmCompletion(text: streamedText, toolCalls: calls, finishReason: finish, usage: usage);
  }

  bool _shouldRetryTools(List<LlmToolCall> calls, String finish, Map<String, AgentTool> byName) {
    if (finish == 'tool_calls' && calls.isEmpty) return true;
    if (calls.isEmpty) return false;
    return _toolCallsIncomplete(calls, byName);
  }

  bool _toolCallsIncomplete(List<LlmToolCall> calls, Map<String, AgentTool> byName) {
    for (final call in calls) {
      if (call.name.isEmpty) return true;
      final validator = byName[call.name]?.validator;
      if (validator != null && !validator(call.arguments)) return true;
    }
    return false;
  }

  Future<void> _runCalls(List<LlmToolCall> calls, Conversation convo, Map<String, AgentTool> byName) async {
    for (var i = 0; i < calls.length; i++) {
      final call = calls[i];
      if (_cancelled) {
        for (var j = i; j < calls.length; j++) {
          _addCancelledResult(convo, calls[j], 'The turn was stopped.');
        }
        onUpdate?.call();
        return;
      }
      final tool = byName[call.name];
      if (tool == null) {
        final message = 'Unknown tool: ${call.name}.';
        _addToolResult(
          convo,
          call,
          ToolResult.failed(
            call.name,
            data: jsonEncode({'status': 'failed', 'error': message, 'message': message}),
          ),
          isError: true,
          toolName: call.name,
        );
        onUpdate?.call();
        continue;
      }
      AgentToolResult result;
      try {
        result = await tool.execute(call.arguments);
      } catch (error) {
        result = AgentToolResult.failed('$error', kind: call.name);
      }
      if (_cancelled) {
        _addCancelledResult(convo, call, 'The turn was stopped.');
        for (var j = i + 1; j < calls.length; j++) {
          _addCancelledResult(convo, calls[j], 'The turn was stopped.');
        }
        onUpdate?.call();
        return;
      }
      _addToolResult(
        convo,
        call,
        result.result,
        isError: result.result.status != ToolResultStatus.ok,
        toolName: call.name,
      );
      onUpdate?.call();
    }
  }

  void _addToolResult(
    Conversation convo,
    LlmToolCall call,
    ToolResult result, {
    required bool isError,
    required String toolName,
  }) {
    convo.addToolResult(
      call: call,
      result: result,
      isError: isError,
      toolName: toolName,
    );
  }

  void _addCancelledResult(Conversation convo, LlmToolCall call, String message) {
    _addToolResult(
      convo,
      call,
      ToolResult.cancelled(call.name, data: jsonEncode({'status': 'cancelled', 'message': message})),
      isError: true,
      toolName: call.name,
    );
  }

  Future<void> _compactTranscript(Conversation convo, LlmMessage? system, {bool force = false}) async {
    final oldMessages = convo.llmMessages;
    final next = await compactLlmMessages(
      messages: oldMessages,
      system: system,
      lastPromptTokens: _lastPromptTokens,
      window: contextWindowTokens,
      force: force,
      summarize: _summarizePrior,
      summaryPrompt: summaryPrompt,
    );
    if (_sameMessages(oldMessages, next)) return;
    const summaryPrefix = 'Prior conversation summary:\n';
    final stubbed = stubOldToolResults(oldMessages);
    var summary = '';
    if (next.length < stubbed.length &&
        next.isNotEmpty &&
        next.first.role == LlmRole.user &&
        next.first.content.startsWith(summaryPrefix)) {
      summary = next.first.content.substring(summaryPrefix.length).trim();
    }
    convo.addCompactMessage(summary: summary);
    onCompact?.call();
  }

  bool _sameMessages(List<LlmMessage> a, List<LlmMessage> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (jsonEncode(a[i].toJson()) != jsonEncode(b[i].toJson())) return false;
    }
    return true;
  }

  Future<String?> _summarizePrior(String source) async {
    try {
      final result = await provider.completeOnce(
        LlmRequest(
          messages: [LlmMessage.system(summaryPrompt), LlmMessage.user(source)],
          stream: false,
        ),
      );
      final text = result.text.trim();
      return text.isEmpty ? null : text;
    } catch (_) {
      return null;
    }
  }
}
