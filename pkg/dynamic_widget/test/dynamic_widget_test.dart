import 'package:dynamic_widget/dynamic_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> sampleMeta() => {
  'title': 'Sales overview',
  'root': {
    'type': 'column',
    'children': [
      {
        'type': 'metric',
        'label': 'Total sales',
        'value': 1234567,
        'unit': 'USD',
        'trend': 'up',
        'delta': '+12.5%',
      },
      {
        'type': 'chart',
        'chartType': 'bar',
        'title': 'By region',
        'categories': ['East', 'North'],
        'series': [
          {
            'name': 'Sales',
            'values': [520000, 380000],
          },
        ],
      },
      {
        'type': 'table',
        'columns': [
          {'key': 'region', 'label': 'Region'},
          {'key': 'sales', 'label': 'Sales', 'type': 'number'},
        ],
        'rows': [
          {'region': 'East', 'sales': 520000},
        ],
      },
      {
        'type': 'button',
        'label': 'Drill down',
        'action': {
          'name': 'drill_down',
          'context': {'region': 'East'},
        },
      },
    ],
  },
};

void main() {
  test('validates a meta json document and documents components', () {
    final meta = sampleMeta();
    DynamicWidgetValidator.validateMeta(meta);
    final docs = DynamicWidgetRegistry.standard().documentation();
    expect(docs, contains('column:'));
    expect(docs, contains('chart:'));
    expect(docs, contains('table:'));
    expect(docs, contains('button:'));
  });

  test('rejects unknown component types with path', () {
    expect(
      () => DynamicWidgetValidator.validateMeta({
        'root': {'type': 'unknownWidget'},
      }),
      throwsA(
        isA<DynamicWidgetValidationException>().having(
          (e) => e.path,
          'path',
          'root.type',
        ),
      ),
    );
  });

  test('rejects invalid chart data length', () {
    expect(
      () => DynamicWidgetValidator.validateMeta({
        'root': {
          'type': 'chart',
          'categories': ['A', 'B'],
          'series': [
            {
              'name': 'S',
              'values': [1],
            },
          ],
        },
      }),
      throwsA(isA<DynamicWidgetValidationException>()),
    );
  });

  test('rejects children on components that do not accept them', () {
    expect(
      () => DynamicWidgetValidator.validateMeta({
        'root': {
          'type': 'text',
          'text': 'hi',
          'children': [
            {'type': 'divider'},
          ],
        },
      }),
      throwsA(
        isA<DynamicWidgetValidationException>().having(
          (e) => e.path,
          'path',
          'root.children',
        ),
      ),
    );
  });

  testWidgets('renders meta json with built-in components', (tester) async {
    Map<String, Object?>? tappedAction;
    await tester.binding.setSurfaceSize(const Size(900, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DynamicWidgetView(
              meta: sampleMeta(),
              onAction: (action) => tappedAction = action,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sales overview'), findsOneWidget);
    expect(find.text('Total sales'), findsOneWidget);
    expect(find.text('By region'), findsOneWidget);
    expect(find.text('Drill down'), findsOneWidget);

    await tester.tap(find.text('Drill down'));
    await tester.pump();
    expect(tappedAction?['name'], 'drill_down');
    expect((tappedAction?['context'] as Map)['region'], 'East');
  });
}
