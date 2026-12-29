import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/repositories/repo.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
// ignore: unnecessary_import
import 'package:objectbox/objectbox.dart'; // 必须引入, 不然objectbox不能正常使用
import 'package:client/repositories/objectbox.g.dart';

part 'session.g.dart';

class AISessionRepoImpl implements AISessionRepo {
  final ObjectBox ob;
  final Box<AISessionStorage> _sessionBox;
  final Box<AISessionOrderStorage> _orderBox;

  AISessionRepoImpl(this.ob)
    : _sessionBox = ob.store.box<AISessionStorage>(),
      _orderBox = ob.store.box<AISessionOrderStorage>();

  AISessionModel _toModel(AISessionStorage storage) {
    return AISessionModel(
      id: AISessionId(value: storage.id),
      title: storage.title,
      permissions: decodeAIPermissionPolicyStorage(storage.permissions),
      createdAt: storage.createdAt,
      updatedAt: storage.updatedAt,
    );
  }

  List<int> _readOrderIds() {
    final row = _orderBox.get(1);
    return row?.sessionIds.toList() ?? <int>[];
  }

  void _writeOrderIds(List<int> ids) {
    final row = _orderBox.get(1) ?? AISessionOrderStorage();
    row.sessionIds = ids;
    _orderBox.put(row);
  }

  @override
  AISessionModel newSession({String title = ''}) {
    final now = DateTime.now();
    final storage = AISessionStorage(
      title: title,
      permissions: encodeAIPermissionPolicyStorage(const AIPermissionPolicyModel()),
      createdAt: now,
      updatedAt: now,
    );
    final id = ob.store.runInTransaction(TxMode.write, () {
      final newId = _sessionBox.put(storage);
      final ids = _readOrderIds();
      ids.remove(newId);
      ids.add(newId);
      _writeOrderIds(ids);
      return newId;
    });
    return _toModel(_sessionBox.get(id)!);
  }

  @override
  AISessionModel? getSession(AISessionId sessionId) {
    final storage = _sessionBox.get(sessionId.value);
    return storage == null ? null : _toModel(storage);
  }

  @override
  List<AISessionModel> getSessions() {
    final storages = _sessionBox.getAll();
    final byId = {for (final storage in storages) storage.id: storage};
    final ordered = <AISessionStorage>[];
    final seen = <int>{};
    for (final id in _readOrderIds()) {
      final storage = byId[id];
      if (storage != null && seen.add(id)) ordered.add(storage);
    }
    final missing =
        [
          for (final storage in storages)
            if (!seen.contains(storage.id)) storage,
        ]..sort((a, b) {
          final byCreated = a.createdAt.compareTo(b.createdAt);
          return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
        });
    ordered.addAll(missing);
    return [for (final storage in ordered) _toModel(storage)];
  }

  @override
  void reorderSessions(List<AISessionId> orderedIds) {
    final existingIds = [for (final storage in _sessionBox.getAll()) storage.id];
    final ids = <int>[];
    for (final id in orderedIds) {
      if (existingIds.contains(id.value) && !ids.contains(id.value)) {
        ids.add(id.value);
      }
    }
    for (final id in existingIds) {
      if (!ids.contains(id)) ids.add(id);
    }
    _writeOrderIds(ids);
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
      storage.permissions = encodeAIPermissionPolicyStorage(permissions);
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
    ob.store.runInTransaction(TxMode.write, () {
      _sessionBox.remove(sessionId.value);
      final ids = _readOrderIds();
      if (ids.remove(sessionId.value)) _writeOrderIds(ids);
    });
  }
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

  String? permissions;

  @Property(type: PropertyType.dateNano)
  DateTime createdAt;

  @Property(type: PropertyType.dateNano)
  DateTime updatedAt;

  AISessionStorage({
    this.id = 0,
    this.title = '',
    this.permissions,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();
}

/// Persisted order of AI sessions in the session page tab list.
///
/// A single row (id = 1) keeps the ordered session ids so reordering only
/// writes one row instead of updating every session.
@Entity()
class AISessionOrderStorage {
  @Id(assignable: true)
  int id;

  @Property(type: PropertyType.intVector)
  List<int> sessionIds;

  AISessionOrderStorage({
    this.id = 1,
    List<int>? sessionIds,
  }) : sessionIds = sessionIds ?? <int>[];
}

@Riverpod(keepAlive: true)
AISessionRepo aiSessionRepo(Ref ref) {
  ObjectBox ob = ref.watch(objectboxProvider);
  return AISessionRepoImpl(ob);
}
