import 'package:flutter/widgets.dart';

import 'builtin_components.dart';

/// Callback invoked when a dynamic button/action is triggered.
typedef DynamicWidgetActionHandler = void Function(Map<String, Object?> action);

/// Builds a widget node from raw JSON-like data.
typedef DynamicWidgetBuilder =
    Widget Function(
      BuildContext context,
      Map<String, Object?> node,
      DynamicWidgetRenderContext renderContext,
      DynamicWidgetRegistry registry,
    );

/// Validates one component node. Throws [DynamicWidgetValidationException].
typedef DynamicWidgetNodeValidator =
    void Function(
      Map<String, Object?> node,
      String path,
      DynamicWidgetRegistry registry,
    );

/// Rendering state passed through the widget tree.
class DynamicWidgetRenderContext {
  const DynamicWidgetRenderContext({this.enabled = true, this.onAction});

  final bool enabled;
  final DynamicWidgetActionHandler? onAction;

  DynamicWidgetRenderContext copyWith({
    bool? enabled,
    DynamicWidgetActionHandler? onAction,
  }) {
    return DynamicWidgetRenderContext(
      enabled: enabled ?? this.enabled,
      onAction: onAction ?? this.onAction,
    );
  }
}

/// One component type in the dynamic widget catalog.
class DynamicWidgetComponent {
  const DynamicWidgetComponent({
    required this.type,
    required this.documentation,
    required this.build,
    this.validate,
    this.acceptsChildren = false,
  });

  final String type;

  /// Documentation shown to the model. This is the primary contract for the
  /// component's properties; validation only enforces structural limits.
  final String documentation;

  final DynamicWidgetBuilder build;
  final DynamicWidgetNodeValidator? validate;
  final bool acceptsChildren;
}

/// Registry of allowed dynamic widget component types.
class DynamicWidgetRegistry {
  DynamicWidgetRegistry(Iterable<DynamicWidgetComponent> components)
    : _components = Map.unmodifiable({
        for (final component in components) component.type: component,
      });

  factory DynamicWidgetRegistry.standard() =>
      DynamicWidgetRegistry(builtInDynamicWidgetComponents());

  final Map<String, DynamicWidgetComponent> _components;

  Iterable<DynamicWidgetComponent> get components => _components.values;

  bool contains(String type) => _components.containsKey(type);

  DynamicWidgetComponent? component(String type) => _components[type];

  /// Documentation snippet used by tool descriptions / AI prompts.
  String documentation() {
    final buffer = StringBuffer();
    buffer.writeln('Dynamic widget meta JSON (data only, no code execution):');
    buffer.writeln(
      'Top-level document shape: { "title"?: string, "root": node }. Extra top-level keys such as an app-managed widgetId are ignored by the renderer.',
    );
    buffer.writeln(
      'Each widget node is a JSON object with "type" and component properties:',
    );
    for (final component in _components.values) {
      buffer.writeln('- ${component.documentation}');
    }
    buffer.writeln(
      'Limits: payload max 256KB, tree max depth 20, max 200 nodes; numbers must be finite.',
    );
    buffer.writeln('Example:');
    buffer.writeln(builtInDynamicWidgetExample);
    return buffer.toString().trim();
  }
}

/// Default standard registry singleton used by validation and rendering.
final DynamicWidgetRegistry defaultDynamicWidgetRegistry =
    DynamicWidgetRegistry.standard();
