import 'dart:async';
import 'dart:convert';

import 'package:freezed_annotation/freezed_annotation.dart';

import 'programs.dart';
import 'protocol.dart';
import 'transport.dart';

part 'script_runner.freezed.dart';
part 'script_runner.g.dart';

/// Pauses/resumes a run's timeout while a host call waits for the user.
class ScriptCallControl {
  ScriptCallControl(this._deadline);

  final _RunDeadline _deadline;

  void pauseTimeout() => _deadline.pause();

  void resumeTimeout() => _deadline.resume();

  bool get isCancelled => _deadline.cancelled || _deadline.expired;
}

/// Handles one host call from script code.
typedef ScriptHostCallHandler =
    Future<Object?> Function(
      String scope,
      String method,
      Map<String, Object?> params,
      ScriptCallControl control,
    );

/// Result of one script run.
@freezed
@JsonSerializable(explicitToJson: true, constructor: '_fromJson')
class ScriptRunResult with _$ScriptRunResult {
  const ScriptRunResult.ok(this.value)
    : ok = true,
      error = null,
      errorCode = null,
      cancelled = false,
      timedOut = false;

  const ScriptRunResult.failed(
    this.error, {
    this.errorCode = 'script_error',
    this.cancelled = false,
    this.timedOut = false,
  }) : ok = false,
       value = null;

  const ScriptRunResult._fromJson({
    required this.ok,
    this.value,
    this.error,
    this.errorCode,
    this.cancelled = false,
    this.timedOut = false,
  });

  @override
  final bool ok;

  @override
  @JsonKey(includeIfNull: false)
  final Object? value;

  @override
  @JsonKey(includeIfNull: false)
  final String? error;

  @override
  @JsonKey(includeIfNull: false)
  final String? errorCode;

  @override
  @JsonKey(includeIfNull: false, toJson: _trueFlagToJson)
  final bool cancelled;

  @override
  @JsonKey(includeIfNull: false, toJson: _trueFlagToJson)
  final bool timedOut;

  @JsonKey(includeFromJson: false, includeToJson: false)
  bool get isOk => ok;

  @JsonKey(includeFromJson: false, includeToJson: false)
  bool get isFailed => !ok;

  @JsonKey(includeFromJson: false, includeToJson: false)
  String get message => error ?? '';

  factory ScriptRunResult.fromJson(Map<String, dynamic> json) =>
      _$ScriptRunResultFromJson(json);

  Map<String, Object?> toJson() => _$ScriptRunResultToJson(this);
}

bool? _trueFlagToJson(bool value) => value ? true : null;

/// One run's active-time deadline.
class _RunDeadline {
  _RunDeadline(Duration timeout) : _remaining = timeout;

  Duration _remaining;
  final Stopwatch _watch = Stopwatch();
  bool _paused = false;
  bool cancelled = false;
  bool expired = false;
  void Function(Duration)? _onPause;
  void Function(Duration)? _onResume;

  Duration get remaining {
    final elapsed = _watch.elapsed;
    final left = _remaining - elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  void start() {
    _watch.start();
  }

  void pause() {
    if (_paused || expired || cancelled) return;
    _remaining = remaining;
    _watch.stop();
    _watch.reset();
    _paused = true;
    _onPause?.call(_remaining);
  }

  void resume() {
    if (!_paused || expired || cancelled) return;
    _paused = false;
    _watch.start();
    _onResume?.call(remaining);
  }

  void cancel() {
    if (cancelled) return;
    cancelled = true;
  }

  void dispose() {
    _watch.stop();
  }
}

class _ActiveRun {
  _ActiveRun(this.scope, this.deadline, this.resultCompleter);

  final String scope;
  final _RunDeadline deadline;
  final Completer<void> resultCompleter;
}

/// Runs scripts one at a time per runner, on a worker it owns.
class ScriptRunner {
  ScriptRunner({
    required this.openTransport,
    required this.onCall,
    this.timeout = const Duration(seconds: 30),
  });

  final ScriptTransport Function() openTransport;
  final ScriptHostCallHandler onCall;
  final Duration timeout;

  ScriptTransport? _transport;
  Future<ScriptTransport>? _starting;
  final Set<String> _live = {};
  final Map<String, _RunDeadline> _deadlines = {};
  final Map<String, _ActiveRun> _active = {};
  int _nextScope = 0;

  bool get isBusy => _live.isNotEmpty;

