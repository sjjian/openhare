// ignore_for_file: invalid_annotation_target

import 'dart:convert';

import 'package:freezed_annotation/freezed_annotation.dart';

part 'ai_permission.freezed.dart';
part 'ai_permission.g.dart';

/// 权限所属领域：SQL 数据操作与该平台能力，两套权限互不绑定。
enum AIPermissionDomain {
  sql,
  platform,
}

/// 权限能力项。
///
/// SQL：查询 / 修改 / 高危，对应 [AIPermissionDomain.sql]；
/// 平台：创建资源 / 删除资源，对应 [AIPermissionDomain.platform]。
/// 查看信息、打开/关闭会话、切换 schema、展示组件等不设权限。
enum AIPermissionCapability {
  @JsonValue('sql.query')
  sqlQuery,
  @JsonValue('sql.modify')
  sqlModify,
  @JsonValue('sql.dangerous')
  sqlDangerous,
  @JsonValue('platform.create')
  platformCreate,
  @JsonValue('platform.delete')
  platformDelete,
}

/// 权限决策结果。
enum AIPermissionDecision {
  @JsonValue('allow')
  allow,
  @JsonValue('ask')
  ask,
  @JsonValue('deny')
  deny,
}

/// 权限运行模式。
enum AIPermissionMode {
  /// 可交互：ask 时询问用户。
  interactive,

  /// 无交互：ask 视为 deny，例如 MCP 静态模式。
  headless,
}

/// 单个 AI 对话或 MCP 服务同时允许打开的数据库会话数量上限。
const int defaultAIPermissionMaxOpenSessions = 5;

/// 会话上限允许配置的最大值。
const int maxAIPermissionMaxOpenSessions = 99;

const int _aiPermissionStorageVersion = 2;

/// 单条权限规则。
@freezed
abstract class AIPermissionRuleModel with _$AIPermissionRuleModel {
  @JsonSerializable(explicitToJson: true)
  const factory AIPermissionRuleModel({
    required AIPermissionCapability capability,

    /// 可选的具体目标，例如工具名；
    /// null 表示按能力维度的通用规则。
    String? target,

    @Default(AIPermissionDecision.ask) AIPermissionDecision decision,
  }) = _AIPermissionRuleModel;

  factory AIPermissionRuleModel.fromJson(Map<String, dynamic> json) => _$AIPermissionRuleModelFromJson(json);
}

/// 权限策略，由一组权限规则和会话上限组成。
@freezed
abstract class AIPermissionPolicyModel with _$AIPermissionPolicyModel {
  @JsonSerializable(explicitToJson: true)
  const factory AIPermissionPolicyModel({
    @Default([]) List<AIPermissionRuleModel> rules,
    @Default(defaultAIPermissionMaxOpenSessions) int maxOpenSessions,
  }) = _AIPermissionPolicyModel;

  factory AIPermissionPolicyModel.fromJson(Map<String, dynamic> json) => _$AIPermissionPolicyModelFromJson(json);
}

/// MCP 默认策略：静默只读，其余能力默认拒绝。
const AIPermissionPolicyModel defaultMcpPermissionPolicy = AIPermissionPolicyModel(
  rules: [
    AIPermissionRuleModel(capability: AIPermissionCapability.sqlQuery, decision: AIPermissionDecision.allow),
    AIPermissionRuleModel(capability: AIPermissionCapability.sqlModify, decision: AIPermissionDecision.deny),
    AIPermissionRuleModel(capability: AIPermissionCapability.sqlDangerous, decision: AIPermissionDecision.deny),
    AIPermissionRuleModel(capability: AIPermissionCapability.platformCreate, decision: AIPermissionDecision.deny),
    AIPermissionRuleModel(capability: AIPermissionCapability.platformDelete, decision: AIPermissionDecision.deny),
  ],
  maxOpenSessions: defaultAIPermissionMaxOpenSessions,
);

/// 权限能力所属的领域。
AIPermissionDomain aiPermissionDomainOf(AIPermissionCapability capability) {
  return switch (capability) {
    AIPermissionCapability.sqlQuery ||
    AIPermissionCapability.sqlModify ||
    AIPermissionCapability.sqlDangerous => AIPermissionDomain.sql,
    AIPermissionCapability.platformCreate || AIPermissionCapability.platformDelete => AIPermissionDomain.platform,
  };
}

