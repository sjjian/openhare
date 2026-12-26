import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import 'props.dart';
import 'registry.dart';
import 'validator.dart';

const String builtInDynamicWidgetExample = '''
{
  "title": "Sales overview",
  "root": {
    "type": "column",
    "children": [
      { "type": "metric", "label": "Total sales", "value": 1234567, "unit": "USD", "delta": "+12.5%", "trend": "up" },
      { "type": "chart", "chartType": "bar", "title": "By region", "categories": ["East", "North"], "series": [{ "name": "Sales", "values": [520000, 380000] }] },
      { "type": "table", "columns": [{ "key": "region", "label": "Region" }, { "key": "sales", "label": "Sales", "type": "number" }], "rows": [{ "region": "East", "sales": 520000 }] },
      { "type": "button", "label": "Drill down East", "action": { "name": "drill_down", "context": { "region": "East" } } }
    ]
  }
}''';

List<DynamicWidgetComponent> builtInDynamicWidgetComponents() => [
  _columnComponent(),
  _rowComponent(),
  _cardComponent(),
  _textComponent(),
  _metricComponent(),
  _chartComponent(),
  _tableComponent(),
  _buttonComponent(),
  _dividerComponent(),
];

DynamicWidgetComponent _columnComponent() => DynamicWidgetComponent(
  type: 'column',
  acceptsChildren: true,
  documentation:
      'column: { type: "column", children: [node...], gap?: number (0-64, default 8), max 30 children }',
  validate: (node, path, registry) {
    DynamicWidgetValidator.validateChildrenCount(
      node,
      path,
      DynamicWidgetValidator.maxColumnChildren,
    );
    _validateGap(node, '$path.gap');
  },
  build: (context, node, renderContext, registry) {
    final children = _childNodes(node);
    final gap = doubleProp(node, 'gap', 8).clamp(0, 64).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(height: gap),
          _buildNode(context, children[i], renderContext, registry),
        ],
      ],
    );
  },
);

DynamicWidgetComponent _rowComponent() => DynamicWidgetComponent(
  type: 'row',
  acceptsChildren: true,
  documentation:
      'row: { type: "row", children: [node...], gap?: number (0-64, default 8), max 6 children }',
  validate: (node, path, registry) {
    DynamicWidgetValidator.validateChildrenCount(
      node,
      path,
      DynamicWidgetValidator.maxRowChildren,
    );
    _validateGap(node, '$path.gap');
  },
  build: (context, node, renderContext, registry) {
    final children = _childNodes(node);
    if (children.isEmpty) return const SizedBox.shrink();
    final gap = doubleProp(node, 'gap', 8).clamp(0, 64).toDouble();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Expanded(
            child: _buildNode(context, children[i], renderContext, registry),
          ),
        ],
      ],
    );
  },
);

DynamicWidgetComponent _cardComponent() => DynamicWidgetComponent(
  type: 'card',
  acceptsChildren: true,
  documentation:
      'card: { type: "card", title?: string, children: [node...], padding?: number (0-64, default 12), max 20 children }',
  validate: (node, path, registry) {
    DynamicWidgetValidator.validateChildrenCount(
      node,
      path,
      DynamicWidgetValidator.maxCardChildren,
    );
    DynamicWidgetValidator.optionalText(
      node['title'],
      '$path.title',
      maxLength: 200,
    );
    if (node['padding'] != null) {
      final padding = node['padding'];
      DynamicWidgetValidator.requireFinite(padding, '$path.padding');
      DynamicWidgetValidator.requireRange(
        padding as num,
        '$path.padding',
        min: 0,
        max: 64,
      );
    }
  },
  build: (context, node, renderContext, registry) {
    final theme = Theme.of(context);
    final children = _childNodes(node);
    final title = (optionalStringProp(node, 'title') ?? '').trim();
    final padding = doubleProp(node, 'padding', 12).clamp(0, 64).toDouble();
    return Container(
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title.isNotEmpty) ...[
            Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
          ],
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _buildNode(context, children[i], renderContext, registry),
          ],
        ],
      ),
    );
  },
);

