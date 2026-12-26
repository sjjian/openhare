import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_chat_permission.dart';

/// 权限动作的本地化名称，供 AI 对话与 MCP 设置共用。
String aiChatPermissionActionLabel(AppLocalizations l10n, AIChatPermissionAction action) {
  return switch (action) {
    AIChatPermissionAction.query => l10n.ai_chat_capability_query,
    AIChatPermissionAction.read => l10n.ai_chat_capability_read,
    AIChatPermissionAction.write => l10n.ai_chat_capability_write,
    AIChatPermissionAction.update => l10n.ai_chat_capability_update,
    AIChatPermissionAction.delete => l10n.ai_chat_capability_delete,
  };
}

/// 权限决策的本地化名称。
String aiChatPermissionDecisionLabel(AppLocalizations l10n, AIChatPermissionDecision decision) {
  return switch (decision) {
    AIChatPermissionDecision.allow => l10n.ai_chat_permission_allow,
    AIChatPermissionDecision.ask => l10n.ai_chat_permission_ask,
    AIChatPermissionDecision.deny => l10n.ai_chat_permission_deny,
  };
}
