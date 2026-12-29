import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:client/models/ai_session.dart';
import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/repositories/ai/mcp.dart';
import 'package:client/repositories/ai/permission.dart';
import 'package:js_sandbox/js_sandbox.dart';
import 'package:client/services/ai/agent.dart';
import 'package:client/services/ai/db_session.dart';
import 'package:client/services/instances/instances.dart';
import 'package:client/services/ai/tools.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

part 'mcp.g.dart';

const String mcpServerName = 'openhare';
const AISessionId mcpSessionId = AISessionId(value: -1);

/// Local loopback MCP HTTP server backed by a hidden AI session.
///
/// The external MCP surface exposes tools marked [AITool.exposeToMcp];
/// database sessions, query ids and result stores stay inside the hidden AI
/// session and are never visible over MCP.
@Riverpod(keepAlive: true)
class McpService extends _$McpService {
  HttpServer? _server;
  String? _error;
  Future<void> _operation = Future<void>.value();

  @override
  int build() {
    ref.onDispose(() {
      unawaited(_closeServer());
    });
    return 0;
  }

  McpConfigRepo get _repo => ref.read(mcpConfigRepoProvider);

  McpConfigModel get config => _repo.read();

  bool get isRunning => _server != null;

  String? get error => _error;

  int get port => _server?.port ?? config.port;

  String get url => 'http://127.0.0.1:$port/mcp';

  void _notify() => state++;

