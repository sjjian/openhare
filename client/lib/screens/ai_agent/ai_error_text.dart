import 'package:client/models/ai_agent.dart';
import 'package:client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

String aiErrorMessage(BuildContext context, AIAgentErrorModel error) {
  final l10n = AppLocalizations.of(context)!;
  final base = switch (error.code) {
    AIAgentErrorCodes.noModel => l10n.ai_error_no_model,
    AIAgentErrorCodes.visionUnsupported => l10n.ai_error_vision_unsupported,
    AIAgentErrorCodes.emptyMessage => l10n.ai_error_empty_message,
    _ => l10n.ai_error_runtime,
  };
  final detail = error.detail?.trim();
  if (detail == null || detail.isEmpty) return base;
  if (error.code == AIAgentErrorCodes.noModel ||
      error.code == AIAgentErrorCodes.visionUnsupported ||
      error.code == AIAgentErrorCodes.emptyMessage) {
    return base;
  }
  return '$base $detail';
}

String aiToolErrorText(BuildContext context, Map<String, Object?> data) {
  final l10n = AppLocalizations.of(context)!;
  if (data['errorCode'] == 'query_cancelled') {
    return l10n.display_msg_execution_cancelled;
  }
  for (final key in const ['error', 'message']) {
    final value = data[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  return l10n.ai_execution_failed;
}
