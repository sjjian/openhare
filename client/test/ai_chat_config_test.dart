import 'dart:convert';

import 'package:client/models/ai_chat_permission.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/repositories/ai/permission.dart';
import 'package:client/services/ai/prompt.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tool permission policy round trips rules and resolves strictly', () {
    const policy = AIChatPermissionPolicyModel(
      rules: [
        AIChatPermissionRuleModel(
          permissionTypeId: 'tool_call',
          action: AIChatPermissionAction.write,
          decision: AIChatPermissionDecision.allow,
        ),
        AIChatPermissionRuleModel(
          permissionTypeId: 'tool_call',
          action: AIChatPermissionAction.update,
          decision: AIChatPermissionDecision.deny,
        ),
        AIChatPermissionRuleModel(
          permissionTypeId: 'tool_call',
          action: AIChatPermissionAction.update,
          target: 'instances_update',
          decision: AIChatPermissionDecision.ask,
        ),
      ],
    );
    final restored = AIChatPermissionPolicyModel.fromJson(
      jsonDecode(jsonEncode(policy.toJson())) as Map<String, dynamic>,
    );
    expect(
      resolveAIChatPermission(
        policy: restored,
        type: AIChatPermissionTypes.toolCall,
        action: AIChatPermissionAction.query,
        target: 'queries_run',
      ),
      AIChatPermissionDecision.allow,
    );
    expect(
      resolveAIChatPermission(
        policy: restored,
        type: AIChatPermissionTypes.toolCall,
        action: AIChatPermissionAction.write,
        target: 'instances_create',
      ),
      AIChatPermissionDecision.allow,
    );
    expect(
      resolveAIChatPermission(
        policy: restored,
        type: AIChatPermissionTypes.toolCall,
        action: AIChatPermissionAction.update,
        target: 'instances_update',
        mode: AIChatPermissionMode.headless,
      ),
      AIChatPermissionDecision.deny,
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

  test('AI chat prompt includes sessions, tools and sandbox API docs', () {
    final prompt = genAIChatSystemPrompt(
      sessions: '- session_id=a, instance=mysql',
      tools: 'queries_run({sessionId, sql})',
      api: 'getQueryResult(queryId)',
    );
    expect(prompt, contains('session_id=a'));
    expect(prompt, contains('queries_run'));
    expect(prompt, contains('run_script'));
    expect(prompt, contains('getQueryResult'));
    expect(prompt, contains('ask'));
  });
}
