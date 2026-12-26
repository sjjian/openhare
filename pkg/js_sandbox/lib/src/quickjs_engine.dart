import 'dart:async';

import 'package:quickjs_engine/js_eval_result.dart';
import 'package:quickjs_engine/quickjs/quickjs_runtime2.dart';

import 'js_engine.dart';

/// A [JsEngine] backed by QuickJS-NG.
class QuickJsEngine implements JsEngine {
  QuickJsEngine({
    int memoryLimit = defaultMemoryLimit,
    int stackSize = defaultStackSize,
  }) : _runtime = QuickJsRuntime2(
         memoryLimit: memoryLimit,
         stackSize: stackSize,
         hostPromiseRejectionHandler: _reportUnhandledRejection,
       ) {
    _portSubscription = _runtime.port.listen((_) => _drain());
  }

  static const int defaultMemoryLimit = 64 * 1024 * 1024;
  static const int defaultStackSize = 1024 * 1024;

  static JsEngine create({required int memoryLimit, required int stackSize}) =>
      QuickJsEngine(memoryLimit: memoryLimit, stackSize: stackSize);

  final QuickJsRuntime2 _runtime;
  late final StreamSubscription<dynamic> _portSubscription;

  JSInvokable? _globalSetter;
  JSInvokable? _globalCaller;
  bool _disposed = false;

  static void _reportUnhandledRejection(dynamic reason) {
    Zone.current.handleUncaughtError(
      JsException('unhandled promise rejection: $reason'),
      StackTrace.current,
    );
  }

  @override
  Object? evaluate(String source, {String name = '<script>'}) {
    _assertAlive();
    final JsEvalResult result;
    try {
      result = _runtime.evaluate(source, name: name);
    } on JSError catch (error) {
      throw JsException(error.message, stack: error.stack);
    }
    if (result.isError) {
      final raw = result.rawResult;
      if (raw is JSError) {
        throw JsException(raw.message, stack: raw.stack);
      }
      throw JsException(result.stringResult);
    }
    _drain();
    return result.rawResult;
  }

  @override
  void defineFunction(String name, Function callback) {
    _assertAlive();
    final setter = _globalSetter ??=
        _runtime.evaluate('(key, value) => { this[key] = value; }').rawResult
            as JSInvokable;
    _runtime.localContext['openhare.globalSetter'] = setter;
    setter.invoke([name, callback]);
  }

  @override
  Object? callGlobal(String name, List<Object?> args) {
    _assertAlive();
    final caller = _globalCaller ??=
        _runtime
                .evaluate(
                  '(name, args) => {\n'
                  '  const fn = this[name];\n'
                  '  if (typeof fn !== "function") {\n'
                  '    throw new Error(name + " is not a function");\n'
                  '  }\n'
                  '  return fn.apply(undefined, args);\n'
                  '}',
                  name: '<callGlobal>',
                )
                .rawResult
            as JSInvokable;
    _runtime.localContext['openhare.globalCaller'] = caller;
    try {
      final result = caller.invoke([name, args]);
      _drain();
      return result;
    } on JSError catch (error) {
      throw JsException(error.message, stack: error.stack);
    }
  }

  @override
  void pumpEventLoop() {
    if (_disposed) return;
    _drain();
  }

  void _drain() {
    if (_disposed) return;
    _runtime.executePendingJob();
  }

  @override
  int get memoryUsage => 0;

  @override
  bool get supportsInterrupt => false;

  @override
  bool requestInterrupt() => false;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _portSubscription.cancel();
    _globalSetter = null;
    _globalCaller = null;
    _runtime.dispose();
  }

  void _assertAlive() {
    if (_disposed) {
      throw const JsException('the script engine has been disposed');
    }
  }
}