DynamicWidgetComponent _textComponent() => DynamicWidgetComponent(
  type: 'text',
  documentation:
      'text: { type: "text", text: string, variant?: "body"|"title"|"subtitle"|"caption" } (Markdown supported)',
  validate: (node, path, registry) {
    DynamicWidgetValidator.requireText(
      node['text'],
      '$path.text',
      maxLength: 8000,
    );
    final variant = node['variant'];
    if (variant != null && variant is! String) {
      throw DynamicWidgetValidationException(
        'Text variant must be a string.',
        path: '$path.variant',
      );
    }
    if (variant is String &&
        !const {'body', 'title', 'subtitle', 'caption'}.contains(variant)) {
      throw DynamicWidgetValidationException(
        'Unknown text variant "$variant".',
        path: '$path.variant',
      );
    }
  },
  build: (context, node, renderContext, registry) {
    final theme = Theme.of(context);
    final text = stringProp(node, 'text');
    final variant = stringProp(node, 'variant', 'body');
    final style = switch (variant) {
      'title' => theme.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      'subtitle' => theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
      'caption' => theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
      _ => theme.textTheme.bodyMedium,
    };
    return GptMarkdown(text, style: style);
  },
);

DynamicWidgetComponent _metricComponent() => DynamicWidgetComponent(
  type: 'metric',
  documentation:
      'metric: { type: "metric", label: string, value: number (finite), decimals?: 0-6, unit?: string, delta?: string, trend?: "none"|"up"|"down"|"flat", description?: string }',
  validate: (node, path, registry) {
    DynamicWidgetValidator.requireText(
      node['label'],
      '$path.label',
      maxLength: 200,
    );
    DynamicWidgetValidator.requireFinite(node['value'], '$path.value');
    if (node['decimals'] != null) {
      final decimals = node['decimals'];
      DynamicWidgetValidator.requireFinite(decimals, '$path.decimals');
      DynamicWidgetValidator.requireRange(
        decimals as num,
        '$path.decimals',
        min: 0,
        max: 6,
      );
      if (decimals != decimals.roundToDouble()) {
        throw DynamicWidgetValidationException(
          'Metric decimals must be an integer.',
          path: '$path.decimals',
        );
      }
    }
    DynamicWidgetValidator.optionalText(
      node['unit'],
      '$path.unit',
      maxLength: 40,
    );
    DynamicWidgetValidator.optionalText(
      node['delta'],
      '$path.delta',
      maxLength: 40,
    );
    DynamicWidgetValidator.optionalText(
      node['description'],
      '$path.description',
      maxLength: 500,
    );
    final trend = node['trend'];
    if (trend != null &&
        (trend is! String ||
            !const {'none', 'up', 'down', 'flat'}.contains(trend))) {
      throw DynamicWidgetValidationException(
        'Unknown metric trend "$trend".',
        path: '$path.trend',
      );
    }
  },
  build: (context, node, renderContext, registry) => _MetricView(node: node),
);

