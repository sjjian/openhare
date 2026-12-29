// ignore_for_file: invalid_annotation_target

import 'dart:convert';

import 'package:freezed_annotation/freezed_annotation.dart';

part 'ai_permission.freezed.dart';
part 'ai_permission.g.dart';

/// 权限类型定义。
///
/// [id] 是稳定唯一标识，规则通过它引用权限类型；
/// [category] 用于分组展示；[description] 用于说明权限含义。
@freezed
abstract class AIPermissionTypeModel with _$AIPermissionTypeModel {
  @JsonSerializable(explicitToJson: true)
  const factory AIPermissionTypeModel({
    required String id,
    required String category,
    required String description,
  }) = _AIPermissionTypeModel;

  factory AIPermissionTypeModel.fromJson(Map<String, dynamic> json) => _$AIPermissionTypeModelFromJson(json);
}

/// 权限动作。
enum AIPermissionAction {
  query,
  read,
  write,
  update,
  delete,
}

/// 权限决策结果。
enum AIPermissionDecision {
  allow,
  ask,
  deny,
}

/// 权限运行模式。
enum AIPermissionMode {
  /// 可交互：ask 时询问用户。
  interactive,

  /// 无交互：ask 视为 deny，例如 MCP 静态模式。
  headless,
}

/// 单条权限规则。
@freezed
abstract class AIPermissionRuleModel with _$AIPermissionRuleModel {
  @JsonSerializable(explicitToJson: true)
  const factory AIPermissionRuleModel({
    required String permissionTypeId,
    required AIPermissionAction action,

    /// 可选的具体目标，例如工具名；
    /// null 表示按 (permissionTypeId, action) 维度的通用规则。
    String? target,

    @Default(AIPermissionDecision.ask) AIPermissionDecision decision,
  }) = _AIPermissionRuleModel;

  factory AIPermissionRuleModel.fromJson(Map<String, dynamic> json) => _$AIPermissionRuleModelFromJson(json);
}

/// 权限策略，由一组通用权限规则组成。
@freezed
abstract class AIPermissionPolicyModel with _$AIPermissionPolicyModel {
  @JsonSerializable(explicitToJson: true)
  const factory AIPermissionPolicyModel({
    @Default([]) List<AIPermissionRuleModel> rules,
  }) = _AIPermissionPolicyModel;

  factory AIPermissionPolicyModel.fromJson(Map<String, dynamic> json) => _$AIPermissionPolicyModelFromJson(json);
}

const int _aiPermissionStorageVersion = 1;

String _aiPermissionActionToStorage(AIPermissionAction action) {
  return switch (action) {
    AIPermissionAction.query => 'query',
    AIPermissionAction.read => 'read',
    AIPermissionAction.write => 'write',
    AIPermissionAction.update => 'update',
    AIPermissionAction.delete => 'delete',
  };
}

AIPermissionAction? _aiPermissionActionFromStorage(String raw) {
  return switch (raw) {
    'query' => AIPermissionAction.query,
    'read' => AIPermissionAction.read,
    'write' => AIPermissionAction.write,
    'update' => AIPermissionAction.update,
    'delete' => AIPermissionAction.delete,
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
    'rules': [
      for (final rule in policy.rules)
        {
          'permissionTypeId': rule.permissionTypeId,
          'action': _aiPermissionActionToStorage(rule.action),
          'target': rule.target,
          'decision': _aiPermissionDecisionToStorage(rule.decision),
        },
    ],
  });
}

/// Decodes a stored permission policy tolerance-first.
///
/// Empty or malformed JSON falls back to the default policy. Invalid individual
/// rules are skipped; an unknown decision is treated as deny for safety.
AIPermissionPolicyModel decodeAIPermissionPolicyStorage(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const AIPermissionPolicyModel();
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } catch (_) {
    return const AIPermissionPolicyModel();
  }
  if (decoded is! Map) return const AIPermissionPolicyModel();
  final rawRules = decoded['rules'];
  if (rawRules is! List) return const AIPermissionPolicyModel();
  final rules = <AIPermissionRuleModel>[];
  for (final item in rawRules) {
    if (item is! Map) continue;
    final permissionTypeId = item['permissionTypeId'];
    final actionRaw = item['action'];
    if (permissionTypeId is! String || actionRaw is! String) continue;
    final action = _aiPermissionActionFromStorage(actionRaw);
    if (action == null) continue;
    final rawTarget = item['target'];
    if (rawTarget != null && rawTarget is! String) continue;
    final decision = _aiPermissionDecisionFromStorage(item['decision']) ?? AIPermissionDecision.deny;
    rules.add(
      AIPermissionRuleModel(
        permissionTypeId: permissionTypeId,
        action: action,
        target: rawTarget as String?,
        decision: decision,
      ),
    );
  }
  return AIPermissionPolicyModel(rules: rules);
}

