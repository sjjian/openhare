import 'dart:async';
import 'dart:developer' as developer;
import 'dart:isolate';

import 'engine_registry.dart';
import 'js_engine.dart';
import 'protocol.dart';
import 'script_runtime.dart';

/// Serves a request a running script made of the application.
typedef ScriptCallHandler =
    Future<Object?> Function(
      String scope,
      String method,
      Map<String, Object?> params,
    );

/// A channel to the worker scripts run on.
abstract class ScriptTransport {
  Future<void> start(ScriptCallHandler onCall);

  Future<Object?> request(
    String method, {
    Map<String, Object?> params = const {},
    Duration? timeout,
  });

  void notify(String method, [Map<String, Object?> params = const {}]);

  bool get isAlive;

  Stream<String> get died;

  Future<void> dispose({bool immediate = false});
}

/// Runs the script runtime on the calling isolate.
class LocalTransport implements ScriptTransport {
  LocalTransport({JsEngineFactory? engineFactory, this.hostVersion = '0.1.0'})
    : engineFactory =
          engineFactory ??
          (({required int memoryLimit, required int stackSize}) =>
              ScriptedJsEngine());

  final JsEngineFactory engineFactory;
  final String hostVersion;

  late final ScriptRuntime runtime;
  final StreamController<String> _died = StreamController<String>.broadcast();
  final Completer<void> _closed = Completer<void>();
  bool _alive = false;

  @override
  Stream<String> get died => _died.stream;

  @override
  bool get isAlive => _alive;

  @override
  Future<void> start(ScriptCallHandler onCall) async {
    runtime = ScriptRuntime(
      createEngine: engineFactory,
      callHost: onCall,
      hostVersion: hostVersion,
    );
    _alive = true;
  }

  @override
  Future<Object?> request(
    String method, {
    Map<String, Object?> params = const {},
    Duration? timeout,
  }) {
    if (!_alive) {
      throw const RpcException(RpcErrorCode.workerDead, 'transport is closed');
    }
    final future = Future.any<Object?>([
      runtime.handle(RpcRequest(method: method, params: params, id: 0)),
      _closed.future.then<Object?>(
        (_) => throw const RpcException(
          RpcErrorCode.workerDead,
          'transport is closed',
        ),
      ),
    ]);
    if (timeout == null) return future;
    return future.timeout(
      timeout,
      onTimeout: () => throw RpcException(
        RpcErrorCode.timeout,
        '$method did not answer within ${timeout.inMilliseconds}ms',
      ),
    );
  }

  @override
  void notify(String method, [Map<String, Object?> params = const {}]) {
    if (!_alive) return;
    runtime.handle(RpcRequest(method: method, params: params));
  }

  @override
  Future<void> dispose({bool immediate = false}) async {
    if (!_alive) return;
    _alive = false;
    if (!_closed.isCompleted) _closed.complete();
    if (!immediate) runtime.disposeAll();
    await _died.close();
  }
}

/// Runs scripts on a dedicated isolate.
class IsolateTransport implements ScriptTransport {
  IsolateTransport({
    this.hostVersion = '0.1.0',
    this.runtime = EngineRuntimes.defaultRuntime,
    this.debugName = 'openhare.js_sandbox',
    this.startTimeout = const Duration(seconds: 10),
    this.onWorkerError,
  });

  final String hostVersion;
  final String runtime;
  final String debugName;
  final Duration startTimeout;
  final void Function(String message)? onWorkerError;

  Isolate? _isolate;
  SendPort? _toWorker;
  ReceivePort? _fromWorker;
  ReceivePort? _onExit;
  ReceivePort? _onError;
  RpcPeer? _peer;
  ScriptCallHandler? _onCall;
  final StreamController<String> _died = StreamController<String>.broadcast();
  bool _alive = false;

  @override
  Stream<String> get died => _died.stream;

  @override
  bool get isAlive => _alive;

