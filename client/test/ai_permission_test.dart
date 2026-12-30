import 'dart:convert';

import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/services/ai/prompt.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('permission policy resolves SQL and platform capabilities independently', () {
    const policy = AIPermissionPolicyModel(
      rules: [
        AIPermissionRuleModel(
          capability: AIPermissionCapability.sqlModify,
          decision: AIPermissionDecision.allow,
        ),
        AIPermissionRuleModel(
          capability: AIPermissionCapability.platformCreate,
          decision: AIPermissionDecision.deny,
        ),
        AIPermissionRuleModel(
          capability: AIPermissionCapability.platformCreate,
          target: 'instances_update',
          decision: AIPermissionDecision.ask,
        ),
        AIPermissionRuleModel(
          capability: AIPermissionCapability.platformDelete,
          decision: AIPermissionDecision.deny,
        ),
        AIPermissionRuleModel(
          capability: AIPermissionCapability.platformDelete,
          target: 'instances_delete',
          decision: AIPermissionDecision.allow,
        ),
      ],
    );
    final restored = AIPermissionPolicyModel.fromJson(
      jsonDecode(jsonEncode(policy.toJson())) as Map<String, dynamic>,
    );
    expect(
      resolveAIPermission(
        policy: restored,
        capability: AIPermissionCapability.sqlQuery,
        target: 'queries_run',
      ),
      AIPermissionDecision.allow,
    );
    expect(
      resolveAIPermission(
        policy: restored,
        capability: AIPermissionCapability.sqlModify,
        target: 'queries_run',
      ),
      AIPermissionDecision.allow,
    );
    expect(
      resolveAIPermission(
        policy: restored,
        capability: AIPermissionCapability.platformCreate,
        target: 'instances_create',
      ),
      AIPermissionDecision.deny,
    );
    expect(
      resolveAIPermission(
        policy: restored,
        capability: AIPermissionCapability.platformCreate,
        target: 'instances_update',
        mode: AIPermissionMode.headless,
      ),
      AIPermissionDecision.deny,
    );
    expect(
      resolveAIPermission(
        policy: restored,
        capability: AIPermissionCapability.platformDelete,
        target: 'instances_delete',
      ),
      AIPermissionDecision.allow,
    );
  });

  test('SQL and platform defaults can be configured independently', () {
    const policy = AIPermissionPolicyModel();
    expect(
      resolveAIPermission(policy: policy, capability: AIPermissionCapability.sqlQuery),
      AIPermissionDecision.allow,
    );
    expect(resolveAIPermission(policy: policy, capability: AIPermissionCapability.sqlModify), AIPermissionDecision.ask);
    expect(
      resolveAIPermission(policy: policy, capability: AIPermissionCapability.sqlDangerous),
      AIPermissionDecision.ask,
    );
    expect(
      resolveAIPermission(policy: policy, capability: AIPermissionCapability.platformCreate),
      AIPermissionDecision.ask,
    );
    expect(
      resolveAIPermission(policy: policy, capability: AIPermissionCapability.platformDelete),
      AIPermissionDecision.ask,
    );

    final readOnly = withAIPermissionRule(
      policy,
      const AIPermissionRuleModel(
        capability: AIPermissionCapability.sqlModify,
        decision: AIPermissionDecision.deny,
      ),
    );
    expect(
      resolveAIPermission(policy: readOnly, capability: AIPermissionCapability.sqlModify),
      AIPermissionDecision.deny,
    );
    expect(
      resolveAIPermission(policy: readOnly, capability: AIPermissionCapability.sqlQuery),
      AIPermissionDecision.allow,
    );
    expect(
      resolveAIPermission(policy: readOnly, capability: AIPermissionCapability.platformCreate),
      AIPermissionDecision.ask,
    );
  });

  test('permission storage codec writes versioned stable JSON with session limit', () {
    const policy = AIPermissionPolicyModel(
      rules: [
        AIPermissionRuleModel(
          capability: AIPermissionCapability.platformCreate,
          target: 'instances_update',
          decision: AIPermissionDecision.ask,
        ),
      ],
      maxOpenSessions: 3,
    );
    final raw = encodeAIPermissionPolicyStorage(policy);
    final encoded = jsonDecode(raw) as Map<String, dynamic>;
    expect(encoded['version'], 2);
    expect(encoded['maxOpenSessions'], 3);
    final encodedRules = encoded['rules'] as List;
    expect((encodedRules.single as Map)['capability'], 'platform.create');
    expect((encodedRules.single as Map)['decision'], 'ask');
    expect((encodedRules.single as Map)['target'], 'instances_update');

    final restored = decodeAIPermissionPolicyStorage(raw);
    expect(restored.rules.single.capability, AIPermissionCapability.platformCreate);
    expect(restored.rules.single.decision, AIPermissionDecision.ask);
    expect(restored.rules.single.target, 'instances_update');
    expect(restored.maxOpenSessions, 3);
  });

  test('permission storage decoder tolerates malformed rules', () {
    expect(decodeAIPermissionPolicyStorage(null).rules, isEmpty);
    expect(decodeAIPermissionPolicyStorage('').rules, isEmpty);
    expect(decodeAIPermissionPolicyStorage('not-json').rules, isEmpty);

    final malformed = jsonEncode({
      'version': 2,
      'maxOpenSessions': 500,
      'rules': [
        {'capability': 'sql.modify', 'decision': 'allow', 'target': null},
        {'capability': 'unknown', 'decision': 'allow'},
        {'capability': 'sql.dangerous', 'decision': 'unknown'},
      ],
    });
    final decoded = decodeAIPermissionPolicyStorage(malformed);
    expect(decoded.rules.length, 2);
    expect(decoded.rules.first.capability, AIPermissionCapability.sqlModify);
    expect(decoded.rules.first.decision, AIPermissionDecision.allow);
    expect(decoded.rules.last.capability, AIPermissionCapability.sqlDangerous);
    expect(decoded.rules.last.decision, AIPermissionDecision.deny);
    expect(decoded.maxOpenSessions, maxAIPermissionMaxOpenSessions);
  });

  test('MCP default policy is read-only and ignores app defaults', () {
    const policy = defaultMcpPermissionPolicy;
    expect(
      resolveAIPermission(policy: policy, capability: AIPermissionCapability.sqlQuery),
      AIPermissionDecision.allow,
    );
    for (final capability in [
      AIPermissionCapability.sqlModify,
      AIPermissionCapability.sqlDangerous,
      AIPermissionCapability.platformCreate,
      AIPermissionCapability.platformDelete,
    ]) {
      expect(
        resolveAIPermission(policy: policy, capability: capability, mode: AIPermissionMode.headless),
        AIPermissionDecision.deny,
        reason: capability.name,
      );
    }
    expect(policy.maxOpenSessions, defaultAIPermissionMaxOpenSessions);
  });

  test('MCP config JSON round trip keeps server settings and permissions', () {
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
    expect(restored.permissions, defaultMcpPermissionPolicy);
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
    expect(prompt, contains('query_cancelled'));
    expect(prompt, contains('user manually cancelled'));
    expect(prompt, contains('sessions_open reuses the existing session'));
    expect(prompt, contains('newest 50 query records'));
    expect(prompt, contains('sql.query'));
    expect(prompt, contains('sql.modify'));
    expect(prompt, contains('sql.dangerous'));
    expect(prompt, contains('platform.create'));
    expect(prompt, contains('platform.delete'));
    expect(prompt, contains('allow, ask, or deny'));
    expect(prompt, contains('maximum number of open database sessions'));
  });
}
