import 'dart:async';
import 'dart:convert';

import 'bootstrap.dart';
import 'engine_registry.dart';
import 'js_engine.dart';
import 'protocol.dart';

/// Runs scripts. Lives on the worker isolate; never touches Flutter.
class ScriptRuntime {
  ScriptRuntime({
    JsEngineFactory? createEngine,
    EngineRegistry? engines,
    required this.callHost,
    this.runtime = EngineRuntimes.defaultRuntime,
    this.hostVersion = '0.1.0',
    this.memoryLimit = 64 * 1024 * 1024,
    this.stackSize = 1024 * 1024,
  }) : _createEngine = createEngine,
       _engines = engines {
    if (_createEngine == null && _engines == null) {
      throw ArgumentError('ScriptRuntime needs createEngine or engines');
    }
  }

  final JsEngineFactory? _createEngine;
  final EngineRegistry? _engines;
  final String runtime;

  final Future<Object?> Function(
    String scope,
    String method,
    Map<String, Object?> params,
  )
  callHost;

  final String hostVersion;
  final int memoryLimit;
  final int stackSize;

  final Map<String, JsEngine> _scopes = {};
  final Set<String> _cancelled = {};

  Iterable<String> get openScopes => _scopes.keys;

  Future<Object?> handle(RpcRequest request) async {
    switch (request.method) {
      case WorkerMethod.open:
        return open(_requireString(request.params, 'scope'));
      case WorkerMethod.eval:
        return evaluate(
          _requireString(request.params, 'scope'),
          _requireString(request.params, 'source'),
        );
      case WorkerMethod.close:
        return close(_requireString(request.params, 'scope'));
      case WorkerMethod.cancel:
        cancel(_requireString(request.params, 'scope'));
        return null;
      case WorkerMethod.ping:
        return {'scopes': _scopes.keys.toList()};
      default:
        throw RpcException(
          RpcErrorCode.methodNotFound,
          'the script worker does not handle "${request.method}"',
        );
    }
  }

  Map<String, Object?> open(String scope) {
    if (_scopes.containsKey(scope)) {
      throw RpcException(RpcErrorCode.invalidParams, '$scope is already open');
    }
    final JsEngine engine;
    try {
      engine = _openEngine();
    } on JsException catch (error) {
      throw RpcException(RpcErrorCode.scriptError, error.message);
    }
    try {
      engine.defineFunction(
        BootstrapGlobals.rpc,
        (String method, String paramsJson) =>
            _serveFromScript(scope, method, paramsJson),
      );
      engine.evaluate(
        buildSandboxBootstrapScript(hostVersion: hostVersion),
        name: 'openhare/bootstrap.js',
      );
    } on JsException catch (error) {
      engine.dispose();
      throw RpcException(
        RpcErrorCode.scriptError,
        'the script prelude failed: ${error.message}',
        data: {'stack': error.stack},
      );
    }
    _scopes[scope] = engine;
    return {'scope': scope};
  }

  Future<Map<String, Object?>> evaluate(String scope, String source) async {
    final engine = _require(scope);
    try {
      final value = await _maybeAwait(
        engine.evaluate(source, name: '$scope/<script>'),
      );
      return {'value': _jsonSafe(value)};
    } on JsException catch (error) {
      throw RpcException(
        RpcErrorCode.scriptError,
        error.message,
        data: {'stack': error.stack},
      );
    }
  }

  Map<String, Object?> close(String scope) {
    _cancelled.remove(scope);
    final engine = _scopes.remove(scope);
    engine?.dispose();
    return {'scope': scope, 'closed': engine != null};
  }

  void cancel(String scope) {
    if (!_scopes.containsKey(scope)) return;
    _cancelled.add(scope);
    _scopes[scope]!.requestInterrupt();
  }

  void disposeAll() {
    for (final scope in _scopes.keys.toList()) {
      close(scope);
    }
  }

  JsEngine _openEngine() {
    final engines = _engines;
    if (engines != null) {
      return engines.create(
        runtime,
        memoryLimit: memoryLimit,
        stackSize: stackSize,
      );
    }
    return _createEngine!(memoryLimit: memoryLimit, stackSize: stackSize);
  }

  Future<String> _serveFromScript(
    String scope,
    String method,
    String paramsJson,
  ) async {
    try {
      if (_cancelled.contains(scope)) {
        throw const ScriptCallException('cancelled', 'cancelled');
      }
      final decoded = paramsJson.isEmpty ? null : jsonDecode(paramsJson);
      final params = decoded is Map<String, Object?>
          ? decoded
          : const <String, Object?>{};
      final result = await callHost(scope, method, params);
      if (_cancelled.contains(scope)) {
        throw const ScriptCallException('cancelled', 'cancelled');
      }
      return jsonEncode(ScriptHostReply(result: _jsonSafe(result)).toJson());
    } on ScriptCallException catch (error) {
      return jsonEncode(
        ScriptHostReply(
          error: ScriptHostError(
            code: error.code,
            message: error.message,
            data: error.data == null ? null : _jsonSafe(error.data),
          ),
        ).toJson(),
      );
    } on RpcException catch (error) {
      final data = error.data;
      if (data is Map && data['scriptCode'] is String) {
        final scriptData = data['scriptData'];
        return jsonEncode(
          ScriptHostReply(
            error: ScriptHostError(
              code: data['scriptCode'] as String,
              message: error.message,
              data: scriptData == null ? null : _jsonSafe(scriptData),
            ),
          ).toJson(),
        );
      }
      return jsonEncode(
        ScriptHostReply(
          error: ScriptHostError(
            code: 'rpc_error_${error.code}',
            message: error.message,
          ),
        ).toJson(),
      );
    } catch (error) {
      return jsonEncode(
        ScriptHostReply(
          error: ScriptHostError(code: 'internal_error', message: '$error'),
        ).toJson(),
      );
    }
  }

  JsEngine _require(String scope) {
    final engine = _scopes[scope];
    if (engine == null) {
      throw RpcException(RpcErrorCode.invalidParams, '$scope is not open');
    }
    return engine;
  }

  static Future<Object?> _maybeAwait(Object? value) async =>
      value is Future ? await value : value;

  static Object? _jsonSafe(Object? value) {
    if (value == null || value is num || value is bool || value is String) {
      return value;
    }
    if (value is Map) {
      return {
        for (final entry in value.entries)
          '${entry.key}': _jsonSafe(entry.value),
      };
    }
    if (value is Iterable) {
      return [for (final item in value) _jsonSafe(item)];
    }
    return '$value';
  }

  static String _requireString(Map<String, Object?> params, String key) {
    final value = params[key];
    if (value is! String) {
      throw RpcException(RpcErrorCode.invalidParams, '"$key" must be a string');
    }
    return value;
  }
}
