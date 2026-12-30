import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_agent.dart';
import 'package:client/models/ai_session.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'agent.g.dart';

class _AgentSessionState {
  _AgentSessionState(this.sessionId);

  final AISessionId sessionId;
  void Function()? cancelLoop;
  bool starting = false;
  bool cancelRequested = false;
  Future<void>? running;
  bool created = false;
  int? lastPromptTokens;
  String systemPrompt = '';
  AIAgentRunCallbacks? callbacks;
}

/// Owns per-session AgentLoop execution and transcript persistence.
class AIAgentRepoImpl implements AIAgentRepo {
  AIAgentRepoImpl(this._transcript);

  final AIAgentTranscriptStore _transcript;
  final Map<AISessionId, _AgentSessionState> _sessions = {};
  final Map<AISessionId, List<AgentMessage>> _transcriptCache = {};
  final Map<AISessionId, List<AgentMessage>> _persistedMessages = {};

  _AgentSessionState _stateFor(AISessionId sessionId) {
    return _sessions.putIfAbsent(sessionId, () => _AgentSessionState(sessionId));
  }

  List<AgentMessage> _messagesOf(AISessionId sessionId) {
    final cached = _transcriptCache.putIfAbsent(
      sessionId,
      () => List<AgentMessage>.of(_transcript.readSync(sessionId)),
    );
    _persistedMessages.putIfAbsent(sessionId, () => List<AgentMessage>.of(cached));
    return cached;
  }

  int _commonPrefix<T>(List<T> oldList, List<T> newList) {
    var prefix = 0;
    while (prefix < oldList.length && prefix < newList.length && oldList[prefix] == newList[prefix]) {
      prefix++;
    }
    return prefix;
  }

  Future<void> _persistMessages(AISessionId sessionId, List<AgentMessage> messages) {
    final saved = _persistedMessages[sessionId] ?? const <AgentMessage>[];
    final prefix = _commonPrefix(saved, messages);
    if (prefix == saved.length) {
      final appended = messages.sublist(prefix);
      _persistedMessages[sessionId] = List<AgentMessage>.of(messages);
      if (appended.isEmpty) return Future<void>.value();
      return Future.wait([
        for (final message in appended) _transcript.appendMessage(sessionId, message),
      ]).then((_) {});
    }
    _persistedMessages[sessionId] = List<AgentMessage>.of(messages);
    return _transcript.writeMessages(sessionId, messages);
  }

  Future<void> _setMessages(AISessionId sessionId, List<AgentMessage> messages) {
    _transcriptCache[sessionId] = List<AgentMessage>.of(messages);
    return _persistMessages(sessionId, messages);
  }

  @override
  AIAgentRuntimeModel getAgent(AISessionId sessionId) {
    final state = _sessions[sessionId];
    final messages = List<AgentMessage>.unmodifiable(_messagesOf(sessionId));
    if (state == null) {
      return AIAgentRuntimeModel(sessionId: sessionId, messages: messages);
    }
    return AIAgentRuntimeModel(
      sessionId: sessionId,
      messages: messages,
      busy: state.starting,
    );
  }

  @override
  void createAgent(
    AISessionId sessionId, {
    required String systemPrompt,
    required AIAgentRunCallbacks callbacks,
    int? initialPromptTokens,
  }) {
    final state = _stateFor(sessionId);
    if (state.created) {
      throw StateError('AI agent already created for session ${sessionId.value}');
    }
    state.created = true;
    state.callbacks = callbacks;
    state.systemPrompt = systemPrompt;
    if (initialPromptTokens != null) state.lastPromptTokens = initialPromptTokens;
  }

  @override
  Future<AIAgentRunResultModel?> run(
    AISessionId sessionId,
    AgentUserMessage message, {
    required List<AgentTool> tools,
    required LlmProvider provider,
  }) async {
    final state = _stateFor(sessionId);
    if (state.starting) return null;
    if (!state.created) {
      throw StateError('AI agent has not been created for session ${sessionId.value}');
    }
    state.starting = true;
    state.cancelRequested = false;
    state.cancelLoop = null;
    final runDone = Completer<void>();
    final running = runDone.future;
    state.running = running;
    final callbacks = state.callbacks;
    try {
      final conversation = Conversation(List<AgentMessage>.of(_messagesOf(sessionId)));
      final loop = AgentLoop(
        provider: provider,
        tools: tools,
        conversation: conversation,
        systemPrompt: state.systemPrompt,
        askCompact: () => callbacks?.askCompact?.call() ?? Future<bool>.value(false),
        initialPromptTokens: state.lastPromptTokens,
        onUpdate: () {
          final messages = List<AgentMessage>.unmodifiable(conversation.messages);
          unawaited(_setMessages(sessionId, messages));
          callbacks?.onUpdate?.call();
        },
        onUsage: (usage) {
          state.lastPromptTokens = usage.promptTokens;
          callbacks?.onUsage?.call(usage);
        },
        onCompact: () {
          final messages = List<AgentMessage>.unmodifiable(conversation.messages);
          unawaited(_setMessages(sessionId, messages));
          callbacks?.onCompact?.call();
        },
      );
      state.cancelLoop = loop.cancel;
      if (state.cancelRequested) loop.cancel();
      AIAgentErrorModel? error;
      var cancelled = false;
      try {
        final turn = await loop.run(
          message.text,
          images: message.images,
          modelText: message.modelText,
        );
        cancelled = turn.cancelled;
        if (turn.error != null) {
          error = AIAgentErrorModel(
            code: AIAgentErrorCodes.unexpected,
            detail: turn.error,
          );
        }
      } catch (e) {
        error = AIAgentErrorModel(
          code: AIAgentErrorCodes.unexpected,
          detail: '$e',
        );
      }
      final messages = List<AgentMessage>.unmodifiable(conversation.messages);
      await _setMessages(sessionId, messages);
      await _transcript.awaitPendingWrites(sessionId);
      return AIAgentRunResultModel(error: error, cancelled: cancelled);
    } finally {
      state.cancelLoop = null;
      state.starting = false;
      if (identical(state.running, running)) state.running = null;
      if (!runDone.isCompleted) runDone.complete();
    }
  }

