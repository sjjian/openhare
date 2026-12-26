import 'dart:convert';
import 'dart:io';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_chat.dart';
import 'package:client/models/ai_chat_permission.dart';
import 'package:client/repositories/repo.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
// ignore: unnecessary_import
import 'package:objectbox/objectbox.dart'; // 必须引入, 不然objectbox不能正常使用
import 'package:client/repositories/objectbox.g.dart';

part 'session.g.dart';

class AIChatSessionRepoImpl implements AIChatSessionRepo {
  final ObjectBox ob;
  final Box<AIChatStorage> _chatBox;
  final AIChatMessageStore _transcripts;

  AIChatSessionRepoImpl(this.ob, this._transcripts) : _chatBox = ob.store.box();

  AIChatSessionModel _toModel(AIChatStorage storage, {List<AgentMessage>? messages}) {
    final id = AIChatSessionId(value: storage.id);
    return AIChatSessionModel(
      id: id,
      title: storage.title,
      messages: messages ?? _transcripts.readSync(id),
      permissions: _decodeChatPermissions(storage.permissions),
      progress: AIChatSessionProgressModel(
        contextTokens: storage.contextTokens,
        contextTokenLimit: storage.contextTokenLimit,
        totalTokens: storage.totalTokens,
      ),
      createdAt: storage.createdAt,
      updatedAt: storage.updatedAt,
    );
  }

  int _nextSortOrder() {
    var maxOrder = -1;
    for (final storage in _chatBox.getAll()) {
      if (storage.sortOrder > maxOrder) maxOrder = storage.sortOrder;
    }
    return maxOrder + 1;
  }

  @override
  AIChatSessionModel newSession({String title = ''}) {
    final now = DateTime.now();
    final storage = AIChatStorage(
      title: title,
      sortOrder: _nextSortOrder(),
      permissions: jsonEncode(const AIChatPermissionPolicyModel().toJson()),
      createdAt: now,
      updatedAt: now,
    );
    final id = _chatBox.put(storage);
    return _toModel(_chatBox.get(id)!, messages: const []);
  }

  @override
  AIChatSessionModel? getSession(AIChatSessionId sessionId) {
    final storage = _chatBox.get(sessionId.value);
    return storage == null ? null : _toModel(storage);
  }

  @override
  List<AIChatSessionModel> getSessions() {
    final storages = _chatBox.getAll()
      ..sort((a, b) {
        final byOrder = a.sortOrder.compareTo(b.sortOrder);
        return byOrder != 0 ? byOrder : b.updatedAt.compareTo(a.updatedAt);
      });
    return [for (final storage in storages) _toModel(storage)];
  }

  @override
  void reorderSessions(List<AIChatSessionId> orderedIds) {
    for (var i = 0; i < orderedIds.length; i++) {
      final storage = _chatBox.get(orderedIds[i].value);
      if (storage == null || storage.sortOrder == i) continue;
      storage.sortOrder = i;
      _chatBox.put(storage);
    }
  }

  void _deleteStorageMeta(AIChatSessionId id) {
    _chatBox.remove(id.value);
  }

  @override
  void updateSessionTitle(AIChatSessionId sessionId, String title, DateTime updatedAt) {
    _updateStorage(sessionId, (storage) {
      storage.title = title;
      storage.updatedAt = updatedAt;
    });
  }

  @override
  void updateSessionPermissions(
    AIChatSessionId sessionId,
    AIChatPermissionPolicyModel permissions,
    DateTime updatedAt,
  ) {
    _updateStorage(sessionId, (storage) {
      storage.permissions = jsonEncode(permissions.toJson());
      storage.updatedAt = updatedAt;
    });
  }

  @override
  void updateSessionProgress(
    AIChatSessionId sessionId,
    AIChatSessionProgressModel progress,
    DateTime updatedAt,
  ) {
    _updateStorage(sessionId, (storage) {
      storage.contextTokens = progress.contextTokens;
      storage.contextTokenLimit = progress.contextTokenLimit;
      storage.totalTokens = progress.totalTokens;
      storage.updatedAt = updatedAt;
    });
  }

  @override
  void updateSessionUpdatedAt(AIChatSessionId sessionId, DateTime updatedAt) {
    _updateStorage(sessionId, (storage) {
      storage.updatedAt = updatedAt;
    });
  }

  void _updateStorage(AIChatSessionId sessionId, void Function(AIChatStorage storage) update) {
    final storage = _chatBox.get(sessionId.value);
    if (storage == null) return;
    update(storage);
    _chatBox.put(storage);
  }

  @override
  Future<void> appendMessage(AIChatSessionId sessionId, AgentMessage message) {
    return _transcripts.appendMessage(sessionId, message);
  }

  @override
  Future<void> deleteSession(AIChatSessionId sessionId) async {
    await _transcripts.awaitPendingWrites(sessionId);
    _deleteStorageMeta(sessionId);
    await _transcripts.delete(sessionId);
  }
}

