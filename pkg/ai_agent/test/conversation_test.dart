import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_agent/ai_agent.dart';
import 'package:test/test.dart';

void main() {
  test('conversation keeps visible and model transcripts independently', () {
    final convo = Conversation();
    convo.addUser('hello', images: const [LlmImage(id: 'img-1')]);
    convo.addAssistantLlm(const LlmMessage.assistant('\u003cthink\u003ewhy\u003c/think\u003eHello'));
    final call = LlmToolCall(id: 'call-1', name: 'echo', arguments: jsonEncode({'text': 'x'}));
    convo.addToolResult(
      call: call,
      result: ToolResult.ok('echo', data: jsonEncode({'full': 'x'})),
      toolName: 'echo',
    );

    final assistant = convo.messages.whereType<AgentAssistantMessage>().single;
    expect(assistant.text, 'Hello');
    expect(assistant.reasoningContent, 'why');
    expect(
      (jsonDecode(convo.messages.whereType<AgentToolMessage>().single.toolResult!.data) as Map)['full'],
      'x',
    );
    expect(convo.llmMessages.last.content, jsonEncode({'full': 'x'}));
    expect(convo.llmMessages.where((m) => m.role == LlmRole.assistant).single.content, 'Hello');

    final restored = Conversation.fromJson(convo.toJson());
    expect(restored.messages.length, convo.messages.length);
    expect(restored.llmMessages.length, convo.llmMessages.length);
    expect(restored.hasImages, isTrue);
    expect(
      (jsonDecode(restored.messages.whereType<AgentToolMessage>().single.toolResult!.data) as Map)['full'],
      'x',
    );
  });

  test('compact message rewrites derived LLM context without losing messages', () {
    final convo = Conversation();
    convo.addUser('first');
    convo.addAssistantLlm(const LlmMessage.assistant('first reply'));
    convo.addUser('second');
    convo.addCompactMessage(summary: 'summary');
    expect(convo.llmMessages.length, 2);
    expect(convo.llmMessages.first.content, 'Prior conversation summary:\nsummary');
    expect(convo.llmMessages.last.content, 'second');
    expect(convo.messages.length, 4);
  });

  test('peelAssistantThinkBlocks extracts think content', () {
    final peeled = peelAssistantThinkBlocks('<think>reasoning</think>answer');
    expect(peeled.think, 'reasoning');
    expect(peeled.reply, 'answer');
  });

  test('image bytes are serialized with the conversation', () {
    final bytes = Uint8List.fromList([1, 2, 3, 4]);
    final convo = Conversation()
      ..addUser(
        'look',
        images: [LlmImage(id: 'img', bytes: bytes)],
      );
    final raw = jsonDecode(jsonEncode(convo.toJson())) as Map<String, dynamic>;
    final restored = Conversation.fromJson(raw);
    expect(restored.messages.whereType<AgentUserMessage>().single.images.single.bytes, bytes);
    expect(restored.llmMessages.single.images.single.hasBytes, isTrue);
  });
}
