import 'dart:async';

import 'package:client/models/ai_chat.dart';
import 'package:client/models/ai_chat_permission.dart';
import 'package:client/models/instances.dart';
import 'package:client/models/sessions.dart';
import 'package:client/models/sql_result_detail.dart';
import 'package:client/repositories/ai/db_session.dart';
import 'package:client/repositories/ai/permission.dart';
import 'package:client/repositories/instances/instances.dart';
import 'package:db_driver/db_driver.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:sql_parser/parser.dart';
import 'package:js_sandbox/js_sandbox.dart';

part 'tool_api.g.dart';

class _ToolContext {
  const _ToolContext(this.sessionId);

  final AIChatSessionId sessionId;
}

class _ToolDescriptor {
  const _ToolDescriptor({
    required this.name,
    required this.action,
    required this.signature,
    required this.description,
    required this.handler,
  });

  final String name;
  final AIChatPermissionAction action;
  final String signature;
  final String description;
  final Future<Object?> Function(_ToolContext context, Map<String, Object?> params) handler;
}

String _requireString(Map<String, Object?> params, String key) {
  final value = params[key];
  if (value is String && value.trim().isNotEmpty) return value.trim();
  throw ScriptCallException('invalid_arguments', '"$key" is required and must be a non-empty string.');
}

String? _optionalString(Map<String, Object?> params, String key) {
  final value = params[key];
  if (value == null) return null;
  final text = '$value'.trim();
  return text.isEmpty ? null : text;
}

SessionId _requireSessionId(Map<String, Object?> params) {
  return SessionId(value: _intParam(params, 'sessionId'));
}

SessionId? _optionalSessionId(Map<String, Object?> params) {
  final raw = params['sessionId'];
  if (raw == null) return null;
  final text = '$raw'.trim();
  if (text.isEmpty) return null;
  final parsed = int.tryParse(text);
  if (parsed == null) {
    throw const ScriptCallException('invalid_arguments', '"sessionId" must be an integer.');
  }
  return SessionId(value: parsed);
}

int _requireQueryId(Map<String, Object?> params) {
  return _intParam(params, 'queryId');
}

int _intParam(Map<String, Object?> params, String key, {int? fallback}) {
  final value = params[key];
  if (value == null) {
    if (fallback != null) return fallback;
    throw ScriptCallException('invalid_arguments', '"$key" must be a number.');
  }
  if (value is num) return value.toInt();
  final parsed = int.tryParse('$value');
  if (parsed == null) {
    throw ScriptCallException('invalid_arguments', '"$key" must be a number.');
  }
  return parsed;
}

@Riverpod(keepAlive: true)
AIChatToolRepo aiChatToolRepo(Ref ref) {
  return AIChatToolRepoImpl(ref);
}

/// Registry of business capabilities callable as agent tools.
///
/// Configuration, settings, MCP and permission APIs are deliberately never
/// registered here.
class AIChatToolRepoImpl implements AIChatToolRepo {
  AIChatToolRepoImpl(this.ref) {
    _registerDbSessions();
    _registerDbQueries();
    _registerInstances();
  }

  final Ref ref;
  final Map<String, _ToolDescriptor> _tools = {};

  AIChatDbSessionsRepo get _dbSessions => ref.read(aiChatDbSessionsRepoProvider);

  InstanceRepo get _instances => ref.read(instanceRepoProvider);

  @override
  List<AIChatToolDescriptorModel> get tools => [
    for (final tool in _tools.values)
      AIChatToolDescriptorModel(
        name: tool.name,
        signature: tool.signature,
        description: tool.description,
        resolvePermissionAction: (sessionId, params) {
          if (tool.name == 'queries_run') return _sqlAction(sessionId, params);
          return tool.action;
        },
      ),
  ];

  void _add(_ToolDescriptor descriptor) {
    _tools[descriptor.name] = descriptor;
  }

