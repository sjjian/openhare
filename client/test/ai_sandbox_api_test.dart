import 'package:client/models/ai_chat.dart';
import 'package:client/repositories/ai/sandbox_api.dart';
import 'package:client/repositories/ai/tool_api.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:js_sandbox/js_sandbox.dart';

void main() {
  test('tool repo exposes database tools and never exposes config or MCP tools', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final repo = container.read(aiChatToolRepoProvider);
    final docs = repo.documentation();
    expect(docs, contains('sessions_open'));
    expect(docs, contains('queries_run'));
    expect(docs, contains('instances_list'));
    expect(docs, contains('instances_update'));
    expect(docs, contains('instances_delete'));
    expect(docs, isNot(contains('config')));
    expect(docs, isNot(contains('mcp')));
    expect(repo.tools.map((tool) => tool.name), containsAll(['sessions_open', 'queries_run', 'instances_list']));

    await expectLater(
      () => repo.invoke(
        sessionId: const AIChatSessionId(value: 1),
        name: 'settings_update',
        params: const {},
      ),
      throwsA(isA<ScriptCallException>().having((e) => e.code, 'code', 'method_not_found')),
    );
  });

  test('sandbox API only exposes query result retrieval', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final repo = container.read(aiChatSandboxApiRepoProvider);
    final docs = repo.documentation();
    expect(docs, contains('getQueryResult'));
    expect(docs, isNot(contains('sessions_')));
    expect(docs, isNot(contains('queries_run')));
    expect(docs, isNot(contains('instances_')));
  });
}