  @override
  Future<void> cancel(AISessionId sessionId) async {
    final state = _sessions[sessionId];
    if (state == null) return;
    state.cancelRequested = true;
    state.cancelLoop?.call();
    final running = state.running;
    if (running != null) await running;
  }

  @override
  Future<void> deleteAgent(AISessionId sessionId) async {
    await cancel(sessionId);
    await _transcript.awaitPendingWrites(sessionId);
    _sessions.remove(sessionId);
    _transcriptCache.remove(sessionId);
    _persistedMessages.remove(sessionId);
    await _transcript.delete(sessionId);
  }
}

/// File-backed JSONL transcript store for one agent conversation per session.
class AIAgentTranscriptStore {
  AIAgentTranscriptStore({Directory? directory}) : _directory = directory;

  Directory? _directory;
  final Map<AISessionId, Future<void>> _pendingWrites = {};

  Directory? get _resolvedDirectory => _directory ?? _aiTranscriptDirectory;

  Future<Directory> _ensureDirectory() async {
    var directory = _resolvedDirectory;
    if (directory == null) {
      directory = await _openTranscriptDirectory();
      _aiTranscriptDirectory = directory;
      _directory = directory;
    }
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  File _fileFor(Directory directory, AISessionId id) => File(p.join(directory.path, '${id.value}.jsonl'));

  List<AgentMessage> _decode(String raw) {
    final messages = <AgentMessage>[];
    final lines = const LineSplitter().convert(raw);
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is! Map) continue;
        messages.add(AgentMessage.fromJson(Map<String, dynamic>.from(decoded)));
      } catch (error) {
        debugPrint('Skipping malformed AI transcript JSONL line: $error');
      }
    }
    return messages;
  }

  Future<void> appendMessage(AISessionId id, AgentMessage message) {
    return _queue(id, () => _writeMessage(id, message));
  }

  Future<void> _writeMessage(AISessionId id, AgentMessage message) async {
    final directory = await _ensureDirectory();
    final file = _fileFor(directory, id);
    await file.writeAsString('${jsonEncode(message.toJson())}\n', mode: FileMode.append, flush: true);
  }

  Future<void> writeMessages(AISessionId id, List<AgentMessage> messages) {
    return _queue(id, () async {
      final directory = await _ensureDirectory();
      final file = _fileFor(directory, id);
      final content = StringBuffer();
      for (final message in messages) {
        content.writeln(jsonEncode(message.toJson()));
      }
      await file.writeAsString(content.toString(), flush: true);
    });
  }

  Future<void> _queue(AISessionId id, Future<void> Function() action) {
    final previous = _pendingWrites[id] ?? Future<void>.value();
    final next = previous.catchError((_) {}).then((_) => action());
    late final Future<void> tracked;
    tracked = next
        .catchError((Object error, StackTrace stackTrace) {
          debugPrint('Failed to persist AI transcript ${id.value}: $error');
        })
        .whenComplete(() {
          if (identical(_pendingWrites[id], tracked)) {
            _pendingWrites.remove(id);
          }
        });
    _pendingWrites[id] = tracked;
    return tracked;
  }

  Future<void> awaitPendingWrites(AISessionId id) async {
    final pending = _pendingWrites[id];
    if (pending != null) await pending;
  }

  List<AgentMessage> readSync(AISessionId id) {
    final directory = _resolvedDirectory;
    if (directory == null) return const <AgentMessage>[];
    final file = _fileFor(directory, id);
    if (!file.existsSync()) return const <AgentMessage>[];
    try {
      return _decode(file.readAsStringSync());
    } catch (error) {
      debugPrint('Failed to read AI transcript file ${id.value}: $error');
      return const <AgentMessage>[];
    }
  }

  Future<List<AgentMessage>> read(AISessionId id) async {
    try {
      final directory = await _ensureDirectory();
      final file = _fileFor(directory, id);
      if (!await file.exists()) return const <AgentMessage>[];
      return _decode(await file.readAsString());
    } catch (error) {
      debugPrint('Failed to read AI transcript file ${id.value}: $error');
      return const <AgentMessage>[];
    }
  }

  Future<void> delete(AISessionId id) async {
    try {
      final directory = _resolvedDirectory ?? _aiTranscriptDirectory;
      if (directory == null) return;
      final file = File(p.join(directory.path, '${id.value}.jsonl'));
      if (await file.exists()) {
        await file.delete();
      }
    } catch (error) {
      debugPrint('Failed to delete AI transcript file ${id.value}: $error');
    }
  }
}

/// Resolved at app startup by [initAITranscriptDirectory] so synchronous
/// transcript reads on cold start can find existing conversation files.
Directory? _aiTranscriptDirectory;

/// Resolves the transcript directory before the UI reads any AI sessions.
Future<void> initAITranscriptDirectory() async {
  _aiTranscriptDirectory ??= await _openTranscriptDirectory();
}

Future<Directory> _openTranscriptDirectory() async {
  final base = await getApplicationSupportDirectory();
  final directory = Directory(p.join(base.path, 'ai-agent-conversations'));
  if (!await directory.exists()) {
    await directory.create(recursive: true);
  }
  return directory;
}

@Riverpod(keepAlive: true)
AIAgentRepo aiAgentRepo(Ref ref) {
  return AIAgentRepoImpl(AIAgentTranscriptStore());
}
