/// A JavaScript error crossing back into Dart.
class JsException implements Exception {
  const JsException(this.message, {this.stack = ''});

  final String message;
  final String stack;

  @override
  String toString() => stack.isEmpty ? message : '$message\n$stack';
}

/// The slice of a JavaScript engine the script runtime actually needs.
abstract class JsEngine {
  /// Evaluates [source]. [name] appears in stack traces.
  Object? evaluate(String source, {String name});

  /// Installs [callback] as a global function.
  void defineFunction(String name, Function callback);

  /// Calls the global function [name] with [args].
  Object? callGlobal(String name, List<Object?> args);

  /// Runs queued microtasks and resolved promise callbacks.
  void pumpEventLoop();

  /// Bytes currently allocated, when the engine can report it.
  int get memoryUsage;

  /// Whether [requestInterrupt] can stop a script that is not inside a host call.
  bool get supportsInterrupt;

  /// Asks the engine to abort the script currently evaluating.
  bool requestInterrupt();

  void dispose();
}

/// Creates an engine for one run.
typedef JsEngineFactory =
    JsEngine Function({required int memoryLimit, required int stackSize});

/// A deliberately simple engine for tests and for hosts without the native
/// library.
class ScriptedJsEngine implements JsEngine {
  ScriptedJsEngine({this.onEvaluate});

  final Object? Function(String source, String name)? onEvaluate;

  final Map<String, Function> functions = {};
  final List<String> evaluated = [];
  bool _disposed = false;

  bool get isDisposed => _disposed;

  @override
  Object? evaluate(String source, {String name = '<eval>'}) {
    if (_disposed) throw const JsException('engine disposed');
    evaluated.add(source);
    return onEvaluate?.call(source, name);
  }

  @override
  void defineFunction(String name, Function callback) {
    functions[name] = callback;
  }

  final Map<String, Function> globals = {};

  Object? call(String name, List<Object?> args) {
    final target = functions[name];
    if (target == null) throw JsException('$name is not defined');
    return Function.apply(target, args);
  }

  @override
  Object? callGlobal(String name, List<Object?> args) {
    final target = globals[name] ?? functions[name];
    if (target == null) throw JsException('$name is not a function');
    return Function.apply(target, args);
  }

  @override
  void pumpEventLoop() {}

  @override
  int get memoryUsage => 0;

  @override
  bool get supportsInterrupt => false;

  @override
  bool requestInterrupt() => false;

  @override
  void dispose() => _disposed = true;
}
