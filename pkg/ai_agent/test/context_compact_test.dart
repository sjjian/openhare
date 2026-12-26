import 'package:ai_agent/ai_agent.dart';
import 'package:test/test.dart';

void main() {
  test('stubOldToolResults keeps last turn and hides old payloads and images', () {
    final messages = [
      const LlmMessage.user('first', images: [LlmImage(id: 'a')]),
      const LlmMessage.assistant(''),
      const LlmMessage.tool(toolCallId: 'c1', content: '{"rows":[1,2,3]}', name: 'execute_query'),
      const LlmMessage.user('second'),
      const LlmMessage.tool(toolCallId: 'c2', content: '{"rows":[4]}', name: 'execute_query'),
    ];
    final stubbed = stubOldToolResults(messages);
    expect(stubbed.first.content, contains('[image]'));
    expect(stubbed.first.images, isEmpty);
    expect(stubbed[2].content, startsWith('omitted: execute_query'));
    expect(stubbed.last.content, '{"rows":[4]}');
  });

  test('compactLlmMessages replaces old turns with summary when over threshold', () async {
    final long = List.filled(500, 'x').join();
    final messages = [
      LlmMessage.user('first $long'),
      const LlmMessage.assistant('done'),
      const LlmMessage.user('second'),
      const LlmMessage.assistant('latest'),
    ];
    final result = await compactLlmMessages(
      messages: messages,
      window: 100,
      force: true,
      summarize: (source) async => 'summary of ${source.length} chars',
    );
    expect(result.first.content, startsWith('Prior conversation summary:'));
    expect(result.last.content, 'latest');
    expect(result.any((m) => m.content.contains('second')), isTrue);
  });

  test('detects overflow messages', () {
    expect(isContextOverflowMessage('maximum context length exceeded'), isTrue);
    expect(isContextOverflowMessage('network error'), isFalse);
  });
}
