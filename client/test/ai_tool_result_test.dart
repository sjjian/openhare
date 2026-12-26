import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('generic tool result data string round trips through AgentMessage', () {
    final data = jsonEncode({
      'anything': {
        'nested': [1, 2, 3],
      },
      'summary': 'done',
    });
    final message = AgentMessage.tool(
      toolName: 'custom_tool',
      toolResult: ToolResult.ok('custom_tool', data: data),
    );
    final restored =
        AgentMessage.fromJson(
              jsonDecode(jsonEncode(message.toJson())) as Map<String, dynamic>,
            )
            as AgentToolMessage;
    expect(restored.toolResult?.kind, 'custom_tool');
    expect(restored.toolResult?.status, ToolResultStatus.ok);
    expect(restored.toolResult?.data, data);
  });

  test('generic tool result persists arbitrary JSON without field definitions', () {
    final message = AgentMessage.tool(
      toolName: 'ask',
      toolResult: ToolResult.failed('ask', data: '{"error":"denied","errorCode":"custom_error"}'),
    );
    final restored =
        AgentMessage.fromJson(
              jsonDecode(jsonEncode(message.toJson())) as Map<String, dynamic>,
            )
            as AgentToolMessage;
    expect(restored.toolResult?.kind, 'ask');
    expect(restored.toolResult?.status, ToolResultStatus.failed);
    final data = jsonDecode(restored.toolResult!.data) as Map;
    expect(data['error'], 'denied');
    expect(data['errorCode'], 'custom_error');
  });

  test('tool message without result has no typed result fallback', () {
    final message = const AgentMessage.tool(toolName: 'x') as AgentToolMessage;
    expect(message.toolResult, isNull);
  });
}
