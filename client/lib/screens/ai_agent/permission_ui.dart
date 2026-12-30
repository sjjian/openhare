import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_permission.dart';

/// 权限动作的本地化名称，供 AI 对话与 MCP 设置共用。
String aiPermissionActionLabel(AppLocalizations l10n, AIPermissionAction action) {
  return switch (action) {
    AIPermissionAction.query => l10n.ai_capability_query,
    AIPermissionAction.read => l10n.ai_capability_read,
    AIPermissionAction.write => l10n.ai_capability_write,
    AIPermissionAction.update => l10n.ai_capability_update,
    AIPermissionAction.delete => l10n.ai_capability_delete,
  };
}

/// 权限动作覆盖的范围：执行 SQL 语句或调用平台接口。
enum AIPermissionActionScope { sql, platform }

List<AIPermissionActionScope> aiPermissionActionScopes(AIPermissionAction action) {
  return switch (action) {
    AIPermissionAction.query => const [AIPermissionActionScope.sql],
    AIPermissionAction.read => const [AIPermissionActionScope.platform],
    AIPermissionAction.write => const [AIPermissionActionScope.sql, AIPermissionActionScope.platform],
    AIPermissionAction.update => const [AIPermissionActionScope.platform],
    AIPermissionAction.delete => const [AIPermissionActionScope.sql, AIPermissionActionScope.platform],
  };
}

String aiPermissionActionScopeLabel(AppLocalizations l10n, AIPermissionActionScope scope) {
  return switch (scope) {
    AIPermissionActionScope.sql => l10n.mcp_permission_scope_sql,
    AIPermissionActionScope.platform => l10n.mcp_permission_scope_platform,
  };
}

/// 权限动作的说明文字，供设置页权限配置使用。
String aiPermissionActionDescription(AppLocalizations l10n, AIPermissionAction action) {
  return switch (action) {
    AIPermissionAction.query => l10n.mcp_permission_query_desc,
    AIPermissionAction.read => l10n.mcp_permission_read_desc,
    AIPermissionAction.write => l10n.mcp_permission_write_desc,
    AIPermissionAction.update => l10n.mcp_permission_update_desc,
    AIPermissionAction.delete => l10n.mcp_permission_delete_desc,
  };
}

/// 权限决策的本地化名称。
String aiPermissionDecisionLabel(AppLocalizations l10n, AIPermissionDecision decision) {
  return switch (decision) {
    AIPermissionDecision.allow => l10n.ai_permission_allow,
    AIPermissionDecision.ask => l10n.ai_permission_ask,
    AIPermissionDecision.deny => l10n.ai_permission_deny,
  };
}
