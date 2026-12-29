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

  test('permission storage codec writes versioned stable JSON', () {
    const policy = AIPermissionPolicyModel(
      rules: [
        AIPermissionRuleModel(
          permissionTypeId: 'tool_call',
          action: AIPermissionAction.write,
          target: 'instances_update',
          decision: AIPermissionDecision.ask,
        ),
      ],
    );
    final raw = encodeAIPermissionPolicyStorage(policy);
    final encoded = jsonDecode(raw) as Map<String, dynamic>;
    expect(encoded['version'], 1);
    final encodedRules = encoded['rules'] as List;
    expect((encodedRules.single as Map)['action'], 'write');
    expect((encodedRules.single as Map)['decision'], 'ask');
    expect((encodedRules.single as Map)['target'], 'instances_update');

    final restored = decodeAIPermissionPolicyStorage(raw);
    expect(restored.rules.single.permissionTypeId, 'tool_call');
    expect(restored.rules.single.action, AIPermissionAction.write);
    expect(restored.rules.single.decision, AIPermissionDecision.ask);
    expect(restored.rules.single.target, 'instances_update');
  });

  test('permission storage decoder is tolerant and keeps legacy rules readable', () {
    expect(decodeAIPermissionPolicyStorage(null).rules, isEmpty);
    expect(decodeAIPermissionPolicyStorage('').rules, isEmpty);
    expect(decodeAIPermissionPolicyStorage('not-json').rules, isEmpty);

    final legacy = jsonEncode({
      'rules': [
        {
          'permissionTypeId': 'tool_call',
          'action': 'read',
          'target': null,
          'decision': 'allow',
        },
        {
          'permissionTypeId': 'tool_call',
          'action': 'unknown',
          'decision': 'allow',
        },
        {
          'permissionTypeId': 'tool_call',
          'action': 'write',
          'target': 'sessions_open',
          'decision': 'unknown',
        },
      ],
    });
    final decoded = decodeAIPermissionPolicyStorage(legacy);
    expect(decoded.rules.length, 2);
    expect(decoded.rules.first.action, AIPermissionAction.read);
    expect(decoded.rules.first.decision, AIPermissionDecision.allow);
    expect(decoded.rules.last.action, AIPermissionAction.write);
    expect(decoded.rules.last.target, 'sessions_open');
    expect(decoded.rules.last.decision, AIPermissionDecision.deny);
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