DynamicWidgetComponent _chartComponent() => DynamicWidgetComponent(
  type: 'chart',
  documentation:
      'chart: { type: "chart", chartType: "bar"|"line"|"area"|"pie"|"donut"|"scatter", title?: string, subtitle?: string, categories: string[], series: [{ name: string, values: number[] }], stacked?: boolean, showLegend?: boolean, showGrid?: boolean, height?: 120-800 (default 280) } every series.values length must equal categories.length; max 100 categories, 12 series, 400 total points',
  validate: (node, path, registry) {
    DynamicWidgetValidator.optionalText(
      node['title'],
      '$path.title',
      maxLength: 200,
    );
    DynamicWidgetValidator.optionalText(
      node['subtitle'],
      '$path.subtitle',
      maxLength: 300,
    );
    if (node['height'] != null) {
      final height = node['height'];
      DynamicWidgetValidator.requireFinite(height, '$path.height');
      DynamicWidgetValidator.requireRange(
        height as num,
        '$path.height',
        min: 120,
        max: 800,
      );
    }
    final chartType = stringProp(node, 'chartType', 'bar');
    if (!const {
      'bar',
      'line',
      'area',
      'pie',
      'donut',
      'scatter',
    }.contains(chartType)) {
      throw DynamicWidgetValidationException(
        'Unknown chartType "$chartType".',
        path: '$path.chartType',
      );
    }
    final categoriesRaw = node['categories'];
    if (categoriesRaw is! List || categoriesRaw.isEmpty) {
      throw DynamicWidgetValidationException(
        'Chart categories must be a non-empty array.',
        path: '$path.categories',
      );
    }
    if (categoriesRaw.length > DynamicWidgetValidator.maxChartCategories) {
      throw DynamicWidgetValidationException(
        'Chart has too many categories (max ${DynamicWidgetValidator.maxChartCategories}).',
        path: '$path.categories',
      );
    }
    for (var i = 0; i < categoriesRaw.length; i++) {
      DynamicWidgetValidator.optionalText(
        categoriesRaw[i],
        '$path.categories[$i]',
        maxLength: 200,
      );
      if (categoriesRaw[i] is! String) {
        throw DynamicWidgetValidationException(
          'Chart category must be a string.',
          path: '$path.categories[$i]',
        );
      }
    }
    final seriesRaw = node['series'];
    if (seriesRaw is! List || seriesRaw.isEmpty) {
      throw DynamicWidgetValidationException(
        'Chart series must be a non-empty array.',
        path: '$path.series',
      );
    }
    if (seriesRaw.length > DynamicWidgetValidator.maxChartSeries) {
      throw DynamicWidgetValidationException(
        'Chart has too many series (max ${DynamicWidgetValidator.maxChartSeries}).',
        path: '$path.series',
      );
    }
    var totalPoints = 0;
    for (var i = 0; i < seriesRaw.length; i++) {
      final series = asStringKeyMap(seriesRaw[i]);
      if (series == null) {
        throw DynamicWidgetValidationException(
          'Chart series must be an object.',
          path: '$path.series[$i]',
        );
      }
      DynamicWidgetValidator.requireText(
        series['name'],
        '$path.series[$i].name',
        maxLength: 120,
      );
      final values = series['values'];
      if (values is! List) {
        throw DynamicWidgetValidationException(
          'Chart series values must be an array.',
          path: '$path.series[$i].values',
        );
      }
      if (values.length != categoriesRaw.length) {
        throw DynamicWidgetValidationException(
          'Series values length (${values.length}) must match categories length (${categoriesRaw.length}).',
          path: '$path.series[$i].values',
        );
      }
      totalPoints += values.length;
      if (totalPoints > DynamicWidgetValidator.maxChartPoints) {
        throw DynamicWidgetValidationException(
          'Chart has too many data points (max ${DynamicWidgetValidator.maxChartPoints}).',
          path: '$path.series[$i].values',
        );
      }
      for (var j = 0; j < values.length; j++) {
        DynamicWidgetValidator.requireFinite(
          values[j],
          '$path.series[$i].values[$j]',
        );
      }
      DynamicWidgetValidator.optionalText(
        series['color'],
        '$path.series[$i].color',
        maxLength: 20,
      );
    }
  },
  build: (context, node, renderContext, registry) => _ChartView(node: node),
);

