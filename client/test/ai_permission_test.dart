import 'dart:convert';

import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/services/ai/prompt.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tool permission policy round trips rules and resolves strictly', () {
    const policy = AIPermissionPolicyModel(
      rules: [
        AIPermissionRuleModel(
          permissionTypeId: 'tool_call',
          action: AIPermissionAction.write,
          decision: AIPermissionDecision.allow,
        ),
        AIPermissionRuleModel(
          permissionTypeId: 'tool_call',
          action: AIPermissionAction.update,
          decision: AIPermissionDecision.deny,
        ),
        AIPermissionRuleModel(
          permissionTypeId: 'tool_call',
          action: AIPermissionAction.update,
          target: 'instances_update',
          decision: AIPermissionDecision.ask,
        ),
      ],
    );
    final restored = AIPermissionPolicyModel.fromJson(
      jsonDecode(jsonEncode(policy.toJson())) as Map<String, dynamic>,
    );
    expect(
      resolveAIPermission(
        policy: restored,
        type: AIPermissionTypes.toolCall,
        action: AIPermissionAction.query,
        target: 'queries_run',
      ),
      AIPermissionDecision.allow,
    );
    expect(
      resolveAIPermission(
        policy: restored,
        type: AIPermissionTypes.toolCall,
        action: AIPermissionAction.write,
        target: 'instances_create',
      ),
      AIPermissionDecision.allow,
    );
    expect(
      resolveAIPermission(
        policy: restored,
        type: AIPermissionTypes.toolCall,
        action: AIPermissionAction.update,
        target: 'instances_update',
        mode: AIPermissionMode.headless,
      ),
      AIPermissionDecision.deny,
    );
  });

  test('MCP config JSON round trip keeps server settings', () {
    const config = McpConfigModel(
      enabled: true,
      port: 9000,
      token: 'secret',
    );
    final restored = McpConfigModel.fromJson(
      jsonDecode(jsonEncode(config.toJson())) as Map<String, dynamic>,
    );
    expect(restored.enabled, isTrue);
    expect(restored.port, 9000);
    expect(restored.token, 'secret');
  });

  test('AI prompt includes tools and sandbox API docs', () {
    final prompt = genAISystemPrompt(
      tools: 'queries_run({sessionId, sql})',
      api: 'getQueryResult(queryId)',
    );
    expect(prompt, contains('sessions_list'));
    expect(prompt, contains('queries_run'));
    expect(prompt, contains('run_script'));
    expect(prompt, contains('getQueryResult'));
    expect(prompt, contains('ask'));
  });
}
