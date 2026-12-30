import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_agent/ai_agent.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  test('streams text, reasoning, tool calls and usage from SSE', () async {
    final sse = [
      'data: {"choices":[{"delta":{"reasoning_content":"think"}}]}',
      'data: {"choices":[{"delta":{"content":"hello"}}]}',
      'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1","function":{"name":"echo","arguments":"{\\"text\\":"}}]}}]}',
      'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\\"hi\\"}"}}]}}]}',
      'data: {"choices":[{"delta":{},"finish_reason":"tool_calls"}],"usage":{"prompt_tokens":11,"completion_tokens":7,"total_tokens":18}}',
      'data: [DONE]',
    ].join('\n');
    late Map<String, Object?> sentBody;
    final client = MockClient.streaming((request, bodyStream) async {
      final raw = await utf8.decodeStream(bodyStream);
      sentBody = jsonDecode(raw) as Map<String, Object?>;
      return http.StreamedResponse(
        Stream.value(utf8.encode(sse)),
        200,
        headers: {'content-type': 'text/event-stream'},
      );
    });
    final provider = OpenAiCompatibleProvider(
      apiKey: 'key',
      baseUrl: 'https://example.test/v1',
      model: 'test-model',
      client: client,
      vision: true,
      readImage: (id) async => Uint8List.fromList([1, 2, 3]),
    );
    final events = await provider
        .complete(
          LlmRequest(
            messages: const [
              LlmMessage.system('sys'),
              LlmMessage.user('look', images: [LlmImage(id: 'img')]),
            ],
            tools: const [
              LlmTool(
                name: 'echo',
                description: 'echo',
                parameters: {
                  'type': 'object',
                  'properties': {
                    'text': {'type': 'string'},
                  },
                },
              ),
            ],
          ),
        )
        .toList();
    expect(sentBody['model'], 'test-model');
    expect(sentBody['stream'], true);
    final messages = sentBody['messages'] as List;
    final userContent = (messages[1] as Map)['content'] as List;
    expect(userContent.any((part) => (part as Map)['type'] == 'image_url'), isTrue);

    final reasoning = events.whereType<LlmReasoningDelta>().map((e) => e.text).join();
    final text = events.whereType<LlmTextDelta>().map((e) => e.text).join();
    final calls = events.whereType<LlmToolCalls>().single.calls;
    final finished = events.whereType<LlmFinished>().single;
    expect(reasoning, 'think');
    expect(text, 'hello');
    expect(calls.single.name, 'echo');
    expect(jsonDecode(calls.single.arguments), {'text': 'hi'});
    expect(finished.usage?.totalTokens, 18);
    expect(provider.totalTokens, 18);
  });

  test('accumulates total tokens across completions', () async {
    var call = 0;
    final client = MockClient((request) async {
      call++;
      return http.Response(
        jsonEncode({
          'choices': [
            {
              'message': {'role': 'assistant', 'content': 'ok'},
              'finish_reason': 'stop',
            },
          ],
          'usage': {
            'prompt_tokens': call * 10,
            'completion_tokens': 2,
            'total_tokens': call * 10 + 2,
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final provider = OpenAiCompatibleProvider(
      apiKey: 'key',
      baseUrl: 'https://example.test/v1',
      model: 'm',
      client: client,
    );
    await provider.completeOnce(const LlmRequest(messages: [LlmMessage.user('one')]));
    await provider.completeOnce(const LlmRequest(messages: [LlmMessage.user('two')]));
    expect(provider.totalTokens, 12 + 22);
  });

  test('encodes assistant tool calls and tool results for the next request', () async {
    final bodies = <Map<String, Object?>>[];
    final client = MockClient.streaming((request, bodyStream) async {
      bodies.add(jsonDecode(await utf8.decodeStream(bodyStream)) as Map<String, Object?>);
      return http.StreamedResponse(
        Stream.value(
          utf8.encode(
            jsonEncode({
              'choices': [
                {
                  'message': {'role': 'assistant', 'content': 'ok'},
                  'finish_reason': 'stop',
                },
              ],
            }),
          ),
        ),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final provider = OpenAiCompatibleProvider(
      apiKey: 'key',
      baseUrl: 'https://example.test/v1/',
      model: 'm',
      client: client,
    );
    final call = LlmToolCall(id: 'c1', name: 'echo', arguments: jsonEncode({'text': 'x'}));
    final result = await provider.completeOnce(
      LlmRequest(
        messages: [
          const LlmMessage.user('go'),
          LlmMessage.assistant('', toolCalls: [call]),
          const LlmMessage.tool(toolCallId: 'c1', content: '{"ok":true}', name: 'echo'),
        ],
      ),
    );
    expect(result.text, 'ok');
    final messages = bodies.single['messages'] as List;
    expect((messages[1] as Map)['tool_calls'], isA<List>());
    expect((messages[2] as Map)['tool_call_id'], 'c1');
  });
  test('fetches and sorts model ids from /models', () async {
    late http.Request captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(
        jsonEncode({
          'object': 'list',
          'data': [
            {'id': 'z-model', 'object': 'model'},
            {'id': 'a-model', 'object': 'model'},
            {'id': 'a-model', 'object': 'model'},
            {'id': '  '},
            {'object': 'model'},
          ],
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final provider = OpenAiCompatibleProvider(
      apiKey: 'secret',
      baseUrl: 'https://example.test/v1',
      client: client,
    );
    final models = await provider.fetchModels();
    expect(models, ['a-model', 'z-model']);
    expect(captured.url.toString(), 'https://example.test/v1/models');
    expect(captured.headers['authorization'], 'Bearer secret');
  });

  test('fetches models when base url already ends with /models', () async {
    late Uri requested;
    final client = MockClient((request) async {
      requested = request.url;
      return http.Response(
        jsonEncode({
          'data': [
            {'id': 'm1'},
          ],
        }),
        200,
      );
    });
    final provider = OpenAiCompatibleProvider(
      apiKey: '',
      baseUrl: 'https://example.test/v1/models',
      client: client,
    );
    expect(await provider.fetchModels(), ['m1']);
    expect(requested.toString(), 'https://example.test/v1/models');
  });

  test('fetchModels reports HTTP and malformed responses', () async {
    final failing = OpenAiCompatibleProvider(
      apiKey: 'secret',
      baseUrl: 'https://example.test/v1',
      client: MockClient((_) async => http.Response('denied', 401)),
    );
    await expectLater(failing.fetchModels(), throwsA(isA<LlmException>()));
    final malformed = OpenAiCompatibleProvider(
      apiKey: 'secret',
      baseUrl: 'https://example.test/v1',
      client: MockClient((_) async => http.Response('not json', 200)),
    );
    await expectLater(malformed.fetchModels(), throwsA(isA<LlmException>()));
    final missingList = OpenAiCompatibleProvider(
      apiKey: 'secret',
      baseUrl: 'https://example.test/v1',
      client: MockClient((_) async => http.Response('{}', 200)),
    );
    await expectLater(missingList.fetchModels(), throwsA(isA<LlmException>()));
  });
  test('OpenCode Go base URL resolves its models endpoint, session header and filters non-chat entries', () async {
    late Uri requested;
    late Map<String, String> requestedHeaders;
    final client = MockClient((request) async {
      requested = request.url;
      requestedHeaders = request.headers;
      return http.Response(
        jsonEncode({
          'data': [
            {
              'id': 'chat-model',
              'type': 'chat',
              'api': {
                'chat-completions': {'base_url': 'https://opencode.ai/inference/go/openai/v1'},
              },
            },
            {
              'id': 'messages-only',
              'type': 'chat',
              'api': {
                'messages': {'base_url': 'https://opencode.ai/inference/go/anthropic/v1'},
              },
            },
            {'id': 'embed-model', 'type': 'embedding'},
          ],
        }),
        200,
      );
    });
    final provider = OpenAiCompatibleProvider(
      apiKey: 'key',
      baseUrl: 'https://opencode.ai/inference/go/openai/v1',
      client: client,
    );
    expect(await provider.fetchModels(), ['chat-model']);
    expect(requested.toString(), 'https://opencode.ai/inference/go/v1/models');
    expect(requestedHeaders['x-opencode-session'], startsWith('ses_'));
  });
}
