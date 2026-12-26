import 'dart:async';
import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:test/test.dart';

import 'test_provider.dart';

AgentTool _echoTool({List<Map<String, Object?>>? calls, ToolRisk risk = ToolRisk.readOnly}) {
  return AgentTool(
    definition: const LlmTool(
      name: 'echo',
      description: 'Echo input.',
      parameters: {
        'type': 'object',
        'properties': {
          'text': {'type': 'string'},
        },
        'required': ['text'],
      },
    ),
    risk: risk,
    execute: (argumentsJson) async {
      final args = {for (final entry in (jsonDecode(argumentsJson) as Map).entries) '${entry.key}': entry.value};
      calls?.add(args);
      return AgentToolResult.ok(
        ToolResult.ok('echo', data: jsonEncode({'status': 'ok', 'echo': args['text'], 'full': true})),
      );
    },
  );
}

LlmToolCall _call(String name, Map<String, Object?> args, {String id = 'call-1'}) =>
    LlmToolCall(id: id, name: name, arguments: jsonEncode(args));

void main() {
  test('runs a tool call and finishes with the reply', () async {
    final recorded = <Map<String, Object?>>[];
    final provider = ScriptedProvider([
      [
        LlmTextDelta('let me check'),
        LlmToolCalls([
          _call('echo', {'text': 'hello'}),
        ]),
        const LlmFinished(
          finishReason: 'tool_calls',
          usage: LlmUsage(promptTokens: 10, completionTokens: 5, totalTokens: 15),
        ),
      ],
      [
        const LlmTextDelta('done'),
        const LlmFinished(usage: LlmUsage(promptTokens: 20, completionTokens: 3, totalTokens: 23)),
      ],
    ]);
    final convo = Conversation();
    final loop = AgentLoop(
      provider: provider,
      tools: [_echoTool(calls: recorded)],
      conversation: convo,
      systemPrompt: 'system',
    );
    final turn = await loop.run('hi');
    expect(turn.isOk, isTrue);
    expect(turn.reply, 'done');
    expect(recorded.single['text'], 'hello');
    final visibleTool = convo.messages.whereType<AgentToolMessage>().single;
    expect(visibleTool.toolName, 'echo');
    expect(
      (jsonDecode(visibleTool.toolResult!.data) as Map)['full'],
      isTrue,
    );
    final toolMessage = convo.llmMessages.lastWhere((m) => m.role == LlmRole.tool);
    expect(toolMessage.toolCallId, 'call-1');
    expect(toolMessage.content, contains('"echo":"hello"'));
  });

  test('declined approval writes cancelled tool result and skips execution', () async {
    final recorded = <Map<String, Object?>>[];
    final provider = ScriptedProvider([
      [
        LlmToolCalls([
          _call('echo', {'text': 'danger'}),
        ]),
        const LlmFinished(finishReason: 'tool_calls'),
      ],
    ]);
    final convo = Conversation();
    final loop = AgentLoop(
      provider: provider,
      tools: [_echoTool(calls: recorded, risk: ToolRisk.destructive)],
      conversation: convo,
      systemPrompt: '',
      askApproval: (pending) async {
        expect(pending.items.single.call.name, 'echo');
        return false;
      },
    );
    final turn = await loop.run('do it');
    expect(turn.cancelled, isTrue);
    expect(recorded, isEmpty);
    expect(convo.llmMessages.last.content, contains('cancelled'));
  });

  test('approved tool runs', () async {
    final recorded = <Map<String, Object?>>[];
    final provider = ScriptedProvider([
      [
        LlmToolCalls([
          _call('echo', {'text': 'ok'}),
        ]),
        const LlmFinished(finishReason: 'tool_calls'),
      ],
      [
        const LlmTextDelta('finished'),
        const LlmFinished(),
      ],
    ]);
    final loop = AgentLoop(
      provider: provider,
      tools: [_echoTool(calls: recorded, risk: ToolRisk.write)],
      conversation: Conversation(),
      systemPrompt: '',
      askApproval: (_) async => true,
    );
    final turn = await loop.run('do it');
    expect(turn.isOk, isTrue);
    expect(recorded.single['text'], 'ok');
  });

  test('business can register a custom ask-like tool', () async {
    final provider = ScriptedProvider([
      [
        LlmToolCalls([
          _call('ask', {
            'question': 'Which one?',
            'options': [
              {'id': 'a', 'label': 'A'},
              {'id': 'b', 'label': 'B'},
            ],
          }),
        ]),
        const LlmFinished(finishReason: 'tool_calls'),
      ],
      [
        const LlmTextDelta('picked A'),
        const LlmFinished(),
      ],
    ]);
    final askTool = AgentTool(
      definition: const LlmTool(
        name: 'ask',
        description: 'Ask the user a question.',
        parameters: {'type': 'object'},
      ),
      execute: (argumentsJson) async {
        final args = jsonDecode(argumentsJson) as Map;
        expect(args['question'], 'Which one?');
        return AgentToolResult.ok(
          ToolResult.ok('ask', data: jsonEncode({'status': 'ok', 'id': 'a', 'label': 'A'})),
        );
      },
    );
    final convo = Conversation();
    final loop = AgentLoop(
      provider: provider,
      tools: [askTool],
      conversation: convo,
      systemPrompt: '',
    );
    final turn = await loop.run('help');
    expect(turn.reply, 'picked A');
    expect(provider.requests.first.tools.single.name, 'ask');
    expect(convo.llmMessages.where((m) => m.role == LlmRole.tool).single.content, contains('"id":"a"'));
  });

  test('unknown tool becomes failed tool result without throwing', () async {
    final provider = ScriptedProvider([
      [
        LlmToolCalls([_call('missing', {})]),
        const LlmFinished(finishReason: 'tool_calls'),
      ],
      [
        const LlmTextDelta('recovered'),
        const LlmFinished(),
      ],
    ]);
    final convo = Conversation();
    final loop = AgentLoop(provider: provider, tools: const [], conversation: convo, systemPrompt: '');
    final turn = await loop.run('x');
    expect(turn.reply, 'recovered');
    expect(convo.messages.whereType<AgentToolMessage>().single.isError, isTrue);
  });

  test('declining compaction stops the turn; accepting compacts and continues', () async {
    final provider = ScriptedProvider([
      [
        LlmToolCalls([
          _call('echo', {'text': 'x'}),
        ]),
        const LlmFinished(
          finishReason: 'tool_calls',
          usage: LlmUsage(promptTokens: 120, completionTokens: 2, totalTokens: 122),
        ),
      ],
    ]);
    var asked = 0;
    final loop = AgentLoop(
      provider: provider,
      tools: [_echoTool()],
      conversation: Conversation(),
      systemPrompt: '',
      contextWindowTokens: 100,
      askCompact: () async {
        asked++;
        return false;
      },
    );
    final turn = await loop.run('hi');
    expect(asked, 1);
    expect(turn.cancelled, isTrue);
  });

  test('initial prompt tokens trigger compaction confirmation before first call', () async {
    final provider = ScriptedProvider([
      [
        const LlmTextDelta('should not be called'),
      ],
    ]);
    var asked = 0;
    final loop = AgentLoop(
      provider: provider,
      tools: const [],
      conversation: Conversation(),
      systemPrompt: '',
      contextWindowTokens: 100,
      initialPromptTokens: 120,
      askCompact: () async {
        asked++;
        return false;
      },
    );
    final turn = await loop.run('hi');
    expect(asked, 1);
    expect(turn.cancelled, isTrue);
    expect(provider.requests, isEmpty);
  });

  test('overflow error triggers compaction retry when accepted', () async {
    final long = List.filled(500, 'x').join();
    final provider = ScriptedProvider([
      [
        LlmError('maximum context length exceeded'),
      ],
      [
        const LlmTextDelta('summary'),
        const LlmFinished(),
      ],
      [
        const LlmTextDelta('retried'),
        const LlmFinished(),
      ],
    ]);
    final convo = Conversation();
    convo.addUser('older $long');
    convo.addAssistantLlm(const LlmMessage.assistant('older answer'));
    var asked = 0;
    final loop = AgentLoop(
      provider: provider,
      tools: const [],
      conversation: convo,
      systemPrompt: '',
      contextWindowTokens: 100,
      askCompact: () async {
        asked++;
        return true;
      },
    );
    final turn = await loop.run('new question $long');
    expect(asked, 1);
    expect(turn.isOk, isTrue);
    expect(turn.reply, 'retried');
    expect(convo.llmMessages.first.content, startsWith('Prior conversation summary:'));
  });

  test('cancel while waiting for approval completes without hanging', () async {
    final pendingCompleter = Completer<bool>();
    final provider = ScriptedProvider([
      [
        LlmToolCalls([
          _call('echo', {'text': 'x'}),
        ]),
        const LlmFinished(finishReason: 'tool_calls'),
      ],
    ]);
    final loop = AgentLoop(
      provider: provider,
      tools: [_echoTool(risk: ToolRisk.destructive)],
      conversation: Conversation(),
      systemPrompt: '',
      askApproval: (_) => pendingCompleter.future,
    );
    final future = loop.run('go');
    await Future<void>.delayed(Duration.zero);
    loop.cancel();
    pendingCompleter.complete(false);
    final turn = await future;
    expect(turn.cancelled, isTrue);
  });
}