DynamicWidgetComponent _tableComponent() => DynamicWidgetComponent(
  type: 'table',
  documentation:
      'table: { type: "table", title?: string, columns: [{ key: string, label?: string, type?: "text"|"number", align?: "left"|"center"|"right" }], rows: [object...], pageSize?: 0-200 } max 30 columns, 500 rows, 6000 cells',
  validate: (node, path, registry) {
    DynamicWidgetValidator.optionalText(
      node['title'],
      '$path.title',
      maxLength: 200,
    );
    final columnsRaw = node['columns'];
    if (columnsRaw is! List || columnsRaw.isEmpty) {
      throw DynamicWidgetValidationException(
        'Table columns must be a non-empty array.',
        path: '$path.columns',
      );
    }
    if (columnsRaw.length > DynamicWidgetValidator.maxTableColumns) {
      throw DynamicWidgetValidationException(
        'Table has too many columns (max ${DynamicWidgetValidator.maxTableColumns}).',
        path: '$path.columns',
      );
    }
    final keys = <String>{};
    for (var i = 0; i < columnsRaw.length; i++) {
      final column = asStringKeyMap(columnsRaw[i]);
      if (column == null) {
        throw DynamicWidgetValidationException(
          'Table column must be an object.',
          path: '$path.columns[$i]',
        );
      }
      DynamicWidgetValidator.requireText(
        column['key'],
        '$path.columns[$i].key',
        maxLength: 120,
      );
      final key = column['key'] as String;
      if (!keys.add(key)) {
        throw DynamicWidgetValidationException(
          'Duplicate table column key "$key".',
          path: '$path.columns[$i].key',
        );
      }
      DynamicWidgetValidator.optionalText(
        column['label'],
        '$path.columns[$i].label',
        maxLength: 200,
      );
    }
    if (node['pageSize'] != null) {
      final pageSize = node['pageSize'];
      DynamicWidgetValidator.requireFinite(pageSize, '$path.pageSize');
      DynamicWidgetValidator.requireRange(
        pageSize as num,
        '$path.pageSize',
        min: 0,
        max: 200,
      );
    }
    final rowsRaw = node['rows'];
    if (rowsRaw == null) return;
    if (rowsRaw is! List) {
      throw DynamicWidgetValidationException(
        'Table rows must be an array.',
        path: '$path.rows',
      );
    }
    if (rowsRaw.length > DynamicWidgetValidator.maxTableRows) {
      throw DynamicWidgetValidationException(
        'Table has too many rows (max ${DynamicWidgetValidator.maxTableRows}).',
        path: '$path.rows',
      );
    }
    if (rowsRaw.length * columnsRaw.length >
        DynamicWidgetValidator.maxTableCells) {
      throw DynamicWidgetValidationException(
        'Table has too many cells (max ${DynamicWidgetValidator.maxTableCells}).',
        path: '$path.rows',
      );
    }
    for (var i = 0; i < rowsRaw.length; i++) {
      final row = asStringKeyMap(rowsRaw[i]);
      if (row == null) {
        throw DynamicWidgetValidationException(
          'Table row must be an object.',
          path: '$path.rows[$i]',
        );
      }
      for (final entry in row.entries) {
        DynamicWidgetValidator.validateJsonValue(
          entry.value,
          '$path.rows[$i].${entry.key}',
          0,
        );
      }
    }
  },
  build: (context, node, renderContext, registry) => _TableView(node: node),
);

DynamicWidgetComponent _buttonComponent() => DynamicWidgetComponent(
  type: 'button',
  documentation:
      'button: { type: "button", label: string, action: { name: string, context?: object }, style?: "primary"|"secondary" } clicking sends the action back to the model in the next turn',
  validate: (node, path, registry) {
    DynamicWidgetValidator.requireText(
      node['label'],
      '$path.label',
      maxLength: 100,
    );
    DynamicWidgetValidator.validateAction(node['action'], '$path.action');
    final style = node['style'];
    if (style != null &&
        (style is! String || !const {'primary', 'secondary'}.contains(style))) {
      throw DynamicWidgetValidationException(
        'Unknown button style "$style".',
        path: '$path.style',
      );
    }
  },
  build: (context, node, renderContext, registry) {
    final label = stringProp(node, 'label');
    final action = asStringKeyMap(node['action']);
    final enabled =
        renderContext.enabled &&
        renderContext.onAction != null &&
        action != null;
    final style = stringProp(node, 'style', 'primary');
    final child = Text(label);
    return Align(
      alignment: Alignment.centerLeft,
      child: style == 'secondary'
          ? OutlinedButton(
              onPressed: enabled
                  ? () => renderContext.onAction?.call(action)
                  : null,
              child: child,
            )
          : FilledButton(
              onPressed: enabled
                  ? () => renderContext.onAction?.call(action)
                  : null,
              child: child,
            ),
    );
  },
);