/// 内置权限类型定义。
abstract final class AIPermissionTypes {
  static const toolCall = AIPermissionTypeModel(
    id: 'tool_call',
    category: 'tool_call',
    description: 'Execute database tools from AI.',
  );
}

/// 新增或替换一条同 key 的规则。
AIPermissionPolicyModel withAIPermissionRule(
  AIPermissionPolicyModel policy,
  AIPermissionRuleModel rule,
) {
  return policy.copyWith(
    rules: [
      for (final existing in policy.rules)
        if (existing.permissionTypeId != rule.permissionTypeId ||
            existing.action != rule.action ||
            existing.target != rule.target)
          existing,
      rule,
    ],
  );
}

/// 查找显式配置的规则，不处理默认策略与 headless 降级。
///
/// 优先级：精确 target 规则 > (type, action) 通用规则。
/// 同一 key 存在多条规则时取更严格的决策：deny > ask > allow。
AIPermissionDecision? findPermissionDecision(
  AIPermissionPolicyModel policy, {
  required String permissionTypeId,
  required AIPermissionAction action,
  String? target,
}) {
  AIPermissionDecision? generic;
  for (final rule in policy.rules) {
    if (rule.permissionTypeId != permissionTypeId || rule.action != action) {
      continue;
    }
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
AIPermissionDecision defaultAIPermissionDecision(
  AIPermissionTypeModel type,
  AIPermissionAction action,
) {
  if (type.id != AIPermissionTypes.toolCall.id) {
    return AIPermissionDecision.deny;
  }
  return switch (action) {
    AIPermissionAction.query || AIPermissionAction.read => AIPermissionDecision.allow,
    AIPermissionAction.write || AIPermissionAction.update || AIPermissionAction.delete => AIPermissionDecision.ask,
  };
}

/// 解析一次权限请求：显式规则 > 默认策略，再按模式处理 `ask`。
AIPermissionDecision resolveAIPermission({
  required AIPermissionPolicyModel policy,
  required AIPermissionTypeModel type,
  required AIPermissionAction action,
  String? target,
  AIPermissionMode mode = AIPermissionMode.interactive,
}) {
  final configured = findPermissionDecision(
    policy,
    permissionTypeId: type.id,
    action: action,
    target: target,
  );
  final decision = configured ?? defaultAIPermissionDecision(type, action);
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
    required AIPermissionTypeModel type,
    required AIPermissionAction action,

    /// 可选的具体目标，例如工具名。
    String? target,

    /// 审批 UI 展示信息。
    String? targetLabel,
    String? preview,
  }) = _AIPermissionApprovalRequestModel;
}

/// Raised when permission policy or interactive approval denies a tool call.
class AIPermissionDeniedException implements Exception {
  const AIPermissionDeniedException({
    required this.toolName,
    required this.action,
    required this.message,
  });

  final String toolName;
  final AIPermissionAction action;
  final String message;

  Map<String, Object?> get data => {'tool': toolName, 'action': action.name};

  @override
  String toString() => message;
}

/// Permission control business capabilities owned by the repository layer.
abstract class AIPermissionRepo {
  Future<void> authorizeTool({
    required String toolName,
    required AIPermissionAction action,
    required AIPermissionPolicyModel permissions,
    required AIPermissionApprovalRequestModel Function() buildApprovalRequest,
    AIPermissionMode mode = AIPermissionMode.interactive,
    Future<bool> Function(AIPermissionApprovalRequestModel request)? requestApproval,
  });
}