  @override
  Future<Object?> invoke({
    required AIChatSessionId sessionId,
    required String name,
    required Map<String, Object?> params,
  }) async {
    final descriptor = _tools[name];
    if (descriptor == null) {
      throw ScriptCallException(
        'method_not_found',
        'Unknown tool: $name. Available: ${_tools.keys.join(', ')}',
      );
    }
    try {
      return await descriptor.handler(_ToolContext(sessionId), params);
    } on ScriptCallException {
      rethrow;
    } on AIChatDbException catch (error) {
      throw ScriptCallException(error.code, error.message, data: error.data);
    } catch (error) {
      throw ScriptCallException('internal_error', '$error');
    }
  }

  AIChatPermissionAction _sqlAction(AIChatSessionId sessionId, Map<String, Object?> params) {
    final sql = '${params['sql'] ?? ''}';
    var dialect = DialectType.mysql;
    try {
      final dbSessionId = _optionalSessionId(params);
      if (dbSessionId != null) {
        final session = _dbSessions.getDbSession(sessionId, dbSessionId);
        if (session != null) dialect = session.dbType.dialectType;
      }
    } catch (_) {}
    return classifySqlAction(sql, dialect);
  }

  InstanceModel? _findInstance(Object? raw) {
    if (raw == null) return null;
    if (raw is num) return _instances.getInstanceById(InstanceId(value: raw.toInt()));
    final text = '$raw'.trim();
    if (text.isEmpty) return null;
    final numeric = int.tryParse(text);
    if (numeric != null) return _instances.getInstanceById(InstanceId(value: numeric));
    return _instances.getInstanceByName(text);
  }

  Map<String, Object?> _sessionJson(AIChatDbSessionModel session) => {
    'sessionId': session.id.value,
    'instanceId': session.instanceId.value,
    'instance': session.instanceName,
    'dbType': session.dbType.name,
    'schema': session.schema?.toString(),
    'state': session.state.name,
    'error': session.error,
  };

  Map<String, Object?> _queryJson(SQLResultDetailModel query) {
    final data = query.data;
    return {
      'queryId': query.resultId.value,
      'sessionId': query.resultId.sessionId.value,
      'sql': query.query ?? '',
      'state': query.state.name,
      if (query.executeTime != null) 'executeTimeMs': query.executeTime!.inMilliseconds,
      if (query.error != null) 'error': query.error,
      if (query.errorCode != null) 'errorCode': query.errorCode,
      if (data != null) 'affectedRows': data.affectedRows.toString(),
      'columns': [
        for (final column in data?.columns ?? const <BaseQueryColumn>[])
          {'name': column.name, 'type': column.dataType().name},
      ],
      'rowCount': data?.rows.length ?? 0,
    };
  }

  Map<String, Object?> _sanitizedInstance(InstanceModel instance) => {
    'id': instance.id.value,
    'name': instance.name,
    'dbType': instance.dbType.name,
    'desc': instance.desc,
    'user': instance.user,
    'target': instance.target.toString(),
    ...instance.target.when(
      network: (host, port) => {'host': host, 'port': port},
      dbFile: (file) => {'file': file},
    ),
    'custom': instance.custom,
    'initQueries': instance.initQuerys,
    'activeSchemas': [for (final schema in instance.activeSchemas) schema.toString()],
  };

