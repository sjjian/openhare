import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/models/ai_tools.dart';
import 'package:client/screens/ai_agent/widget_view.dart';
import 'package:client/services/ai/widget.dart';
import 'package:dynamic_widget/dynamic_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _sampleArgs() => {
  'widgetId': 'sales_overview',
  'title': 'Sales overview',
  'root': {
    'type': 'column',
    'gap': 12,
    'children': [
      {
        'type': 'row',
        'children': [
          {
            'type': 'metric',
            'label': 'Total sales',
            'value': 1234567,
            'unit': 'USD',
            'delta': '+12.5%',
            'trend': 'up',
          },
        ],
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
          {'key': 'sales', 'label': 'Sales', 'type': 'number', 'align': 'right'},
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

Map<String, Object?> _sampleMeta() => _sampleArgs();

void main() {
  test('meta json round trips recursively through JSON', () {
    final meta = _sampleMeta();
    final restored = jsonDecode(jsonEncode(meta)) as Map<String, dynamic>;
    expect(restored['widgetId'], 'sales_overview');
    expect(restored['title'], 'Sales overview');
    final root = restored['root'] as Map<String, dynamic>;
    expect(root['type'], 'column');
    final children = root['children'] as List;
    expect(children.length, 4);
    expect((children[1] as Map)['chartType'], 'bar');
    expect((children[3] as Map)['action'], {
      'name': 'drill_down',
      'context': {'region': 'East'},
    });
  });

  test('validator accepts sample and generates missing widget id', () {
    final meta = parseAndNormalizeWidgetInput(_sampleArgs());
    expect(meta.widgetId, 'sales_overview');
    expect((meta.root as Map)['type'], 'column');

    final args = _sampleArgs()..remove('widgetId');
    final generated = parseAndNormalizeWidgetInput(args);
    expect(generated.widgetId, startsWith('widget-'));
  });

  test('validator rejects invalid chart and reports field path', () {
    final args = _sampleArgs();
    final root = args['root'] as Map<String, Object?>;
    final children = root['children'] as List;
    (children[1] as Map<String, Object?>)['series'] = [
      {
        'name': 'Sales',
        'values': [1],
      },
    ];
    expect(
      () => parseAndNormalizeWidgetInput(args),
      throwsA(
        isA<DynamicWidgetValidationException>().having(
          (e) => e.path,
          'path',
          'root.children[1].series[0].values',
        ),
      ),
    );
  });

  test('validator rejects unknown component type', () {
    final args = _sampleArgs();
    args['root'] = {'type': 'script', 'code': 'alert(1)'};
    expect(
      () => DynamicWidgetValidator.validateMeta(args),
      throwsA(
        isA<DynamicWidgetValidationException>().having(
          (e) => e.path,
          'path',
          'root.type',
        ),
      ),
    );
  });

  test('validator rejects duplicate table columns', () {
    final args = _sampleArgs();
    args['root'] = {
      'type': 'table',
      'columns': [
        {'key': 'a', 'label': 'A'},
        {'key': 'a', 'label': 'B'},
      ],
      'rows': [],
    };
    expect(
      () => DynamicWidgetValidator.validateMeta(args),
      throwsA(
        isA<DynamicWidgetValidationException>().having(
          (e) => e.path,
          'path',
          'root.columns[1].key',
        ),
      ),
    );
  });

  AgentMessage widgetMessage(Map<String, Object?> meta) {
    return AgentMessage.tool(
      toolName: showWidgetToolName,
      toolResult: ToolResult.ok(
        showWidgetToolName,
        data: jsonEncode({
          'status': 'ok',
          'widgetId': meta['widgetId'],
          'widget': meta,
          'summary': 'Widget rendered',
        }),
      ),
    );
  }

  test('show_widget tool result keeps generic meta json inside data string', () {
    final meta = _sampleMeta();
    final message =
        AgentMessage.tool(
              toolName: showWidgetToolName,
              toolResult: ToolResult.ok(
                showWidgetToolName,
                data: jsonEncode({
                  'widgetId': 'sales_overview',
                  'widget': meta,
                  'summary': 'Widget rendered',
                }),
              ),
            )
            as AgentToolMessage;
    expect(message.toolResult?.kind, showWidgetToolName);
    final decodedData = jsonDecode(message.toolResult!.data) as Map;
    expect((decodedData['widget'] as Map)['widgetId'], 'sales_overview');
    final decoded =
        AgentMessage.fromJson(
              jsonDecode(jsonEncode(message.toJson())) as Map<String, dynamic>,
            )
            as AgentToolMessage;
    expect(decoded.toolResult?.data, message.toolResult!.data);
  });

  test('widget replay rebuilds meta from compact output and tool call arguments', () {
    final meta = _sampleMeta();
    const toolCallId = 'call-1';
    const rawArgs = {
      'widgetId': 'sales_overview',
      'title': 'Sales overview',
      'root': {
        'type': 'text',
        'text': 'hello',
      },
    };
    final display = resolveWidgetDisplay([
      AgentMessage.assistant(
        toolCalls: [
          LlmToolCall(
            id: toolCallId,
            name: showWidgetToolName,
            arguments: jsonEncode(rawArgs),
          ),
        ],
      ),
      AgentMessage.tool(
        toolCallId: toolCallId,
        toolName: showWidgetToolName,
        toolResult: ToolResult.ok(
          showWidgetToolName,
          data: jsonEncode({
            'status': 'ok',
            'widgetId': 'sales_overview',
            'title': 'Sales overview',
            'summary': 'Widget rendered',
          }),
        ),
      ),
    ]);
    expect(display.byOwnerMessageIndex.keys.toList(), [1]);
    expect(display.byOwnerMessageIndex[1]?['widgetId'], 'sales_overview');
    expect((display.byOwnerMessageIndex[1]?['root'] as Map)['type'], 'text');
    expect(meta['widgetId'], 'sales_overview');
  });

  test('widget replay keeps owner message and hides later updates', () {
    final first = _sampleMeta();
    final second = {...first, 'title': 'Updated overview'};
    final other = {
      ...first,
      'widgetId': 'other',
    };
    final display = resolveWidgetDisplay([
      const AgentMessage.user(text: 'hi'),
      widgetMessage(first),
      const AgentMessage.assistant(text: 'mid'),
      widgetMessage(second),
      widgetMessage(other),
    ]);
    expect(display.byOwnerMessageIndex.keys.toSet(), {1, 4});
    expect(display.byOwnerMessageIndex[1]?['title'], 'Updated overview');
    expect(display.hiddenUpdateMessageIndices, {3});
  });

  testWidgets('widget card renders metric, chart, table and button', (tester) async {
    final meta = _sampleMeta();
    await tester.binding.setSurfaceSize(const Size(900, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AIWidgetCard(
                sessionId: const AISessionId(value: 1),
                meta: meta,
                busy: false,
              ),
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
  });
}