DynamicWidgetComponent _dividerComponent() => DynamicWidgetComponent(
  type: 'divider',
  documentation: 'divider: { type: "divider" }',
  build: (context, node, renderContext, registry) =>
      Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant),
);

void _validateGap(Map<String, Object?> node, String path) {
  if (node['gap'] == null) return;
  final gap = node['gap'];
  DynamicWidgetValidator.requireFinite(gap, path);
  DynamicWidgetValidator.requireRange(gap as num, path, min: 0, max: 64);
}

List<Map<String, Object?>> _childNodes(Map<String, Object?> node) {
  final raw = node['children'];
  if (raw is! List) return const [];
  final children = <Map<String, Object?>>[];
  for (final item in raw) {
    final child = asStringKeyMap(item);
    if (child != null) children.add(child);
  }
  return children;
}

Widget _buildNode(
  BuildContext context,
  Map<String, Object?> node,
  DynamicWidgetRenderContext renderContext,
  DynamicWidgetRegistry registry,
) {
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

class _MetricView extends StatelessWidget {
  final Map<String, Object?> node;

  const _MetricView({required this.node});

  String _formatNumber(double number, int decimals) {
    final fixed = number.toStringAsFixed(decimals.clamp(0, 6));
    final negative = fixed.startsWith('-');
    final unsigned = negative ? fixed.substring(1) : fixed;
    final parts = unsigned.split('.');
    final digits = parts.first.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    final decimal = parts.length > 1 && decimals > 0 ? '.${parts[1]}' : '';
    return '${negative ? '-' : ''}$digits$decimal';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = stringProp(node, 'label');
    final value = doubleProp(node, 'value');
    final decimals = intProp(node, 'decimals').clamp(0, 6);
    final unit = (optionalStringProp(node, 'unit') ?? '').trim();
    final delta = (optionalStringProp(node, 'delta') ?? '').trim();
    final description = (optionalStringProp(node, 'description') ?? '').trim();
    final trend = stringProp(node, 'trend', 'none');
    final trendColor = switch (trend) {
      'up' => Colors.green.shade600,
      'down' => theme.colorScheme.error,
      _ => theme.colorScheme.onSurfaceVariant,
    };
    final trendIcon = switch (trend) {
      'up' => Icons.trending_up,
      'down' => Icons.trending_down,
      'flat' => Icons.trending_flat,
      _ => null,
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 4,
            children: [
              Text(
                _formatNumber(value, decimals),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (unit.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    unit,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
          if (delta.isNotEmpty || trendIcon != null) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (trendIcon != null)
                  Icon(trendIcon, size: 16, color: trendColor),
                if (delta.isNotEmpty) ...[
                  if (trendIcon != null) const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      delta,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: trendColor,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ],
          if (description.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              description,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

class _ChartView extends StatelessWidget {
  final Map<String, Object?> node;

  const _ChartView({required this.node});

  List<String> get _categories => [
    for (final item
        in (node['categories'] is List ? node['categories'] as List : const []))
      '$item',
  ];

  List<Map<String, Object?>> get _series => mapListProp(node, 'series');

  List<double> _values(Map<String, Object?> series) => [
    for (final item
        in (series['values'] is List ? series['values'] as List : const []))
      if (item is num) item.toDouble() else double.tryParse('$item') ?? 0,
  ];

  List<Color> _palette(ColorScheme scheme) => [
    scheme.primary,
    Colors.orange.shade600,
    Colors.teal.shade600,
    scheme.tertiary,
    Colors.purple.shade400,
    Colors.redAccent.shade200,
    Colors.blueGrey.shade400,
  ];

  String _compactLabel(double value) {
    final abs = value.abs();
    if (abs >= 1000000000) return '${(value / 1000000000).toStringAsFixed(1)}B';
    if (abs >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}M';
    if (abs >= 1000) return '${(value / 1000).toStringAsFixed(1)}K';
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = _palette(theme.colorScheme);
    final chartType = stringProp(node, 'chartType', 'bar');
    final height = doubleProp(node, 'height', 280).clamp(120, 800).toDouble();
    final title = (optionalStringProp(node, 'title') ?? '').trim();
    final subtitle = (optionalStringProp(node, 'subtitle') ?? '').trim();
    final showLegend = boolProp(node, 'showLegend', true);
    final chart = switch (chartType) {
      'line' ||
      'area' => _buildLineChart(context, palette, chartType == 'area'),
      'pie' || 'donut' => _buildPieChart(palette, chartType == 'donut'),
      'scatter' => _buildScatterChart(context, palette),
      _ => _buildBarChart(context, palette),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title.isNotEmpty)
            Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          if (subtitle.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                subtitle,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (title.isNotEmpty || subtitle.isNotEmpty)
            const SizedBox(height: 10),
          SizedBox(height: height, child: chart),
          if (showLegend) ...[
            const SizedBox(height: 10),
            _buildLegend(context, palette, chartType),
          ],
        ],
      ),
    );
  }

  Widget _buildLegend(
    BuildContext context,
    List<Color> palette,
    String chartType,
  ) {
    final theme = Theme.of(context);
    final isPie = chartType == 'pie' || chartType == 'donut';
    final names = isPie
        ? _categories
        : [for (final series in _series) stringProp(series, 'name')];
    return Wrap(
      spacing: 12,
      runSpacing: 6,
      children: [
        for (var i = 0; i < names.length; i++)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: palette[i % palette.length],
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 4),
              Text(names[i], style: theme.textTheme.labelSmall),
            ],
          ),
      ],
    );
  }

  FlGridData _grid(BuildContext context) => FlGridData(
    show: boolProp(node, 'showGrid', true),
    drawVerticalLine: false,
    getDrawingHorizontalLine: (value) => FlLine(
      color: Theme.of(
        context,
      ).colorScheme.outlineVariant.withValues(alpha: 0.5),
      strokeWidth: 1,
    ),
  );

  Widget? _bottomTitle(BuildContext context, double value) {
    final categories = _categories;
    final index = value.round();
    if (index < 0 || index >= categories.length || value != index.toDouble())
      return null;
    if (categories.length > 8 && index.isOdd) return null;
    final label = categories[index];
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        label.length > 8 ? '${label.substring(0, 7)}…' : label,
        style: TextStyle(
          fontSize: 10,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  FlTitlesData _titles(BuildContext context) => FlTitlesData(
    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 44,
        getTitlesWidget: (value, meta) => SideTitleWidget(
          meta: meta,
          child: Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Text(
              _compactLabel(value),
              style: TextStyle(
                fontSize: 10,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 30,
        getTitlesWidget: (value, meta) {
          final title = _bottomTitle(context, value);
          if (title == null) return const SizedBox.shrink();
          return SideTitleWidget(meta: meta, child: title);
        },
      ),
    ),
  );

  Widget _buildBarChart(BuildContext context, List<Color> palette) {
    final categories = _categories;
    final series = _series;
    final allValues = [for (final item in series) ..._values(item)];
    final maxValue = allValues.fold<double>(0, math.max);
    final minValue = allValues.fold<double>(0, math.min);
    final maxY = maxValue <= 0 ? 1.0 : maxValue * 1.15;
    final minY = minValue < 0 ? minValue * 1.15 : 0.0;
    final stacked = boolProp(node, 'stacked');
    final groups = <BarChartGroupData>[];
    for (
      var categoryIndex = 0;
      categoryIndex < categories.length;
      categoryIndex++
    ) {
      if (stacked && series.isNotEmpty) {
        var cumulative = 0.0;
        final stackItems = <BarChartRodStackItem>[];
        for (var seriesIndex = 0; seriesIndex < series.length; seriesIndex++) {
          final values = _values(series[seriesIndex]);
          final value = categoryIndex < values.length
              ? values[categoryIndex]
              : 0.0;
          if (value >= 0) {
            stackItems.add(
              BarChartRodStackItem(
                cumulative,
                cumulative + value,
                palette[seriesIndex % palette.length],
              ),
            );
          }
          cumulative += value;
        }
        groups.add(
          BarChartGroupData(
            x: categoryIndex,
            barRods: [
              BarChartRodData(
                toY: cumulative,
                width: 20,
                color: palette.first,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(3),
                ),
                rodStackItems: stackItems,
              ),
            ],
          ),
        );
      } else {
        final rodWidth = math.max(4.0, 22.0 / math.max(1, series.length));
        groups.add(
          BarChartGroupData(
            x: categoryIndex,
            barsSpace: 3,
            barRods: [
              for (
                var seriesIndex = 0;
                seriesIndex < series.length;
                seriesIndex++
              )
                BarChartRodData(
                  toY: _valueAt(series[seriesIndex], categoryIndex),
                  width: rodWidth,
                  color: palette[seriesIndex % palette.length],
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(3),
                  ),
                ),
            ],
          ),
        );
      }
    }
    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        minY: minY,
        maxY: maxY,
        barGroups: groups,
        gridData: _grid(context),
        borderData: FlBorderData(show: false),
        titlesData: _titles(context),
        barTouchData: BarTouchData(
          enabled: true,
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) =>
                Theme.of(context).colorScheme.inverseSurface,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              final category = groupIndex >= 0 && groupIndex < categories.length
                  ? categories[groupIndex]
                  : '';
              final seriesName = rodIndex >= 0 && rodIndex < series.length
                  ? stringProp(series[rodIndex], 'name')
                  : '';
              return BarTooltipItem(
                '$category\n$seriesName: ${_compactLabel(rod.toY)}',
                TextStyle(
                  color: Theme.of(context).colorScheme.onInverseSurface,
                  fontSize: 11,
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  double _valueAt(Map<String, Object?> series, int index) {
    final values = _values(series);
    if (index < 0 || index >= values.length) return 0;
    return values[index];
  }

  Widget _buildLineChart(BuildContext context, List<Color> palette, bool area) {
    final categories = _categories;
    final series = _series;
    final allValues = [for (final item in series) ..._values(item)];
    final maxValue = allValues.fold<double>(0, math.max);
    final minValue = allValues.fold<double>(0, math.min);
    final maxY = maxValue <= 0 ? 1.0 : maxValue * 1.15;
    final minY = minValue < 0 ? minValue * 1.15 : 0.0;
    final maxX = (categories.length - 1).clamp(1, 1000).toDouble();
    return LineChart(
      LineChartData(
        minX: 0,
        maxX: maxX,
        minY: minY,
        maxY: maxY,
        lineBarsData: [
          for (var seriesIndex = 0; seriesIndex < series.length; seriesIndex++)
            LineChartBarData(
              spots: [
                for (var i = 0; i < _values(series[seriesIndex]).length; i++)
                  FlSpot(i.toDouble(), _values(series[seriesIndex])[i]),
              ],
              isCurved: true,
              preventCurveOverShooting: true,
              color: palette[seriesIndex % palette.length],
              barWidth: 2.5,
              isStrokeCapRound: true,
              dotData: FlDotData(show: categories.length <= 12),
              belowBarData: BarAreaData(
                show: area,
                color: palette[seriesIndex % palette.length].withValues(
                  alpha: 0.15,
                ),
              ),
            ),
        ],
        gridData: _grid(context),
        borderData: FlBorderData(show: false),
        titlesData: _titles(context),
        lineTouchData: LineTouchData(
          enabled: true,
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) =>
                Theme.of(context).colorScheme.inverseSurface,
            getTooltipItems: (touchedSpots) => [
              for (final spot in touchedSpots)
                LineTooltipItem(
                  '${spot.x.round() >= 0 && spot.x.round() < categories.length ? categories[spot.x.round()] : ''}\n'
                  '${spot.barIndex >= 0 && spot.barIndex < series.length ? stringProp(series[spot.barIndex], 'name') : ''}: ${_compactLabel(spot.y)}',
                  TextStyle(
                    color: Theme.of(context).colorScheme.onInverseSurface,
                    fontSize: 11,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPieChart(List<Color> palette, bool donut) {
    final series = _series;
    final categories = _categories;
    if (series.isEmpty) return const SizedBox.shrink();
    final values = _values(series.first);
    final allZero = values.every((value) => value <= 0);
    final sections = <PieChartSectionData>[];
    for (var i = 0; i < categories.length && i < values.length; i++) {
      final value = math.max(0.0, values[i]);
      sections.add(
        PieChartSectionData(
          value: value == 0 && allZero ? 1 : value,
          color: palette[i % palette.length],
          radius: donut ? 34 : 42,
          showTitle: false,
        ),
      );
    }
    return PieChart(
      PieChartData(
        sections: sections,
        sectionsSpace: 2,
        centerSpaceRadius: donut ? 46 : 0,
      ),
    );
  }

  Widget _buildScatterChart(BuildContext context, List<Color> palette) {
    final series = _series;
    final spots = <ScatterSpot>[];
    for (var seriesIndex = 0; seriesIndex < series.length; seriesIndex++) {
      final values = _values(series[seriesIndex]);
      for (var i = 0; i < values.length; i++) {
        spots.add(
          ScatterSpot(
            i.toDouble(),
            values[i],
            dotPainter: FlDotCirclePainter(
              radius: 3.5,
              color: palette[seriesIndex % palette.length],
            ),
          ),
        );
      }
    }
    return ScatterChart(
      ScatterChartData(
        scatterSpots: spots,
        gridData: _grid(context),
        borderData: FlBorderData(show: false),
        titlesData: _titles(context),
      ),
    );
  }
}

class _TableView extends StatelessWidget {
  final Map<String, Object?> node;

  const _TableView({required this.node});

  String _formatValue(Object? value, String type) {
    if (value == null) return '';
    if (value is num) {
      final number = value.toDouble();
      if (!number.isFinite) return '';
      if (type == 'number' &&
          value is double &&
          value != value.roundToDouble()) {
        return value.toStringAsFixed(2);
      }
      if (type == 'number') {
        final negative = number < 0;
        final digits = number.abs().round().toString().replaceAllMapped(
          RegExp(r'\B(?=(\d{3})+(?!\d))'),
          (_) => ',',
        );
        return '${negative ? '-' : ''}$digits';
      }
      return '$value';
    }
    return '$value';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = (optionalStringProp(node, 'title') ?? '').trim();
    final columns = mapListProp(node, 'columns');
    final rows = mapListProp(node, 'rows');
    final pageSize = intProp(node, 'pageSize');
    final defaultRows = pageSize > 0 ? pageSize : 50;
    final visibleRows = rows.take(defaultRows).toList();
    if (columns.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title.isNotEmpty) ...[
            Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
          ],
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: SingleChildScrollView(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowHeight: 34,
                  dataRowMinHeight: 32,
                  dataRowMaxHeight: 44,
                  horizontalMargin: 8,
                  columnSpacing: 18,
                  columns: [
                    for (final column in columns)
                      DataColumn(
                        numeric:
                            stringProp(column, 'type') == 'number' ||
                            stringProp(column, 'align') == 'right',
                        label: Text(() {
                          final label = stringProp(column, 'label').trim();
                          return label.isEmpty
                              ? stringProp(column, 'key')
                              : label;
                        }()),
                      ),
                  ],
                  rows: [
                    for (final row in visibleRows)
                      DataRow(
                        cells: [
                          for (final column in columns)
                            DataCell(
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 260,
                                ),
                                child: Text(
                                  _formatValue(
                                    row[stringProp(column, 'key')],
                                    stringProp(column, 'type', 'text'),
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (rows.length > visibleRows.length) ...[
            const SizedBox(height: 6),
            Text(
              'Showing ${visibleRows.length} of ${rows.length} rows',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
