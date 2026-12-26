import 'dart:convert';

import 'package:client/models/ai_chat.dart';
import 'package:client/models/ai_chat_permission.dart';
import 'package:client/models/instances.dart';
import 'package:client/models/sessions.dart';
import 'package:client/repositories/ai/db_session.dart';
import 'package:client/repositories/instances/instances.dart';
import 'package:js_sandbox/js_sandbox.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:sql_parser/parser.dart';
import 'package:uuid/uuid.dart';

part 'permission.g.dart';

/// 内置权限类型定义。
abstract final class AIChatPermissionTypes {
  static const toolCall = AIChatPermissionTypeModel(
    id: 'tool_call',
    category: 'tool_call',
    description: 'Execute database tools from AI chat.',
  );
}

/// 新增或替换一条同 key 的规则。
AIChatPermissionPolicyModel withPermissionRule(
  AIChatPermissionPolicyModel policy,
  AIChatPermissionRuleModel rule,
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
AIChatPermissionDecision? findPermissionDecision(
  AIChatPermissionPolicyModel policy, {
  required String permissionTypeId,
  required AIChatPermissionAction action,
  String? target,
}) {
  AIChatPermissionDecision? generic;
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

AIChatPermissionDecision _stricter(
  AIChatPermissionDecision? current,
  AIChatPermissionDecision next,
) {
  if (current == null) return next;
  return _strictness(next) > _strictness(current) ? next : current;
}

int _strictness(AIChatPermissionDecision decision) => switch (decision) {
  AIChatPermissionDecision.allow => 0,
  AIChatPermissionDecision.ask => 1,
  AIChatPermissionDecision.deny => 2,
};

/// 默认权限决策。
AIChatPermissionDecision defaultAIChatPermissionDecision(
  AIChatPermissionTypeModel type,
  AIChatPermissionAction action,
) {
  if (type.id != AIChatPermissionTypes.toolCall.id) {
    return AIChatPermissionDecision.deny;
  }
  return switch (action) {
    AIChatPermissionAction.query || AIChatPermissionAction.read => AIChatPermissionDecision.allow,
    AIChatPermissionAction.write ||
    AIChatPermissionAction.update ||
    AIChatPermissionAction.delete => AIChatPermissionDecision.ask,
  };
}

/// 解析一次权限请求：显式规则 > 默认策略，再按模式处理 `ask`。
AIChatPermissionDecision resolveAIChatPermission({
  required AIChatPermissionPolicyModel policy,
  required AIChatPermissionTypeModel type,
  required AIChatPermissionAction action,
  String? target,
  AIChatPermissionMode mode = AIChatPermissionMode.interactive,
}) {
  final configured = findPermissionDecision(
    policy,
    permissionTypeId: type.id,
    action: action,
    target: target,
  );
  final decision = configured ?? defaultAIChatPermissionDecision(type, action);
  if (mode == AIChatPermissionMode.headless && decision == AIChatPermissionDecision.ask) {
    return AIChatPermissionDecision.deny;
  }
  return decision;
}

AIChatPermissionAction classifySqlAction(String sql, DialectType dialect) {
  try {
    final parts = splitSQL(
      dialect,
      sql,
      skipWhitespace: true,
      skipComment: true,
    ).map((chunk) => chunk.content.trim()).where((text) => text.isNotEmpty).toList();
    if (parts.isEmpty) return AIChatPermissionAction.query;
    var action = AIChatPermissionAction.query;
    for (final part in parts) {
      final parsed = parser(dialect, part);
      if (parsed.isDangerousSQL) return AIChatPermissionAction.delete;
      if (parsed.sqlType != SQLType.dql) {
        action = AIChatPermissionAction.write;
      }
    }
    return action;
  } catch (_) {
    return AIChatPermissionAction.delete;
  }
}

class AIChatPermissionRepoImpl implements AIChatPermissionRepo {
  AIChatPermissionRepoImpl(this._dbSessions, this._instances);

  final AIChatDbSessionsRepo _dbSessions;
  final InstanceRepo _instances;

  @override
  AIChatSessionApprovalRequestModel approvalRequestFor({
    required AIChatSessionId sessionId,
    required String toolName,
    required AIChatPermissionAction action,
    required Map<String, Object?> params,
  }) {
    return AIChatSessionApprovalRequestModel(
      id: const Uuid().v4(),
      type: AIChatPermissionTypes.toolCall,
      action: action,
      target: toolName,
      title: _approvalTitle(toolName, action),
      targetLabel: _targetLabel(sessionId, toolName, params),
      preview: _approvalPreview(toolName, params),
    );
  }

  @override
  Future<void> authorizeTool({
    required AIChatSessionId sessionId,
    required String toolName,
    required AIChatPermissionAction action,
    required AIChatPermissionPolicyModel permissions,
    required Map<String, Object?> params,
    AIChatPermissionMode mode = AIChatPermissionMode.interactive,
    Future<bool> Function(AIChatSessionApprovalRequestModel request)? requestApproval,
  }) async {
    final decision = resolveAIChatPermission(
      policy: permissions,
      type: AIChatPermissionTypes.toolCall,
      action: action,
      target: toolName,
      mode: mode,
    );
    final data = {'tool': toolName, 'action': action.name};
    switch (decision) {
      case AIChatPermissionDecision.allow:
        return;
      case AIChatPermissionDecision.deny:
        throw ScriptCallException(
          'permission_denied',
          'Tool $toolName is not allowed by the current permission configuration.',
          data: data,
        );
      case AIChatPermissionDecision.ask:
        if (requestApproval == null) {
          throw ScriptCallException(
            'permission_denied',
            'Tool $toolName requires approval and is unavailable in static MCP mode.',
            data: data,
          );
        }
        final request = approvalRequestFor(
          sessionId: sessionId,
          toolName: toolName,
          action: action,
          params: params,
        );
        final approved = await requestApproval(request);
        if (!approved) {
          throw ScriptCallException('permission_denied', 'User denied $toolName.', data: data);
        }
    }
  }

  String _approvalTitle(String toolName, AIChatPermissionAction action) {
    return switch (toolName) {
      'queries_run' => action == AIChatPermissionAction.delete ? 'Run destructive SQL' : 'Run SQL statement',
      'sessions_open' => 'Open database session',
      'sessions_close' => 'Close database session',
      'sessions_setSchema' => 'Change current schema',
      'instances_create' => 'Create database instance',
      'instances_update' => 'Update database instance',
      'instances_delete' => 'Delete database instance',
      _ => toolName,
    };
  }

  String? _approvalPreview(String toolName, Map<String, Object?> params) {
    final sql = _optionalString(params, 'sql');
    if (sql != null) return sql;
    final patch = params['patch'];
    if (patch is Map) return const JsonEncoder.withIndent('  ').convert(patch);
    if (params.isEmpty) return null;
    try {
      final encoded = const JsonEncoder.withIndent('  ').convert(params);
      return encoded.length > 4000 ? '${encoded.substring(0, 4000)}\n…' : encoded;
    } catch (_) {
      return null;
    }
  }

  String? _targetLabel(AIChatSessionId sessionId, String toolName, Map<String, Object?> params) {
    try {
      if (toolName.startsWith('sessions_') || toolName == 'queries_run') {
        final dbSessionId = _optionalSessionId(params);
        if (dbSessionId != null) {
          final session = _dbSessions.getDbSession(sessionId, dbSessionId);
          if (session != null) {
            return [session.instanceName, if (session.schema != null) session.schema!.toString()].join(' / ');
          }
        }
        if (toolName == 'sessions_open') {
          final instance = _findInstance(params['instance']);
          return instance?.name;
        }
      }
      if (toolName.startsWith('instances_')) {
        final id = params['id'];
        if (id != null) {
          final instance = _findInstance(id);
          if (instance != null) return instance.name;
        }
        return params['name']?.toString();
      }
    } catch (_) {}
    return null;
  }

  InstanceModel? _findInstance(Object? raw) {
    if (raw == null) return null;
    if (raw is num) return _instances.getInstanceById(InstanceId(value: raw.toInt()));
    final text = '$raw'.trim();
    if (text.isEmpty) return null;
    final numeric = int.tryParse(text);
    if (numeric != null) return _instances.getInstanceById(InstanceId(value: numeric));
    return _instances.getInstanceByName(text);
  }

  String? _optionalString(Map<String, Object?> params, String key) {
    final value = params[key];
    if (value == null) return null;
    final text = '$value'.trim();
    return text.isEmpty ? null : text;
  }

  SessionId? _optionalSessionId(Map<String, Object?> params) {
    final raw = params['sessionId'];
    if (raw == null) return null;
    final text = '$raw'.trim();
    if (text.isEmpty) return null;
    final parsed = int.tryParse(text);
    if (parsed == null) return null;
    return SessionId(value: parsed);
  }
}

@Riverpod(keepAlive: true)
AIChatPermissionRepo aiChatPermissionRepo(Ref ref) {
  return AIChatPermissionRepoImpl(
    ref.watch(aiChatDbSessionsRepoProvider),
    ref.watch(instanceRepoProvider),
  );
}
