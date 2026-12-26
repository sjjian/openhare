import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_agent/ai_agent.dart';
import 'package:test/test.dart';

void main() {
  test('LlmImage JSON round trips base64 data and defaults mime', () {
    final image = LlmImage(id: 'img', mime: 'image/webp', bytes: Uint8List.fromList([1, 2, 3]));
    final json = image.toJson();
    expect(json['id'], 'img');
    expect(json['mime'], 'image/webp');
    expect(json['data'], base64Encode([1, 2, 3]));

    final restored = LlmImage.fromJson(jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
    expect(restored.id, 'img');
    expect(restored.mime, 'image/webp');
    expect(restored.bytes, [1, 2, 3]);
    expect(restored.hasBytes, isTrue);

    expect(const LlmImage(id: 'img').toJson().containsKey('data'), isFalse);
    expect(LlmImage.fromJson({'id': 'img'}).mime, 'image/png');
    expect(LlmImage.fromJson({'id': ' img ', 'mime': ''}).mime, '');
    expect(() => LlmImage.fromJson({'id': 'img', 'data': 'not-base64'}), throwsFormatException);
  });

  test('LlmMessage JSON keeps provider shape', () {
    const message = LlmMessage(
      role: LlmRole.assistant,
      content: '',
      reasoningContent: 'think',
      toolCalls: [LlmToolCall(id: 'c1', name: 'echo', arguments: '{"x":1}')],
      images: [LlmImage(id: 'i1')],
    );
    final json = message.toJson();
    expect(json, {
      'role': 'assistant',
      'content': '',
      'reasoning_content': 'think',
      'tool_calls': [
        {
          'id': 'c1',
          'type': 'function',
          'function': {'name': 'echo', 'arguments': '{"x":1}'},
        },
      ],
      'images': [
        {'id': 'i1', 'mime': 'image/png'},
      ],
    });

    final restored = LlmMessage.fromJson(jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
    expect(restored.role, LlmRole.assistant);
    expect(restored.content, '');
    expect(restored.reasoningContent, 'think');
    expect(restored.toolCalls.single.name, 'echo');
    expect(restored.toolCalls.single.arguments, '{"x":1}');
    expect(restored.images.single.id, 'i1');

    expect(() => LlmMessage.fromJson({'role': 'unknown'}), throwsArgumentError);
  });

  test('LlmToolCall JSON uses nested function shape', () {
    const call = LlmToolCall(id: 'c1', name: 'echo', arguments: '{"x":1}');
    expect(call.toJson(), {
      'id': 'c1',
      'type': 'function',
      'function': {'name': 'echo', 'arguments': '{"x":1}'},
    });

    final restored = LlmToolCall.fromJson(jsonDecode(jsonEncode(call.toJson())) as Map<String, dynamic>);
    expect(restored.id, 'c1');
    expect(restored.name, 'echo');
    expect(restored.arguments, '{"x":1}');

    expect(
      () => LlmToolCall.fromJson({
        'id': 'c2',
        'name': 'flat',
        'arguments': {'x': 2},
      }),
      throwsA(anything),
    );
  });

  test('LlmTool JSON round trips nested function definition', () {
    const tool = LlmTool(
      name: 'echo',
      description: 'desc',
      parameters: {
        'type': 'object',
        'properties': {
          'text': {'type': 'string'},
        },
      },
    );
    final json = tool.toJson();
    expect(json, {
      'type': 'function',
      'function': {
        'name': 'echo',
        'description': 'desc',
        'parameters': {
          'type': 'object',
          'properties': {
            'text': {'type': 'string'},
          },
        },
      },
    });

    final restored = LlmTool.fromJson(jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
    expect(restored.name, 'echo');
    expect(restored.description, 'desc');
    expect(restored.parameters, tool.parameters);
  });
}
