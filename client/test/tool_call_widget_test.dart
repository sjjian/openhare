import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/l10n/app_localizations.dart';
import 'package:client/screens/ai_agent/message_tool.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

String _selectableText(WidgetTester tester) {
  return tester
      .widgetList<SelectableText>(find.byType(SelectableText))
      .map((widget) => widget.textSpan?.toPlainText() ?? widget.data ?? '')
      .join('\n');
}

Set<Color?> _selectableColors(WidgetTester tester) {
  final colors = <Color?>{};
  void visit(InlineSpan span) {
    if (span is TextSpan) {
      final color = span.style?.color;
      if (color != null && (span.text?.isNotEmpty ?? false)) colors.add(color);
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child);
      }
    }
  }

  for (final widget in tester.widgetList<SelectableText>(find.byType(SelectableText))) {
    final span = widget.textSpan;
    if (span != null) visit(span);
  }
  return colors;
}

void main() {
  testWidgets('tool call detail defaults to highlighted output and can switch to input', (tester) async {
    final message =
        AgentMessage.tool(
              toolCallId: 'call-1',
              toolName: 'sessions_list',
              toolResult: ToolResult.ok(
                'sessions_list',
                data: jsonEncode({
                  'ok': true,
                  'total': 1,
                }),
              ),
            )
            as AgentToolMessage;
    final widget = ToolCallWidget(
      message: message,
      toolCall: LlmToolCall(
        id: 'call-1',
        name: 'sessions_list',
        arguments: jsonEncode({'instance': 'test-6211'}),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: SingleChildScrollView(child: widget)),
      ),
    );

    await tester.tap(find.text('sessions_list'));
    await tester.pumpAndSettle();

    expect(_selectableText(tester), contains('"total": 1'));
    expect(_selectableText(tester), isNot(contains('"instance"')));
    expect(_selectableColors(tester).length, greaterThan(1));

    await tester.tap(find.byIcon(Icons.swap_horiz_rounded));
    await tester.pumpAndSettle();

    expect(_selectableText(tester), contains('"instance": "test-6211"'));
    expect(_selectableText(tester), isNot(contains('"total"')));
  });

  testWidgets('run_script input shows source and output shows highlighted JSON value', (tester) async {
    final message =
        AgentMessage.tool(
              toolCallId: 'call-2',
              toolName: 'run_script',
              toolResult: ToolResult.ok(
                'run_script',
                data: jsonEncode({
                  'status': 'ok',
                  'value': {
                    'rows': 2,
                  },
                }),
              ),
            )
            as AgentToolMessage;
    final widget = ToolCallWidget(
      message: message,
      toolCall: LlmToolCall(
        id: 'call-2',
        name: 'run_script',
        arguments: jsonEncode({'source': 'return {rows: 2};'}),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: SingleChildScrollView(child: widget)),
      ),
    );

    await tester.tap(find.text('运行脚本'));
    await tester.pumpAndSettle();

    expect(_selectableText(tester), contains('"rows": 2'));
    expect(_selectableColors(tester).length, greaterThan(1));

    await tester.tap(find.byIcon(Icons.swap_horiz_rounded));
    await tester.pumpAndSettle();

    expect(_selectableText(tester), contains('return {rows: 2};'));
    expect(_selectableText(tester), isNot(contains('"rows"')));
    expect(_selectableColors(tester).length, greaterThan(1));
  });
}
