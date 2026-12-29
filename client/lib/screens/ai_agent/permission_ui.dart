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

/// 权限决策的本地化名称。
String aiPermissionDecisionLabel(AppLocalizations l10n, AIPermissionDecision decision) {
  return switch (decision) {
    AIPermissionDecision.allow => l10n.ai_permission_allow,
    AIPermissionDecision.ask => l10n.ai_permission_ask,
    AIPermissionDecision.deny => l10n.ai_permission_deny,
  };
}
