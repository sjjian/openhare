import 'dart:convert';

import 'props.dart';
import 'registry.dart';

class DynamicWidgetValidationException implements Exception {
  const DynamicWidgetValidationException(this.message, {this.path = r'$'});

  final String message;
  final String path;

  @override
  String toString() => path == r'$' ? message : '$path: $message';
}

/// Lightweight structural validation. Component documentation is the primary
/// contract; validation protects size, type boundaries and obvious mistakes.
abstract final class DynamicWidgetValidator {
  static const int maxDepth = 20;
  static const int maxNodes = 200;
  static const int maxColumnChildren = 30;
  static const int maxRowChildren = 6;
  static const int maxCardChildren = 20;
  static const int maxChartCategories = 100;
  static const int maxChartSeries = 12;
  static const int maxChartPoints = 400;
  static const int maxTableColumns = 30;
  static const int maxTableRows = 500;
  static const int maxTableCells = 6000;

  static void validateMeta(
    Map<String, Object?> meta, {
    DynamicWidgetRegistry? registry,
  }) {
    final activeRegistry = registry ?? defaultDynamicWidgetRegistry;
    final title = meta['title'];
    if (title != null && title is! String) {
      throw const DynamicWidgetValidationException(
        'Widget title must be a string.',
        path: 'title',
      );
    }
    if (title is String && title.length > 200) {
      throw const DynamicWidgetValidationException(
        'Widget title is too long (max 200 characters).',
        path: 'title',
      );
    }
    final root = asStringKeyMap(meta['root']);
    if (root == null) {
      throw const DynamicWidgetValidationException(
        '"root" is required and must be an object.',
        path: 'root',
      );
    }
    final counter = _NodeCounter();
    _validateNode(root, 'root', 1, counter, activeRegistry);
  }

  static void validateRoot(
    Map<String, Object?> root, {
    DynamicWidgetRegistry? registry,
  }) {
    validateMeta({'root': root}, registry: registry);
  }

  static void _validateNode(
    Map<String, Object?> node,
    String path,
    int depth,
    _NodeCounter counter,
    DynamicWidgetRegistry registry,
  ) {
    if (depth > maxDepth) {
      throw DynamicWidgetValidationException(
        'Widget tree is too deep (max $maxDepth levels).',
        path: path,
      );
    }
    counter.count++;
    if (counter.count > maxNodes) {
      throw DynamicWidgetValidationException(
        'Widget tree has too many nodes (max $maxNodes).',
        path: path,
      );
    }
    final type = node['type'];
    if (type is! String || type.trim().isEmpty) {
      throw DynamicWidgetValidationException(
        'Node "type" must be a non-empty string.',
        path: '$path.type',
      );
    }
    final component = registry.component(type);
    if (component == null) {
      throw DynamicWidgetValidationException(
        'Unknown widget component type "$type".',
        path: '$path.type',
      );
    }
    component.validate?.call(node, path, registry);
    final rawChildren = node['children'];
    if (rawChildren != null && !component.acceptsChildren) {
      throw DynamicWidgetValidationException(
        'Component "$type" does not accept children.',
        path: '$path.children',
      );
    }
    if (rawChildren != null) {
      if (rawChildren is! List) {
        throw DynamicWidgetValidationException(
          '"children" must be an array.',
          path: '$path.children',
        );
      }
      for (var i = 0; i < rawChildren.length; i++) {
        final child = asStringKeyMap(rawChildren[i]);
        if (child == null) {
          throw DynamicWidgetValidationException(
            'Child node must be an object.',
            path: '$path.children[$i]',
          );
        }
        _validateNode(
          child,
          '$path.children[$i]',
          depth + 1,
          counter,
          registry,
        );
      }
    }
  }

  static void requireText(
    Object? value,
    String path, {
    required int maxLength,
  }) {
    if (value is! String || value.trim().isEmpty) {
      throw DynamicWidgetValidationException(
        'Value must be a non-empty string.',
        path: path,
      );
    }
    optionalText(value, path, maxLength: maxLength);
  }

  static void optionalText(
    Object? value,
    String path, {
    required int maxLength,
  }) {
    if (value == null) return;
    if (value is! String) {
      throw DynamicWidgetValidationException(
        'Value must be a string.',
        path: path,
      );
    }
    if (value.length > maxLength) {
      throw DynamicWidgetValidationException(
        'Value is too long (max $maxLength characters).',
        path: path,
      );
    }
  }

  static void requireFinite(Object? value, String path) {
    if (value is! num) {
      throw DynamicWidgetValidationException(
        'Value must be a number.',
        path: path,
      );
    }
    if (value is double && !value.isFinite) {
      throw DynamicWidgetValidationException(
        'Value must be finite.',
        path: path,
      );
    }
  }

  static void optionalFinite(Object? value, String path) {
    if (value == null) return;
    requireFinite(value, path);
  }

  static void requireRange(
    num value,
    String path, {
    required num min,
    required num max,
  }) {
    if (value < min || value > max) {
      throw DynamicWidgetValidationException(
        'Value must be between $min and $max.',
        path: path,
      );
    }
  }

  static void validateChildrenCount(
    Map<String, Object?> node,
    String path,
    int maxChildren,
  ) {
    final children = node['children'];
    if (children is! List) return;
    if (children.length > maxChildren) {
      throw DynamicWidgetValidationException(
        'Too many children (max $maxChildren).',
        path: '$path.children',
      );
    }
  }

  static void validateAction(Object? value, String path) {
    final action = asStringKeyMap(value);
    if (action == null) {
      throw DynamicWidgetValidationException(
        'Action must be an object.',
        path: path,
      );
    }
    requireText(action['name'], '$path.name', maxLength: 100);
    final context = action['context'];
    if (context != null) {
      try {
        final encoded = jsonEncode(context);
        if (utf8.encode(encoded).length > 4096) {
          throw DynamicWidgetValidationException(
            'Action context is too large (max 4KB).',
            path: '$path.context',
          );
        }
      } catch (error) {
        if (error is DynamicWidgetValidationException) rethrow;
        throw DynamicWidgetValidationException(
          'Action context must be JSON-serializable.',
          path: '$path.context',
        );
      }
      validateJsonValue(context, '$path.context', 0);
    }
  }

  static void validateJsonValue(Object? value, String path, int depth) {
    if (depth > 10) {
      throw DynamicWidgetValidationException(
        'Value is nested too deeply.',
        path: path,
      );
    }
    if (value == null || value is String || value is bool) return;
    if (value is num) {
      requireFinite(value, path);
      return;
    }
    if (value is List) {
      if (value.length > 500) {
        throw DynamicWidgetValidationException(
          'List is too long (max 500 items).',
          path: path,
        );
      }
      for (var i = 0; i < value.length; i++) {
        validateJsonValue(value[i], '$path[$i]', depth + 1);
      }
      return;
    }
    if (value is Map) {
      if (value.length > 100) {
        throw DynamicWidgetValidationException(
          'Object has too many keys (max 100).',
          path: path,
        );
      }
      for (final entry in value.entries) {
        if (entry.key is! String) {
          throw DynamicWidgetValidationException(
            'Object keys must be strings.',
            path: path,
          );
        }
        validateJsonValue(entry.value, '$path.${entry.key}', depth + 1);
      }
      return;
    }
    throw DynamicWidgetValidationException(
      'Unsupported JSON value type ${value.runtimeType}.',
      path: path,
    );
  }
}

class _NodeCounter {
  int count = 0;
}
