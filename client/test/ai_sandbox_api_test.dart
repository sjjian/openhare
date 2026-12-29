import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/services/ai/agent.dart';
import 'package:client/services/ai/tools.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:js_sandbox/js_sandbox.dart';

void main() {
  test('agent service exposes database tools and never exposes config or MCP tools', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final service = container.read(aIAgentServiceProvider.notifier);
    final docs = service.toolDocumentation;
    expect(docs, contains('sessions_open'));
    expect(docs, contains('queries_run'));
    expect(docs, contains('instances_list'));
    expect(docs, contains('instances_update'));
    expect(docs, contains('instances_delete'));
    expect(docs, isNot(contains('config')));
    expect(docs, isNot(contains('mcp')));
    expect(
      service.tools.map((tool) => tool.name),
      containsAll(['sessions_open', 'queries_run', 'instances_list']),
    );

    await expectLater(
      () => service.executeTool(
        name: 'settings_update',
        params: const {},
        sessionId: const AISessionId(value: 1),
        permissions: const AIPermissionPolicyModel(),
      ),
      throwsA(isA<ScriptCallException>().having((e) => e.code, 'code', 'method_not_found')),
    );
  });

  test('sandbox API only exposes query result retrieval', () {
    const docs = kSandboxApiDocumentation;
    expect(docs, contains('getQueryResult'));
    expect(docs, isNot(contains('sessions_')));
    expect(docs, isNot(contains('queries_run')));
    expect(docs, isNot(contains('instances_')));
  });
}