  Future<ScriptRunResult> run(
    String source, {
    Map<String, Object?> args = const {},
  }) async {
    final ScriptTransport transport;
    try {
      transport = await _ensure();
    } on RpcException catch (error) {
      return ScriptRunResult.failed(
        error.message,
        errorCode: 'worker_unavailable',
      );
    }
    final scope = 'run-${++_nextScope}';
    try {
      await transport.request(WorkerMethod.open, params: {'scope': scope});
    } on RpcException catch (error) {
      return ScriptRunResult.failed(
        error.message,
        errorCode: 'worker_unavailable',
      );
    }
    final deadline = _RunDeadline(timeout);
    final deadlineCompleter = Completer<void>();
    deadline._onPause = (_) {};
    deadline._onResume = (_) {};
    deadline.start();
    _deadlines[scope] = deadline;
    _active[scope] = _ActiveRun(scope, deadline, deadlineCompleter);
    _live.add(scope);
    final stopwatch = Timer.periodic(const Duration(milliseconds: 20), (_) {
      if (deadline.expired || deadline.cancelled) return;
      if (deadline.remaining <= Duration.zero) {
        deadline.expired = true;
        if (!deadlineCompleter.isCompleted) {
          deadlineCompleter.completeError(
            const RpcException(RpcErrorCode.timeout, 'the script timed out'),
          );
        }
      }
    });

    try {
      await _evaluate(
        transport,
        scope,
        'globalThis.args = ${jsonEncode(args)};',
        deadline,
        deadlineCompleter,
      );
      final programs = sandboxPrograms(source);
      for (var i = 0; i < programs.length; i++) {
        final Object? value;
        try {
          value = await _evaluate(
            transport,
            scope,
            programs[i],
            deadline,
            deadlineCompleter,
          );
        } on RpcException catch (error) {
          final retry =
              i + 1 < programs.length &&
              error.message.startsWith('SyntaxError');
          if (retry) continue;
          rethrow;
        }
        final failure = sandboxFailure(value);
        if (failure != null) {
          return ScriptRunResult.failed(
            failure.message,
            errorCode: failure.code,
          );
        }
        return ScriptRunResult.ok(sandboxValue(value));
      }
      return const ScriptRunResult.failed(
        'the script did not run',
        errorCode: 'script_error',
      );
    } on RpcException catch (error) {
      if (deadline.expired || error.code == RpcErrorCode.timeout) {
        await reset();
        return const ScriptRunResult.failed(
          'the script timed out',
          errorCode: 'timeout',
          timedOut: true,
        );
      }
      if (deadline.cancelled || error.code == RpcErrorCode.cancelled) {
        return const ScriptRunResult.failed(
          'the script was stopped',
          errorCode: 'cancelled',
          cancelled: true,
        );
      }
      if (!_live.contains(scope)) {
        return const ScriptRunResult.failed(
          'the script was stopped',
          errorCode: 'cancelled',
          cancelled: true,
        );
      }
      return ScriptRunResult.failed(error.message, errorCode: 'script_error');
    } finally {
      stopwatch.cancel();
      deadline.dispose();
      _live.remove(scope);
      _deadlines.remove(scope);
      _active.remove(scope);
      if (identical(_transport, transport) && transport.isAlive) {
        try {
          await transport.request(WorkerMethod.close, params: {'scope': scope});
        } on RpcException {
          // The worker went away while the run was closing; nothing to free.
        }
      }
    }
  }

  Future<Object?> _evaluate(
    ScriptTransport transport,
    String scope,
    String source,
    _RunDeadline deadline,
    Completer<void> deadlineCompleter,
  ) {
    final result = Completer<Object?>();
    final request = transport
        .request(WorkerMethod.eval, params: {'scope': scope, 'source': source})
        .then(
          result.complete,
          onError: (Object error, StackTrace stack) {
            if (!result.isCompleted) result.completeError(error, stack);
          },
        );
    deadlineCompleter.future.catchError((Object error, StackTrace stack) {
      if (!result.isCompleted) result.completeError(error, stack);
      return null;
    });
    if (deadline.cancelled && !result.isCompleted) {
      result.completeError(
        const RpcException(RpcErrorCode.cancelled, 'the script was stopped'),
      );
    }
    // Attach a handler so closing the transport does not surface as an unhandled error.
    request.catchError((_) {});
    return result.future.then((value) => replyValue(value));
  }

  Object? replyValue(Object? reply) => reply is Map ? reply['value'] : reply;

  /// Refuses calls from a run the host has stopped waiting for.
  Future<Object?> _serve(
    String scope,
    String method,
    Map<String, Object?> params,
  ) {
    if (!_live.contains(scope)) {
      throw const RpcException(
        RpcErrorCode.cancelled,
        'this script is no longer running',
      );
    }
    final deadline = _deadlines[scope];
    final control = ScriptCallControl(deadline ?? _RunDeadline(Duration.zero));
    return onCall(scope, method, params, control).then((result) {
      if (!_live.contains(scope) || control.isCancelled) {
        throw const RpcException(
          RpcErrorCode.cancelled,
          'this script is no longer running',
        );
      }
      return result;
    });
  }

  Future<ScriptTransport> _ensure() {
    final current = _transport;
    if (current != null && current.isAlive) return Future.value(current);
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  Future<ScriptTransport> _start() async {
    final previous = _transport;
    _transport = null;
    if (previous != null) await previous.dispose(immediate: true);
    final transport = openTransport();
    await transport.start(_serve);
    _transport = transport;
    return transport;
  }

  /// Drops the worker and every run on it. The next [run] starts another.
  Future<void> reset() async {
    for (final deadline in _deadlines.values) {
      deadline.cancel();
    }
    _live.clear();
    final transport = _transport;
    _transport = null;
    if (transport != null) await transport.dispose(immediate: true);
  }

  Future<void> dispose() => reset();
}