  Future<T> _serialized<T>(Future<T> Function() action) {
    final previous = _operation;
    final completer = Completer<T>();
    _operation = previous.catchError((_) {}).then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  Future<void> initialize() => _serialized(() async {
    final current = config;
    if (current.enabled) {
      await _startServer(current);
    }
  });

  Future<void> updateConfig(McpConfigModel next) => _serialized(() async {
    final previous = config;
    var normalized = next;
    if (normalized.token.trim().isEmpty) {
      normalized = normalized.copyWith(token: const Uuid().v4());
    }
    _repo.save(normalized);
    if (normalized.enabled) {
      if (_server == null || previous.port != normalized.port || !isRunning) {
        await _closeServer();
        await _startServer(normalized);
      }
    } else {
      await _disposeSessionResources();
      await _closeServer();
    }
    _notify();
  });

  Future<void> setEnabled(bool enabled) {
    final current = config;
    return updateConfig(
      current.copyWith(
        enabled: enabled,
        token: current.token.trim().isEmpty ? const Uuid().v4() : current.token,
      ),
    );
  }

  Future<void> _startServer(McpConfigModel current) async {
    _error = null;
    final activeConfig = current.copyWith(
      token: current.token.trim().isEmpty ? const Uuid().v4() : current.token,
    );
    _repo.save(activeConfig);
    final port = activeConfig.port.clamp(1, 65535);
    try {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
      _server = server;
      server.listen((request) {
        unawaited(_handleRequest(request));
      });
      _notify();
    } catch (error) {
      _error = '$error';
      _notify();
    }
  }

  Future<void> _disposeSessionResources() async {
    await ref.read(aIAgentServiceProvider.notifier).disposeSessionResources(mcpSessionId);
  }

  Future<void> _closeServer() async {
    final server = _server;
    _server = null;
    if (server != null) {
      await server.close(force: true);
    }
    _notify();
  }

  Future<void> shutdown() => _serialized(() async {
    await _disposeSessionResources();
    await _closeServer();
  });

  Future<void> _handleRequest(HttpRequest request) async {
    final response = request.response;
    try {
      _cors(response);
      if (request.method == 'OPTIONS') {
        response.statusCode = HttpStatus.noContent;
        return;
      }
      if (request.uri.path != '/mcp') {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      final peer = request.connectionInfo?.remoteAddress.address ?? '';
      if (!_isLoopback(peer)) {
        response.statusCode = HttpStatus.forbidden;
        return;
      }
      final token = config.token;
      if (token.isEmpty || request.headers.value(HttpHeaders.authorizationHeader) != 'Bearer $token') {
        response.statusCode = HttpStatus.unauthorized;
        return;
      }
      if (request.method != 'POST') {
        response.statusCode = HttpStatus.methodNotAllowed;
        return;
      }
      final body = await utf8.decoder.bind(request).join();
      Object? decoded;
      try {
        decoded = jsonDecode(body);
      } on FormatException {
        response.statusCode = HttpStatus.badRequest;
        return;
      }
      if (decoded is! Map) {
        response.statusCode = HttpStatus.badRequest;
        return;
      }
      final message = Map<String, Object?>.from(decoded);
      final reply = await _handleRpc(message);
      if (reply == null) {
        response.statusCode = HttpStatus.accepted;
        response.headers.contentLength = 0;
        return;
      }
      final bytes = utf8.encode(jsonEncode(reply));
      response.statusCode = HttpStatus.ok;
      response.headers.contentType = ContentType.json;
      response.headers.contentLength = bytes.length;
      response.add(bytes);
    } catch (error) {
      try {
        final bytes = utf8.encode('$error');
        response.statusCode = HttpStatus.internalServerError;
        response.headers.contentType = ContentType.text;
        response.headers.contentLength = bytes.length;
        response.add(bytes);
      } catch (_) {}
    } finally {
      try {
        await response.close();
      } catch (_) {}
    }
  }

  bool _isLoopback(String address) {
    final normalized = address.startsWith('::ffff:') ? address.substring(7) : address;
    return normalized == '127.0.0.1' || normalized == '::1' || address == 'localhost';
  }

  void _cors(HttpResponse response) {
    response.headers
      ..set('Access-Control-Allow-Origin', '*')
      ..set('Access-Control-Allow-Headers', 'Authorization, Content-Type, Mcp-Session-Id, MCP-Protocol-Version')
      ..set('Access-Control-Allow-Methods', 'POST, OPTIONS');
  }

  Future<Map<String, Object?>?> _handleRpc(Map<String, Object?> message) async {
    final rawId = message['id'];
    final id = rawId is num || rawId is String ? rawId : null;
    final method = message['method'];
    if (method is! String) {
      if (id == null) return null;
      return _rpcError(id, -32600, 'Invalid Request');
    }
    if (id == null) {
      // Notifications (for example notifications/initialized) have no reply.
      return null;
    }
    final params = message['params'] is Map
        ? Map<String, Object?>.from(message['params'] as Map)
        : const <String, Object?>{};
    switch (method) {
      case 'initialize':
        return _rpcResult(id, {
          'protocolVersion': '2024-11-05',
          'capabilities': {'tools': <String, Object?>{}},
          'serverInfo': {'name': mcpServerName, 'version': '0.14.0'},
        });
      case 'ping':
        return _rpcResult(id, const {});
      case 'tools/list':
        return _rpcResult(id, {
          'tools': [
            for (final tool in kAITools)
              if (tool.exposeToMcp)
                {
                  'name': tool.name,
                  'description': tool.definition.description,
                  'inputSchema': tool.definition.parameters,
                },
          ],
        });
      case 'tools/call':
        return _rpcResult(id, await _callTool(params));
      default:
        return _rpcError(id, -32601, 'Unknown method: $method');
    }
  }

  Map<String, Object?> _toolContent(Map<String, Object?> payload, {required bool isError}) {
    return {
      'content': [
        {'type': 'text', 'text': jsonEncode(payload)},
      ],
      'isError': isError,
    };
  }

  Future<Map<String, Object?>> _callTool(Map<String, Object?> params) async {
    final name = '${params['name'] ?? ''}'.trim();
    final arguments = params['arguments'] is Map
        ? Map<String, Object?>.from(params['arguments'] as Map)
        : const <String, Object?>{};
    final tool = kAITools.where((item) => item.name == name && item.exposeToMcp).firstOrNull;
    if (tool == null) {
      return _toolContent(
        {'ok': false, 'errorCode': 'unknown_tool', 'error': 'Unknown tool: $name'},
        isError: true,
      );
    }
    try {
      final value = await executeAITool(
        tools: kAITools,
        name: name,
        params: arguments,
        sessionId: mcpSessionId,
        permissions: config.permissions,
        permissionMode: AIPermissionMode.headless,
        runScript: (source) => ref.read(aIAgentServiceProvider.notifier).runScript(mcpSessionId, source),
        dbSessions: ref.read(aIDBSessionsServiceProvider.notifier),
        instances: ref.read(instancesServicesProvider.notifier),
        permissionRepo: ref.read(aiPermissionRepoProvider),
      );
      final payload = tool.toMcpResult(value);
      return _toolContent(payload, isError: payload['ok'] == false);
    } on ScriptCallException catch (error) {
      return _toolContent(
        {
          'ok': false,
          'error': error.message,
          'errorCode': error.code,
          if (error.data != null) 'data': error.data,
        },
        isError: true,
      );
    } catch (error) {
      return _toolContent(
        {'ok': false, 'error': '$error', 'errorCode': 'tool_failed'},
        isError: true,
      );
    }
  }

  Map<String, Object?> _rpcResult(Object id, Object? result) => {
    'jsonrpc': '2.0',
    'id': id,
    'result': result,
  };

  Map<String, Object?> _rpcError(Object id, int code, String message) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };
}
