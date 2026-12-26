import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_chat.dart';
import 'package:client/repositories/ai/session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Future<void> _appendConversation(
  AIChatMessageStore store,
  AIChatSessionId id,
  Conversation conversation,
) async {
  for (final message in conversation.messages) {
    await store.appendMessage(id, message);
  }
}

void main() {
  late Directory temp;
  late AIChatMessageStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('openhare_ai_chat_test');
    store = AIChatMessageStore(directory: temp);
  });

  tearDown(() async {
    if (await temp.exists()) {
      await temp.delete(recursive: true);
    }
  });

  test('writes, reads and deletes a JSONL transcript file', () async {
    final id = const AIChatSessionId(value: 42);
    final imageBytes = Uint8List.fromList([9, 8, 7]);
    final conversation = Conversation()
      ..addUser(
        'hello',
        images: [LlmImage(id: 'img-1', bytes: imageBytes)],
      )
      ..addAssistantLlm(const LlmMessage.assistant('hi'));
    await _appendConversation(store, id, conversation);

    final file = File(p.join(temp.path, '42.jsonl'));
    expect(file.existsSync(), isTrue);
    final syncLoaded = store.readSync(id);
    expect(syncLoaded.length, 2);
    final first = syncLoaded.first as AgentUserMessage;
    expect(first.images.single.bytes, imageBytes);
    final asyncLoaded = await store.read(id);
    expect((asyncLoaded.first as AgentUserMessage).text, 'hello');
    expect((asyncLoaded.last as AgentAssistantMessage).text, 'hi');

    await store.delete(id);
    expect(file.existsSync(), isFalse);
  });

  test('transcript JSONL keeps message and tool result data', () async {
    final id = const AIChatSessionId(value: 12);
    await store.appendMessage(
      id,
      const AgentMessage.tool(
        toolName: 'ask',
        toolResult: ToolResult.ok('ask', data: '{"question":"pick one"}'),
      ),
    );
    final raw = await File(p.join(temp.path, '12.jsonl')).readAsString();
    final decoded = jsonDecode(const LineSplitter().convert(raw).single) as Map<String, dynamic>;
    expect(decoded['role'], 'tool');
    final message = decoded;
    expect((message['toolResult'] as Map<String, dynamic>)['data'], contains('pick one'));
    final restored = store.readSync(id);
    final toolMessage = restored.single as AgentToolMessage;
    expect(toolMessage.toolName, 'ask');
    expect((jsonDecode(toolMessage.toolResult!.data) as Map)['question'], 'pick one');
  });

  test('appends new messages without rewriting existing JSONL records', () async {
    final id = const AIChatSessionId(value: 8);
    await store.appendMessage(
      id,
      const AgentMessage.user(text: 'first'),
    );
    final file = File(p.join(temp.path, '8.jsonl'));
    final firstContent = await file.readAsString();
    final firstLineCount = const LineSplitter().convert(firstContent).length;

    await store.appendMessage(
      id,
      const AgentMessage.user(text: 'second'),
    );
    final secondContent = await file.readAsString();
    final secondLines = const LineSplitter().convert(secondContent);
    expect(secondContent.startsWith(firstContent), isTrue);
    expect(secondLines.length, greaterThan(firstLineCount));

    final reloaded = AIChatMessageStore(directory: temp).readSync(id);
    expect(reloaded.whereType<AgentUserMessage>().map((m) => m.text).toList(), ['first', 'second']);
  });

  test('compaction message rebuilds the derived LLM context', () async {
    final id = const AIChatSessionId(value: 9);
    final conversation = Conversation()
      ..addUser('q1')
      ..addAssistantLlm(const LlmMessage.assistant('a1'))
      ..addUser('q2');
    await _appendConversation(store, id, conversation);
    final file = File(p.join(temp.path, '9.jsonl'));
    final before = await file.readAsString();

    await store.appendMessage(
      id,
      const AgentMessage.compact(summary: 'summary'),
    );
    final after = await file.readAsString();
    expect(after.startsWith(before), isTrue);
    expect(after, contains('"role":"compact"'));

    final reloaded = AIChatMessageStore(directory: temp).readSync(id);
    expect(reloaded.length, 4);
    expect((reloaded.last as AgentCompactMessage).summary, 'summary');
    final loadedConversation = Conversation(reloaded);
    expect(loadedConversation.llmMessages.first.content, 'Prior conversation summary:\nsummary');
    expect(loadedConversation.llmMessages.last.content, 'q2');
    expect(loadedConversation.llmMessages.length, 2);
    expect(loadedConversation.messages.length, 4);
  });

  test('delete removes transcript file', () async {
    final id = const AIChatSessionId(value: 10);
    await store.appendMessage(
      id,
      const AgentMessage.user(text: 'hi'),
    );
    final file = File(p.join(temp.path, '10.jsonl'));
    expect(file.existsSync(), isTrue);

    await store.delete(id);
    expect(file.existsSync(), isFalse);
  });

  test('missing or corrupt transcript falls back safely', () async {
    final id = const AIChatSessionId(value: 7);
    expect(store.readSync(id), isEmpty);

    await File(p.join(temp.path, '7.jsonl')).writeAsString('not-json\n');
    expect(store.readSync(id), isEmpty);
    expect(await store.read(id), isEmpty);
  });

  test('skips malformed JSONL lines and keeps valid records', () async {
    final id = const AIChatSessionId(value: 11);
    final valid = jsonEncode(const AgentMessage.user(text: 'ok').toJson());
    await File(p.join(temp.path, '11.jsonl')).writeAsString('$valid\nnot-json\n$valid\n');
    final loaded = AIChatMessageStore(directory: temp).readSync(id);
    expect(loaded.whereType<AgentUserMessage>().map((m) => m.text).toList(), ['ok', 'ok']);
  });
}