AIChatPermissionPolicyModel _decodeChatPermissions(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const AIChatPermissionPolicyModel();
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return AIChatPermissionPolicyModel.fromJson(Map<String, dynamic>.from(decoded));
    }
  } catch (error) {
    debugPrint('Failed to decode AI chat permissions: $error');
  }
  return const AIChatPermissionPolicyModel();
}

/// Persisted metadata of one AI chat.
///
/// The transcript itself is stored as a file via [AIChatMessageStore];
/// ObjectBox keeps lightweight list metadata and tool permissions; the transcript lives in the chat file.
@Entity()
class AIChatStorage {
  @Id()
  int id;

  String title;
  int contextTokens;
  int contextTokenLimit;
  int totalTokens;

  /// Persists the AI Chat page list order; not part of [AIChatSessionModel].
  int sortOrder;
  String? permissions;

  @Property(type: PropertyType.dateNano)
  DateTime createdAt;

  @Property(type: PropertyType.dateNano)
  DateTime updatedAt;

  AIChatStorage({
    this.id = 0,
    this.title = '',
    this.contextTokens = 0,
    this.contextTokenLimit = 128000,
    this.totalTokens = 0,
    this.sortOrder = 0,
    this.permissions,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();
}

/// Resolved lazily by the file transcript store on first access.
Directory? _aiChatTranscriptDirectory;

Future<Directory> _openTranscriptDirectory() async {
  final base = await getApplicationSupportDirectory();
  final directory = Directory(p.join(base.path, 'ai-chat-conversations'));
  if (!await directory.exists()) {
    await directory.create(recursive: true);
  }
  return directory;
}

class AIChatMessageStore {
  AIChatMessageStore({Directory? directory}) : _directory = directory;

  Directory? _directory;
  final Map<AIChatSessionId, Future<void>> _pendingWrites = {};

  Directory? get _resolvedDirectory => _directory ?? _aiChatTranscriptDirectory;

  Future<Directory> _ensureDirectory() async {
    var directory = _resolvedDirectory;
    if (directory == null) {
      directory = await _openTranscriptDirectory();
      _aiChatTranscriptDirectory = directory;
      _directory = directory;
    }
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  File _fileFor(Directory directory, AIChatSessionId id) => File(p.join(directory.path, '${id.value}.jsonl'));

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
        debugPrint('Skipping malformed AI chat JSONL line: $error');
      }
    }
    return messages;
  }

  Future<void> appendMessage(AIChatSessionId id, AgentMessage message) {
    return _queue(id, () => _writeMessage(id, message));
  }

  Future<void> _writeMessage(AIChatSessionId id, AgentMessage message) async {
    final directory = await _ensureDirectory();
    final file = _fileFor(directory, id);
    await file.writeAsString('${jsonEncode(message.toJson())}\n', mode: FileMode.append, flush: true);
  }

  Future<void> _queue(AIChatSessionId id, Future<void> Function() action) {
    final previous = _pendingWrites[id] ?? Future<void>.value();
    final next = previous.catchError((_) {}).then((_) => action());
    late final Future<void> tracked;
    tracked = next
        .catchError((Object error, StackTrace stackTrace) {
          debugPrint('Failed to persist AI chat transcript ${id.value}: $error');
        })
        .whenComplete(() {
          if (identical(_pendingWrites[id], tracked)) {
            _pendingWrites.remove(id);
          }
        });
    _pendingWrites[id] = tracked;
    return tracked;
  }

  Future<void> awaitPendingWrites(AIChatSessionId id) async {
    final pending = _pendingWrites[id];
    if (pending != null) await pending;
  }

  List<AgentMessage> readSync(AIChatSessionId id) {
    final directory = _resolvedDirectory;
    if (directory == null) return const <AgentMessage>[];
    final file = _fileFor(directory, id);
    if (!file.existsSync()) return const <AgentMessage>[];
    try {
      return _decode(file.readAsStringSync());
    } catch (error) {
      debugPrint('Failed to read AI chat file ${id.value}: $error');
      return const <AgentMessage>[];
    }
  }

  Future<List<AgentMessage>> read(AIChatSessionId id) async {
    try {
      final directory = await _ensureDirectory();
      final file = _fileFor(directory, id);
      if (!await file.exists()) return const <AgentMessage>[];
      return _decode(await file.readAsString());
    } catch (error) {
      debugPrint('Failed to read AI chat file ${id.value}: $error');
      return const <AgentMessage>[];
    }
  }

  Future<void> delete(AIChatSessionId id) async {
    try {
      final directory = _resolvedDirectory ?? _aiChatTranscriptDirectory;
      if (directory == null) return;
      final file = File(p.join(directory.path, '${id.value}.jsonl'));
      if (await file.exists()) {
        await file.delete();
      }
    } catch (error) {
      debugPrint('Failed to delete AI chat file ${id.value}: $error');
    }
  }
}

@Riverpod(keepAlive: true)
AIChatSessionRepo aiChatSessionRepo(Ref ref) {
  ObjectBox ob = ref.watch(objectboxProvider);
  final repo = AIChatSessionRepoImpl(
    ob,
    AIChatMessageStore(),
  );
  return repo;
}
