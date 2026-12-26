// ignore_for_file: invalid_annotation_target

import 'package:freezed_annotation/freezed_annotation.dart';

part 'ai_chat_permission.freezed.dart';
part 'ai_chat_permission.g.dart';

/// 权限类型定义。
///
/// [id] 是稳定唯一标识，规则通过它引用权限类型；
/// [category] 用于分组展示；[description] 用于说明权限含义。
@freezed
abstract class AIChatPermissionTypeModel with _$AIChatPermissionTypeModel {
  @JsonSerializable(explicitToJson: true)
  const factory AIChatPermissionTypeModel({
    required String id,
    required String category,
    required String description,
  }) = _AIChatPermissionTypeModel;

  factory AIChatPermissionTypeModel.fromJson(Map<String, dynamic> json) => _$AIChatPermissionTypeModelFromJson(json);
}

/// 权限动作。
enum AIChatPermissionAction {
  query,
  read,
  write,
  update,
  delete,
}

/// 权限决策结果。
enum AIChatPermissionDecision {
  allow,
  ask,
  deny,
}

/// 权限运行模式。
enum AIChatPermissionMode {
  /// 可交互：ask 时询问用户。
  interactive,

  /// 无交互：ask 视为 deny，例如 MCP 静态模式。
  headless,
}

/// 单条权限规则。
@freezed
abstract class AIChatPermissionRuleModel with _$AIChatPermissionRuleModel {
  @JsonSerializable(explicitToJson: true)
  const factory AIChatPermissionRuleModel({
    required String permissionTypeId,
    required AIChatPermissionAction action,

    /// 可选的具体目标，例如工具名；
    /// null 表示按 (permissionTypeId, action) 维度的通用规则。
    String? target,

    @Default(AIChatPermissionDecision.ask) AIChatPermissionDecision decision,
  }) = _AIChatPermissionRuleModel;

  factory AIChatPermissionRuleModel.fromJson(Map<String, dynamic> json) => _$AIChatPermissionRuleModelFromJson(json);
}

/// 权限策略，由一组通用权限规则组成。
@freezed
abstract class AIChatPermissionPolicyModel with _$AIChatPermissionPolicyModel {
  @JsonSerializable(explicitToJson: true)
  const factory AIChatPermissionPolicyModel({
    @Default([]) List<AIChatPermissionRuleModel> rules,
  }) = _AIChatPermissionPolicyModel;

  factory AIChatPermissionPolicyModel.fromJson(Map<String, dynamic> json) =>
      _$AIChatPermissionPolicyModelFromJson(json);
}

/// Approval request for one pending tool action waiting for user confirmation.
@freezed
abstract class AIChatSessionApprovalRequestModel with _$AIChatSessionApprovalRequestModel {
  const factory AIChatSessionApprovalRequestModel({
    required String id,
    required AIChatPermissionTypeModel type,
    required AIChatPermissionAction action,

    /// 可选的具体目标，例如工具名。
    String? target,

    /// 审批 UI 展示信息。
    String? title,
    String? targetLabel,
    String? preview,
  }) = _AIChatSessionApprovalRequestModel;
}