  @override
  Future<void> start(ScriptCallHandler onCall) async {
    _onCall = onCall;
    final ready = Completer<SendPort>();
    final receive = ReceivePort();
    _fromWorker = receive;
    final onExit = ReceivePort();
    final onError = ReceivePort();
    _onExit = onExit;
    _onError = onError;
    onExit.listen((_) {
      if (!ready.isCompleted) {
        ready.completeError(
          const RpcException(
            RpcErrorCode.workerDead,
            'the script worker exited while starting',
          ),
        );
      }
      _handleDeath('the script worker exited');
    });
    onError.listen((error) {
      final message = error is List && error.isNotEmpty
          ? '${error.first}'
          : '$error';
      if (!ready.isCompleted) {
        ready.completeError(
          RpcException(
            RpcErrorCode.workerDead,
            'the script worker failed while starting: $message',
          ),
        );
        return;
      }
      _reportWorkerError(message);
    });

    receive.listen((message) {
      if (message is SendPort) {
        if (!ready.isCompleted) ready.complete(message);
        return;
      }
      if (message is Map) {
        _peer?.accept(Map<String, Object?>.from(message));
      }
    });

    try {
      _isolate = await Isolate.spawn(
        scriptWorkerMain,
        _WorkerBootstrap(receive.sendPort, hostVersion, runtime),
        debugName: debugName,
        onExit: onExit.sendPort,
        onError: onError.sendPort,
        errorsAreFatal: false,
      );
      _toWorker = await ready.future.timeout(
        startTimeout,
        onTimeout: () => throw RpcException(
          RpcErrorCode.workerDead,
          'the script worker did not start within ${startTimeout.inMilliseconds}ms',
        ),
      );
    } on RpcException {
      _teardown();
      rethrow;
    } catch (error) {
      _teardown();
      throw RpcException(
        RpcErrorCode.workerDead,
        'the script worker could not start: $error',
      );
    }
    _peer = RpcPeer(
      send: (message) => _toWorker?.send(message),
      handle: _serveWorkerRequest,
    );
    _alive = true;
  }

  Future<Object?> _serveWorkerRequest(RpcRequest request) async {
    final handler = _onCall;
    if (handler == null) {
      throw const RpcException(
        RpcErrorCode.internalError,
        'no host handler installed',
      );
    }
    final params = Map<String, Object?>.from(request.params);
    final scope = params.remove('scope');
    try {
      return await handler(
        scope is String ? scope : '',
        request.method,
        params,
      );
    } on ScriptCallException catch (error) {
      throw RpcException(
        RpcErrorCode.permissionDenied,
        error.message,
        data: {'scriptCode': error.code, 'scriptData': error.data},
      );
    }
  }

  void _reportWorkerError(String message) {
    final report = onWorkerError;
    if (report != null) {
      report(message);
    } else {
      developer.log(message, name: debugName);
    }
  }

  void _handleDeath(String reason) {
    if (!_alive) return;
    _alive = false;
    _peer?.close(const RpcError(RpcErrorCode.workerDead, 'worker died'));
    if (!_died.isClosed) _died.add(reason);
  }

  @override
  Future<Object?> request(
    String method, {
    Map<String, Object?> params = const {},
    Duration? timeout,
  }) {
    final peer = _peer;
    if (!_alive || peer == null) {
      throw const RpcException(
        RpcErrorCode.workerDead,
        'the script worker is not running',
      );
    }
    return peer.request(method, params: params, timeout: timeout);
  }

  @override
  void notify(String method, [Map<String, Object?> params = const {}]) {
    if (!_alive) return;
    _peer?.notify(method, params);
  }

  @override
  Future<void> dispose({bool immediate = false}) async {
    if (_isolate == null) return;
    if (!immediate && _alive) {
      try {
        await request(
          WorkerMethod.shutdown,
          timeout: const Duration(milliseconds: 500),
        );
      } catch (_) {}
    }
    _alive = false;
    _teardown();
    if (!_died.isClosed) await _died.close();
  }

  void _teardown() {
    _peer?.close();
    _peer = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _fromWorker?.close();
    _fromWorker = null;
    _onExit?.close();
    _onExit = null;
    _onError?.close();
    _onError = null;
    _toWorker = null;
  }
}

class _WorkerBootstrap {
  const _WorkerBootstrap(this.hostPort, this.hostVersion, this.runtime);

  final SendPort hostPort;
  final String hostVersion;
  final String runtime;
}

void scriptWorkerMain(Object? bootstrap) {
  if (bootstrap is! _WorkerBootstrap) return;
  final fromHost = ReceivePort();
  late final RpcPeer peer;
  late final ScriptRuntime runtime;

  peer = RpcPeer(
    send: bootstrap.hostPort.send,
    handle: (request) async {
      if (request.method == WorkerMethod.shutdown) {
        runtime.disposeAll();
        Future<void>.delayed(const Duration(milliseconds: 10), fromHost.close);
        return {'ok': true};
      }
      return runtime.handle(request);
    },
  );

  runtime = ScriptRuntime(
    engines: EngineRegistry.production(),
    runtime: bootstrap.runtime,
    hostVersion: bootstrap.hostVersion,
    callHost: (scope, method, params) =>
        peer.request(method, params: {...params, 'scope': scope}),
  );

  fromHost.listen((message) {
    if (message is Map) peer.accept(Map<String, Object?>.from(message));
  });
  bootstrap.hostPort.send(fromHost.sendPort);
}