/// 某一领域下的能力项，按展示顺序排列。
List<AIPermissionCapability> aiPermissionCapabilitiesOf(AIPermissionDomain domain) {
  return [
    for (final capability in AIPermissionCapability.values)
      if (aiPermissionDomainOf(capability) == domain) capability,
  ];
}

String _aiPermissionCapabilityToStorage(AIPermissionCapability capability) {
  return switch (capability) {
    AIPermissionCapability.sqlQuery => 'sql.query',
    AIPermissionCapability.sqlModify => 'sql.modify',
    AIPermissionCapability.sqlDangerous => 'sql.dangerous',
    AIPermissionCapability.platformCreate => 'platform.create',
    AIPermissionCapability.platformDelete => 'platform.delete',
  };
}

AIPermissionCapability? _aiPermissionCapabilityFromStorage(String raw) {
  return switch (raw) {
    'sql.query' => AIPermissionCapability.sqlQuery,
    'sql.modify' => AIPermissionCapability.sqlModify,
    'sql.dangerous' => AIPermissionCapability.sqlDangerous,
    'platform.create' => AIPermissionCapability.platformCreate,
    'platform.delete' => AIPermissionCapability.platformDelete,
    _ => null,
  };
}

String _aiPermissionDecisionToStorage(AIPermissionDecision decision) {
  return switch (decision) {
    AIPermissionDecision.allow => 'allow',
    AIPermissionDecision.ask => 'ask',
    AIPermissionDecision.deny => 'deny',
  };
}

AIPermissionDecision? _aiPermissionDecisionFromStorage(Object? raw) {
  if (raw is! String) return null;
  return switch (raw) {
    'allow' => AIPermissionDecision.allow,
    'ask' => AIPermissionDecision.ask,
    'deny' => AIPermissionDecision.deny,
    _ => null,
  };
}

/// Encodes one permission policy into the stable ObjectBox JSON string format.
String encodeAIPermissionPolicyStorage(AIPermissionPolicyModel policy) {
  return jsonEncode({
    'version': _aiPermissionStorageVersion,
    'maxOpenSessions': policy.maxOpenSessions,
    'rules': [
      for (final rule in policy.rules)
        {
          'capability': _aiPermissionCapabilityToStorage(rule.capability),
          'target': rule.target,
          'decision': _aiPermissionDecisionToStorage(rule.decision),
        },
    ],
  });
}

/// Decodes a stored permission policy tolerance-first.
///
/// 格式不正确时回落到默认策略；单条不合法规则会被跳过，未知决策按拒绝处理。
AIPermissionPolicyModel decodeAIPermissionPolicyStorage(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const AIPermissionPolicyModel();
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } catch (_) {
    return const AIPermissionPolicyModel();
  }
  if (decoded is! Map) return const AIPermissionPolicyModel();
  if (decoded['version'] != _aiPermissionStorageVersion) return const AIPermissionPolicyModel();
  final rawRules = decoded['rules'];
  if (rawRules is! List) return const AIPermissionPolicyModel();
  final rules = <AIPermissionRuleModel>[];
  for (final item in rawRules) {
    if (item is! Map) continue;
    final capabilityRaw = item['capability'];
    if (capabilityRaw is! String) continue;
    final capability = _aiPermissionCapabilityFromStorage(capabilityRaw);
    if (capability == null) continue;
    final rawTarget = item['target'];
    if (rawTarget != null && rawTarget is! String) continue;
    final decision = _aiPermissionDecisionFromStorage(item['decision']) ?? AIPermissionDecision.deny;
    rules.add(
      AIPermissionRuleModel(
        capability: capability,
        target: rawTarget as String?,
        decision: decision,
      ),
    );
  }
  final rawMaxSessions = decoded['maxOpenSessions'];
  final maxOpenSessions = rawMaxSessions is int
      ? rawMaxSessions.clamp(0, maxAIPermissionMaxOpenSessions)
      : defaultAIPermissionMaxOpenSessions;
  return AIPermissionPolicyModel(rules: rules, maxOpenSessions: maxOpenSessions);
}

