import 'dart:convert';

import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/repositories/repo.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
// ignore: unnecessary_import
import 'package:objectbox/objectbox.dart'; // 必须引入, 不然objectbox不能正常使用
import 'package:client/repositories/objectbox.g.dart';

part 'session.g.dart';

class AISessionRepoImpl implements AISessionRepo {
  final ObjectBox ob;
  final Box<AISessionStorage> _sessionBox;

  AISessionRepoImpl(this.ob) : _sessionBox = ob.store.box();

  AISessionModel _toModel(AISessionStorage storage) {
    return AISessionModel(
      id: AISessionId(value: storage.id),
      title: storage.title,
      permissions: _decodePermissions(storage.permissions),
      progress: AISessionProgressModel(
        contextTokens: storage.contextTokens,
        totalTokens: storage.totalTokens,
      ),
      createdAt: storage.createdAt,
      updatedAt: storage.updatedAt,
    );
  }

  int _nextSortOrder() {
    var maxOrder = -1;
    for (final storage in _sessionBox.getAll()) {
      if (storage.sortOrder > maxOrder) maxOrder = storage.sortOrder;
    }
    return maxOrder + 1;
  }

  @override
  AISessionModel newSession({String title = ''}) {
    final now = DateTime.now();
    final storage = AISessionStorage(
      title: title,
      sortOrder: _nextSortOrder(),
      permissions: jsonEncode(const AIPermissionPolicyModel().toJson()),
      createdAt: now,
      updatedAt: now,
    );
    final id = _sessionBox.put(storage);
    return _toModel(_sessionBox.get(id)!);
  }

  @override
  AISessionModel? getSession(AISessionId sessionId) {
    final storage = _sessionBox.get(sessionId.value);
    return storage == null ? null : _toModel(storage);
  }

  @override
  List<AISessionModel> getSessions() {
    final storages = _sessionBox.getAll()
      ..sort((a, b) {
        final byOrder = a.sortOrder.compareTo(b.sortOrder);
        return byOrder != 0 ? byOrder : b.updatedAt.compareTo(a.updatedAt);
      });
    return [for (final storage in storages) _toModel(storage)];
  }

  @override
  void reorderSessions(List<AISessionId> orderedIds) {
    for (var i = 0; i < orderedIds.length; i++) {
      final storage = _sessionBox.get(orderedIds[i].value);
      if (storage == null || storage.sortOrder == i) continue;
      storage.sortOrder = i;
      _sessionBox.put(storage);
    }
  }

  @override
  void updateTitle(AISessionId sessionId, String title, DateTime updatedAt) {
    _updateStorage(sessionId, (storage) {
      storage.title = title;
      storage.updatedAt = updatedAt;
    });
  }

  @override
  void updatePermissions(
    AISessionId sessionId,
    AIPermissionPolicyModel permissions,
    DateTime updatedAt,
  ) {
    _updateStorage(sessionId, (storage) {
      storage.permissions = jsonEncode(permissions.toJson());
      storage.updatedAt = updatedAt;
    });
  }

  @override
  void updateProgress(
    AISessionId sessionId,
    AISessionProgressModel progress,
    DateTime updatedAt,
  ) {
    _updateStorage(sessionId, (storage) {
      storage.contextTokens = progress.contextTokens;
      storage.totalTokens = progress.totalTokens;
      storage.updatedAt = updatedAt;
    });
  }

  @override
  void updateUpdatedAt(AISessionId sessionId, DateTime updatedAt) {
    _updateStorage(sessionId, (storage) {
      storage.updatedAt = updatedAt;
    });
  }

  void _updateStorage(AISessionId sessionId, void Function(AISessionStorage storage) update) {
    final storage = _sessionBox.get(sessionId.value);
    if (storage == null) return;
    update(storage);
    _sessionBox.put(storage);
  }

  @override
  Future<void> deleteSession(AISessionId sessionId) async {
    _sessionBox.remove(sessionId.value);
  }
}

AIPermissionPolicyModel _decodePermissions(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const AIPermissionPolicyModel();
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return AIPermissionPolicyModel.fromJson(Map<String, dynamic>.from(decoded));
    }
  } catch (error) {
    debugPrint('Failed to decode AI session permissions: $error');
  }
  return const AIPermissionPolicyModel();
}

/// Persisted metadata of one AI session.
///
/// The transcript belongs to the agent repository; ObjectBox keeps lightweight
/// session list metadata and tool permissions.
@Entity()
class AISessionStorage {
  @Id()
  int id;

  String title;
  int contextTokens;
  int totalTokens;

  /// Persists the AI sessions page list order; not part of [AISessionModel].
  int sortOrder;
  String? permissions;

  @Property(type: PropertyType.dateNano)
  DateTime createdAt;

  @Property(type: PropertyType.dateNano)
  DateTime updatedAt;

  AISessionStorage({
    this.id = 0,
    this.title = '',
    this.contextTokens = 0,
    this.totalTokens = 0,
    this.sortOrder = 0,
    this.permissions,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();
}

@Riverpod(keepAlive: true)
AISessionRepo aiSessionRepo(Ref ref) {
  ObjectBox ob = ref.watch(objectboxProvider);
  return AISessionRepoImpl(ob);
}
