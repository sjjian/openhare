import 'package:flutter/material.dart';

import 'props.dart';
import 'registry.dart';

/// Renders a single meta JSON document as native Flutter widgets.
///
/// The document shape is:
/// ```json
/// {
///   "title": "optional title",
///   "root": { "type": "column", "children": [ ... ] }
/// }
/// ```
/// Additional top-level keys (for example an app-managed `widgetId`) are
/// ignored by the library.
class DynamicWidgetView extends StatelessWidget {
  final Map<String, Object?> meta;
  final DynamicWidgetRegistry? registry;
  final bool enabled;
  final DynamicWidgetActionHandler? onAction;
  final EdgeInsetsGeometry padding;

  const DynamicWidgetView({
    super.key,
    required this.meta,
    this.registry,
    this.enabled = true,
    this.onAction,
    this.padding = const EdgeInsets.all(10),
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeRegistry = registry ?? defaultDynamicWidgetRegistry;
    final title = (optionalStringProp(meta, 'title') ?? '').trim();
    final root = asStringKeyMap(meta['root']);
    final renderContext = DynamicWidgetRenderContext(
      enabled: enabled,
      onAction: onAction,
    );
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 2, 2, 10),
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          if (root != null)
            _MetaNodeView(
              node: root,
              renderContext: renderContext,
              registry: activeRegistry,
            ),
        ],
      ),
    );
  }
}

class _MetaNodeView extends StatelessWidget {
  final Map<String, Object?> node;
  final DynamicWidgetRenderContext renderContext;
  final DynamicWidgetRegistry registry;

  const _MetaNodeView({
    required this.node,
    required this.renderContext,
    required this.registry,
  });

  @override
  Widget build(BuildContext context) {
    final type = node['type'];
    if (type is! String) return const SizedBox.shrink();
    final component = registry.component(type);
    if (component == null) {
      return Text(
        'Unsupported widget component: $type',
        style: TextStyle(
          color: Theme.of(context).colorScheme.error,
          fontSize: 12,
        ),
      );
    }
    return component.build(context, node, renderContext, registry);
  }
}
