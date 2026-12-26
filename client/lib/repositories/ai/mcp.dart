import 'dart:convert';

import 'package:client/models/ai_config.dart';
import 'package:client/repositories/repo.dart';
// ignore: unnecessary_import
import 'package:objectbox/objectbox.dart'; // 必须引入, 不然objectbox不能正常使用
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:client/repositories/objectbox.g.dart';

part 'mcp.g.dart';

/// Persisted local MCP configuration. Live service state is never stored here.
@Entity()
class McpConfigStorage {
  @Id(assignable: true)
  int id;

  String configJson;

  McpConfigStorage({
    this.id = 1,
    this.configJson = '',
  });
}

class McpConfigRepo {
  McpConfigRepo(this.ob) : _box = ob.store.box<McpConfigStorage>();

  final ObjectBox ob;
  final Box<McpConfigStorage> _box;

  McpConfigModel read() {
    final row = _box.get(1);
    if (row == null || row.configJson.trim().isEmpty) return const McpConfigModel();
    try {
      final decoded = jsonDecode(row.configJson);
      if (decoded is Map) {
        return McpConfigModel.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return const McpConfigModel();
  }

  void save(McpConfigModel config) {
    final row = _box.get(1) ?? McpConfigStorage();
    row.configJson = jsonEncode(config.toJson());
    _box.put(row);
  }
}

@Riverpod(keepAlive: true)
McpConfigRepo mcpConfigRepo(Ref ref) {
  final ob = ref.watch(objectboxProvider);
  return McpConfigRepo(ob);
}