/// 新增或替换一条同 key 的规则。
AIPermissionPolicyModel withAIPermissionRule(
  AIPermissionPolicyModel policy,
  AIPermissionRuleModel rule,
) {
  return policy.copyWith(
    rules: [
      for (final existing in policy.rules)
        if (existing.capability != rule.capability || existing.target != rule.target) existing,
      rule,
    ],
  );
}

/// 查找显式配置的规则，不处理默认策略与 headless 降级。
///
/// 优先级：精确 target 规则 > 能力通用规则。
/// 同一 key 存在多条规则时取更严格的决策：deny > ask > allow。
AIPermissionDecision? findPermissionDecision(
  AIPermissionPolicyModel policy, {
  required AIPermissionCapability capability,
  String? target,
}) {
  AIPermissionDecision? generic;
  for (final rule in policy.rules) {
    if (rule.capability != capability) continue;
    if (target != null && rule.target == target) {
      return rule.decision;
    }
    if (rule.target == null) {
      generic = _stricter(generic, rule.decision);
    }
  }
  return generic;
}

AIPermissionDecision _stricter(
  AIPermissionDecision? current,
  AIPermissionDecision next,
) {
  if (current == null) return next;
  return _strictness(next) > _strictness(current) ? next : current;
}

int _strictness(AIPermissionDecision decision) => switch (decision) {
  AIPermissionDecision.allow => 0,
  AIPermissionDecision.ask => 1,
  AIPermissionDecision.deny => 2,
};

/// 默认权限决策。
AIPermissionDecision defaultAIPermissionDecision(AIPermissionCapability capability) {
  return switch (capability) {
    AIPermissionCapability.sqlQuery => AIPermissionDecision.allow,
    AIPermissionCapability.sqlModify ||
    AIPermissionCapability.sqlDangerous ||
    AIPermissionCapability.platformCreate ||
    AIPermissionCapability.platformDelete => AIPermissionDecision.ask,
  };
}

/// 设置会话上限并裁剪到合法范围。
AIPermissionPolicyModel withAIPermissionMaxOpenSessions(AIPermissionPolicyModel policy, int value) {
  return policy.copyWith(maxOpenSessions: value.clamp(0, maxAIPermissionMaxOpenSessions));
}

/// 解析一次权限请求：显式规则 > 默认策略，再按模式处理 `ask`。
AIPermissionDecision resolveAIPermission({
  required AIPermissionPolicyModel policy,
  required AIPermissionCapability capability,
  String? target,
  AIPermissionMode mode = AIPermissionMode.interactive,
}) {
  final configured = findPermissionDecision(
    policy,
    capability: capability,
    target: target,
  );
  final decision = configured ?? defaultAIPermissionDecision(capability);
  if (mode == AIPermissionMode.headless && decision == AIPermissionDecision.ask) {
    return AIPermissionDecision.deny;
  }
  return decision;
}

/// Approval request for one pending tool action waiting for user confirmation.
@freezed
abstract class AIPermissionApprovalRequestModel with _$AIPermissionApprovalRequestModel {
  const factory AIPermissionApprovalRequestModel({
    required String id,
    required AIPermissionCapability capability,

    /// 可选的具体目标，例如工具名。
    String? target,
  }) = _AIPermissionApprovalRequestModel;
}

/// Raised when permission policy or interactive approval denies a tool call.
class AIPermissionDeniedException implements Exception {
  const AIPermissionDeniedException({
    required this.toolName,
    required this.capability,
    required this.message,
  });

  final String toolName;
  final AIPermissionCapability capability;
  final String message;

  Map<String, Object?> get data => {'tool': toolName, 'capability': capability.name};

  @override
  String toString() => message;
}

/// Permission control business capabilities owned by the repository layer.
abstract class AIPermissionRepo {
  Future<void> authorizeTool({
    required String toolName,
    required AIPermissionCapability capability,
    required AIPermissionPolicyModel permissions,
    required AIPermissionApprovalRequestModel Function() buildApprovalRequest,
    AIPermissionMode mode = AIPermissionMode.interactive,
    Future<bool> Function(AIPermissionApprovalRequestModel request)? requestApproval,
  });
}
