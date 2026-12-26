import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:test/test.dart';

void main() {
  test('ToolResult JSON round trip keeps kind, status and JSON data string', () {
    final result = ToolResult.ok(
      'custom_tool',
      data: jsonEncode({
        'query': 'SELECT 1',
        'columns': [
          {'name': 'a', 'type': 'number'},
        ],
        'rows': [
          ['1'],
        ],
      }),
    );
    final restored = ToolResult.fromJson(jsonDecode(jsonEncode(result.toJson())) as Map<String, dynamic>);
    expect(restored.kind, 'custom_tool');
    expect(restored.status, ToolResultStatus.ok);
    expect(restored.data, result.data);
    final decoded = jsonDecode(restored.data) as Map;
    expect(decoded['query'], 'SELECT 1');
    expect((decoded['columns'] as List).first, {'name': 'a', 'type': 'number'});
  });

  test('AgentMessage persists tool result data string structurally', () {
    final message = AgentMessage.tool(
      toolName: 'ask',
      toolResult: ToolResult.ok('ask', data: jsonEncode({'question': 'Pick one', 'label': 'A'})),
    );
    final restored =
        AgentMessage.fromJson(
              jsonDecode(jsonEncode(message.toJson())) as Map<String, dynamic>,
            )
            as AgentToolMessage;
    expect(restored.toolResult?.kind, 'ask');
    expect(restored.toolResult?.data, (message as AgentToolMessage).toolResult?.data);
  });

  test('failed and cancelled statuses are strongly typed', () {
    final failed = ToolResult.failed('custom', data: jsonEncode({'error': 'boom'}));
    const cancelled = ToolResult.cancelled('custom');
    expect(failed.isError, isTrue);
    expect(cancelled.isCancelled, isTrue);
    expect(failed.status, ToolResultStatus.failed);
  });
}