  void _registerDbSessions() {
    _add(
      _ToolDescriptor(
        name: 'sessions_list',
        action: AIChatPermissionAction.read,
        signature: 'sessions_list()',
        description: 'List database sessions opened in this AI chat session.',
        handler: (context, params) async {
          final sessions = [
            for (final session in _dbSessions.getDbSessions(context.sessionId)) _sessionJson(session),
          ];
          return {'sessions': sessions};
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'sessions_get',
        action: AIChatPermissionAction.read,
        signature: 'sessions_get(sessionId)',
        description: 'Get one database session by id.',
        handler: (context, params) async {
          final sessionId = _requireSessionId(params);
          final session = _dbSessions.getDbSession(context.sessionId, sessionId);
          if (session == null) {
            throw ScriptCallException('session_not_found', 'Unknown database session: ${sessionId.value}');
          }
          return _sessionJson(session);
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'sessions_open',
        action: AIChatPermissionAction.read,
        signature: 'sessions_open({instance, schema?})',
        description:
            'Open a database session for a saved instance in this AI chat session. `instance` accepts a name or id.',
        handler: (context, params) async {
          final rawInstance = params['instance'];
          if (rawInstance == null || '$rawInstance'.trim().isEmpty) {
            throw const ScriptCallException('invalid_arguments', '"instance" is required.');
          }
          final instance = _findInstance(rawInstance);
          if (instance == null) {
            throw ScriptCallException('instance_not_found', 'Database instance not found: $rawInstance');
          }
          final schemaText = _optionalString(params, 'schema');
          try {
            final session = await _dbSessions.openSession(
              context.sessionId,
              instance: instance,
              schema: schemaText == null ? null : DatabaseRef.fromString(schemaText),
            );
            return _sessionJson(session);
          } on AIChatDbException catch (error) {
            throw ScriptCallException(error.code, error.message, data: error.data);
          }
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'sessions_close',
        action: AIChatPermissionAction.read,
        signature: 'sessions_close(sessionId)',
        description: 'Close a database session.',
        handler: (context, params) async {
          final sessionId = _requireSessionId(params);
          try {
            await _dbSessions.closeSession(context.sessionId, sessionId);
            return {'sessionId': sessionId.value, 'closed': true};
          } on AIChatDbException catch (error) {
            throw ScriptCallException(error.code, error.message, data: error.data);
          }
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'sessions_setSchema',
        action: AIChatPermissionAction.update,
        signature: 'sessions_setSchema(sessionId, schema)',
        description: 'Switch the current schema/database of a database session.',
        handler: (context, params) async {
          final sessionId = _requireSessionId(params);
          final schema = _requireString(params, 'schema');
          try {
            final session = await _dbSessions.setSessionSchema(context.sessionId, sessionId, schema);
            return _sessionJson(session);
          } on AIChatDbException catch (error) {
            throw ScriptCallException(error.code, error.message, data: error.data);
          }
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'sessions_listSchemas',
        action: AIChatPermissionAction.read,
        signature: 'sessions_listSchemas(sessionId)',
        description: 'List schemas/databases available on the instance of a database session.',
        handler: (context, params) async {
          final session = _sessionFor(context, params);
          final metadata = await _instances.getMetadata(session.instanceId);
          return {
            'sessionId': session.id.value,
            'instance': session.instanceName,
            'dbType': session.dbType.name,
            'version': metadata.version,
            'schemas': [for (final schema in metadata.schemas) schema.toString()],
          };
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'sessions_listTables',
        action: AIChatPermissionAction.read,
        signature: 'sessions_listTables(sessionId, {schema?})',
        description: 'List tables of a database session, optionally narrowed to a schema/database reference.',
        handler: (context, params) async {
          final session = _sessionFor(context, params);
          final schemaText = _optionalString(params, 'schema') ?? session.schema?.toString();
          final metadata = await _instances.getMetadata(session.instanceId);
          final roots = _metadataRoots(metadata, schemaText);
          if (schemaText != null && schemaText.trim().isNotEmpty && roots.isEmpty) {
            throw ScriptCallException('schema_not_found', 'Schema not found: $schemaText');
          }
          final tables = <Map<String, Object?>>[];
          void walk(MetaDataNode node, String? database, String? schema) {
            var db = database;
            var sc = schema;
            if (node.type == MetaType.database) db = node.value;
            if (node.type == MetaType.schema) sc = node.value;
            if (node.type == MetaType.table && tables.length < 500) {
              tables.add({
                'name': node.value,
                if (db != null) 'database': db,
                if (sc != null) 'schema': sc,
              });
            }
            for (final child in node.items ?? const <MetaDataNode>[]) {
              walk(child, db, sc);
            }
          }

          for (final root in roots) {
            walk(root, null, null);
          }
          return {
            'sessionId': session.id.value,
            'schema': schemaText,
            'tableCount': tables.length,
            'tables': tables,
          };
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'sessions_listColumns',
        action: AIChatPermissionAction.read,
        signature: 'sessions_listColumns(sessionId, table, {schema?})',
        description: 'List columns and data types of a table in a database session.',
        handler: (context, params) async {
          final session = _sessionFor(context, params);
          final tableName = _requireString(params, 'table');
          final schemaText = _optionalString(params, 'schema') ?? session.schema?.toString();
          final metadata = await _instances.getMetadata(session.instanceId);
          final roots = _metadataRoots(metadata, schemaText);
          MetaDataNode? tableNode;
          void find(MetaDataNode node) {
            if (tableNode != null) return;
            if (node.type == MetaType.table && node.value == tableName) {
              tableNode = node;
              return;
            }
            for (final child in node.items ?? const <MetaDataNode>[]) {
              find(child);
            }
          }

          for (final root in roots) {
            find(root);
            if (tableNode != null) break;
          }
          if (tableNode == null) {
            throw ScriptCallException('table_not_found', 'Table not found: $tableName');
          }
          final columns = <Map<String, Object?>>[];
          for (final child in tableNode!.items ?? const <MetaDataNode>[]) {
            if (child.type != MetaType.column) continue;
            final dataType =
                child.props[MetaDataPropType.dataType]?.value ??
                child.props[MetaDataPropType.dataTypeName]?.value ??
                '';
            columns.add({'name': child.value, 'data_type': '$dataType'});
          }
          return {
            'sessionId': session.id.value,
            'table': tableName,
            'schema': schemaText,
            'columns': columns,
          };
        },
      ),
    );
  }

  AIChatDbSessionModel _sessionFor(_ToolContext context, Map<String, Object?> params) {
    final sessionId = _requireSessionId(params);
    final session = _dbSessions.getDbSession(context.sessionId, sessionId);
    if (session == null) {
      throw ScriptCallException('session_not_found', 'Unknown database session: ${sessionId.value}');
    }
    return session;
  }

  List<MetaDataNode> _metadataRoots(InstanceMetadataModel metadata, String? schemaText) {
    final text = schemaText?.trim() ?? '';
    if (text.isEmpty) return metadata.metadata;
    final node = getNodeByDatabaseRef(metadata.metadata, DatabaseRef.fromString(text));
    if (node == null) return const [];
    return node.items ?? [node];
  }

  void _registerDbQueries() {
    _add(
      _ToolDescriptor(
        name: 'queries_run',
        action: AIChatPermissionAction.query,
        signature: 'queries_run({sessionId, sql})',
        description:
            'Submit SQL to a database session. Returns a queryId immediately; read status/result with that id. '
            'DQL is a query capability; writes/updates modify data and dangerous SQL is destructive.',
        handler: (context, params) async {
          final sessionId = _requireSessionId(params);
          final sql = _requireString(params, 'sql');
          try {
            final query = _dbSessions.runQuery(context.sessionId, sessionId, sql);
            return _queryJson(query);
          } on AIChatDbException catch (error) {
            throw ScriptCallException(error.code, error.message, data: error.data);
          }
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'queries_status',
        action: AIChatPermissionAction.read,
        signature: 'queries_status(queryId)',
        description: 'Get the current state of a query.',
        handler: (context, params) async {
          final queryId = _requireQueryId(params);
          try {
            return _queryJson(_dbSessions.queryOf(context.sessionId, queryId));
          } on AIChatDbException catch (error) {
            throw ScriptCallException(error.code, error.message, data: error.data);
          }
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'queries_wait',
        action: AIChatPermissionAction.read,
        signature: 'queries_wait(queryId, {timeoutMs?})',
        description: 'Wait until a query finishes or timeoutMs elapses; returns the query state.',
        handler: (context, params) async {
          final queryId = _requireQueryId(params);
          final timeoutMs = _intParam(params, 'timeoutMs', fallback: 30000);
          try {
            return _queryJson(await _dbSessions.waitQuery(context.sessionId, queryId, timeoutMs: timeoutMs));
          } on AIChatDbException catch (error) {
            throw ScriptCallException(error.code, error.message, data: error.data);
          }
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'queries_cancel',
        action: AIChatPermissionAction.read,
        signature: 'queries_cancel(queryId)',
        description: 'Cancel a queued or running query.',
        handler: (context, params) async {
          final queryId = _requireQueryId(params);
          try {
            _dbSessions.cancelQuery(context.sessionId, queryId);
            return _queryJson(_dbSessions.queryOf(context.sessionId, queryId));
          } on AIChatDbException catch (error) {
            throw ScriptCallException(error.code, error.message, data: error.data);
          }
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'queries_list',
        action: AIChatPermissionAction.read,
        signature: 'queries_list({sessionId?})',
        description: 'List queries, optionally filtered by database session.',
        handler: (context, params) async {
          final sessionId = _optionalSessionId(params);
          final queries = [
            for (final query in _dbSessions.listQueries(context.sessionId, dbSessionId: sessionId)) _queryJson(query),
          ];
          return {'queries': queries};
        },
      ),
    );
  }

  void _registerInstances() {
    _add(
      _ToolDescriptor(
        name: 'instances_list',
        action: AIChatPermissionAction.read,
        signature: 'instances_list()',
        description: 'List saved database instances (sensitive credentials are omitted).',
        handler: (context, params) async {
          final list = _instances.isntances('', pageNumber: 1, pageSize: 200).instances;
          return {
            'instances': [for (final instance in list) _sanitizedInstance(instance)],
          };
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'instances_get',
        action: AIChatPermissionAction.read,
        signature: 'instances_get(id)',
        description: 'Get one saved database instance by id or name (sensitive credentials are omitted).',
        handler: (context, params) async {
          final instance = _findInstance(params['id']);
          if (instance == null) {
            throw ScriptCallException('instance_not_found', 'Database instance not found: ${params['id']}');
          }
          return _sanitizedInstance(instance);
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'instances_refreshMetadata',
        action: AIChatPermissionAction.read,
        signature: 'instances_refreshMetadata(id)',
        description: 'Refresh and return the metadata summary of a saved database instance.',
        handler: (context, params) async {
          final instance = _findInstance(params['id']);
          if (instance == null) {
            throw ScriptCallException('instance_not_found', 'Database instance not found: ${params['id']}');
          }
          final service = _instances;
          try {
            await service.refreshMetadata(instance.id);
            final metadata = await service.getMetadata(instance.id);
            return {
              'instance': _sanitizedInstance(instance),
              'version': metadata.version,
              'schemas': [for (final schema in metadata.schemas) schema.toString()],
            };
          } catch (error) {
            throw ScriptCallException('metadata_failed', 'Failed to refresh metadata: $error');
          }
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'instances_create',
        action: AIChatPermissionAction.write,
        signature:
            'instances_create({name, dbType, host?, port?, file?, user?, password?, desc?, custom?, initQueries?})',
        description:
            'Create a saved database instance. Use `file` for file-based databases or `host`/`port` for network databases.',
        handler: (context, params) async {
          final name = _requireString(params, 'name');
          final dbTypeText = _requireString(params, 'dbType');
          DatabaseType? dbType;
          for (final item in DatabaseType.values) {
            if (item.name == dbTypeText) {
              dbType = item;
              break;
            }
          }
          if (dbType == null) {
            throw ScriptCallException(
              'invalid_arguments',
              'Unknown dbType "$dbTypeText". Expected one of: ${DatabaseType.values.map((e) => e.name).join(', ')}',
            );
          }
          final service = _instances;
          if (service.isInstanceExist(name)) {
            throw ScriptCallException('instance_exists', 'A database instance named "$name" already exists.');
          }
          final file = _optionalString(params, 'file');
          final host = _optionalString(params, 'host');
          final port = params['port'] == null ? null : _intParam(params, 'port');
          final target = file != null
              ? ConnectTarget.dbFile(dbFile: file)
              : ConnectTarget.network(host: host ?? '', port: port ?? 0);
          final custom = <String, String>{};
          final rawCustom = params['custom'];
          if (rawCustom is Map) {
            for (final entry in rawCustom.entries) {
              custom['${entry.key}'] = '${entry.value ?? ''}';
            }
          }
          final initQueries = _parseInitQueries(params['initQueries']);
          final now = DateTime.now();
          service.add(
            InstanceModel(
              id: const InstanceId(value: 0),
              dbType: dbType,
              name: name,
              target: target,
              sshTunnel: null,
              user: _optionalString(params, 'user') ?? '',
              password: _optionalString(params, 'password') ?? '',
              desc: _optionalString(params, 'desc') ?? '',
              custom: custom,
              initQuerys: initQueries,
              activeSchemas: const [],
              createdAt: now,
              latestOpenAt: now,
            ),
          );
          final created = service.getInstanceByName(name);
          if (created == null) {
            throw const ScriptCallException('internal_error', 'Failed to create database instance.');
          }
          return _sanitizedInstance(created);
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'instances_update',
        action: AIChatPermissionAction.update,
        signature: 'instances_update(id, patch)',
        description:
            'Update a saved database instance. Patch accepts name, host, port, file, user, password, desc, custom, initQueries.',
        handler: (context, params) async {
          final instance = _findInstance(params['id']);
          if (instance == null) {
            throw ScriptCallException('instance_not_found', 'Database instance not found: ${params['id']}');
          }
          final rawPatch = params['patch'];
          if (rawPatch is! Map) {
            throw const ScriptCallException('invalid_arguments', '"patch" must be an object.');
          }
          final patch = Map<String, Object?>.from(rawPatch);
          final service = _instances;
          final nextName = _optionalString(patch, 'name') ?? instance.name;
          if (nextName != instance.name && service.isInstanceExist(nextName)) {
            throw ScriptCallException('instance_exists', 'A database instance named "$nextName" already exists.');
          }
          var target = instance.target;
          final file = _optionalString(patch, 'file');
          final host = _optionalString(patch, 'host');
          final port = patch['port'] == null ? null : _intParam(patch, 'port');
          if (file != null) {
            target = ConnectTarget.dbFile(dbFile: file);
          } else if (host != null || port != null) {
            final existing = target.whenOrNull(
              network: (existingHost, existingPort) => (host: existingHost, port: existingPort),
            );
            target = ConnectTarget.network(
              host: host ?? existing?.host ?? '',
              port: port ?? existing?.port ?? 0,
            );
          }
          var custom = instance.custom;
          final rawCustom = patch['custom'];
          if (rawCustom is Map) {
            custom = {
              for (final entry in rawCustom.entries) '${entry.key}': '${entry.value ?? ''}',
            };
          }
          final initQueries = patch.containsKey('initQueries')
              ? _parseInitQueries(patch['initQueries'])
              : instance.initQuerys;
          final updated = instance.copyWith(
            name: nextName,
            target: target,
            user: _optionalString(patch, 'user') ?? instance.user,
            password: patch.containsKey('password') ? (patch['password']?.toString() ?? '') : instance.password,
            desc: _optionalString(patch, 'desc') ?? instance.desc,
            custom: custom,
            initQuerys: initQueries,
          );
          service.update(updated);
          return _sanitizedInstance(updated);
        },
      ),
    );
    _add(
      _ToolDescriptor(
        name: 'instances_delete',
        action: AIChatPermissionAction.delete,
        signature: 'instances_delete(id)',
        description: 'Delete a saved database instance and its database sessions.',
        handler: (context, params) async {
          final instance = _findInstance(params['id']);
          if (instance == null) {
            throw ScriptCallException('instance_not_found', 'Database instance not found: ${params['id']}');
          }
          _instances.delete(instance.id);
          return {'id': instance.id.value, 'deleted': true};
        },
      ),
    );
  }

  List<String> _parseInitQueries(Object? raw) {
    if (raw == null) return const [];
    if (raw is List) {
      return [
        for (final item in raw)
          if ('$item'.trim().isNotEmpty) '$item'.trim(),
      ];
    }
    final text = '$raw'.trim();
    if (text.isEmpty) return const [];
    return [
      for (final part in text.split(';'))
        if (part.trim().isNotEmpty) '${part.trim()};',
    ];
  }

  @override
  String documentation() {
    final buffer = StringBuffer();
    for (final tool in tools) {
      buffer.writeln('- ${tool.signature} — ${tool.description}');
    }
    return buffer.toString().trim();
  }
}
