import 'js_engine.dart';
import 'quickjs_engine.dart';

/// Runtime names a worker can construct.
abstract final class EngineRuntimes {
  static const String quickjs = 'quickjs';
  static const String defaultRuntime = quickjs;
}

/// Builds one [JsEngine] per run from a runtime name.
class EngineRegistry {
  EngineRegistry(Map<String, JsEngineFactory> factories)
    : _factories = Map.unmodifiable(factories);

  factory EngineRegistry.production() =>
      EngineRegistry({EngineRuntimes.quickjs: QuickJsEngine.create});

  final Map<String, JsEngineFactory> _factories;

  bool contains(String name) => _factories.containsKey(name);

  JsEngine create(
    String name, {
    required int memoryLimit,
    required int stackSize,
  }) {
    final factory = _factories[name];
    if (factory == null) {
      throw JsException(
        'unknown runtime "$name". This host provides: ${_factories.keys.join(', ')}',
      );
    }
    return factory(memoryLimit: memoryLimit, stackSize: stackSize);
  }
}
