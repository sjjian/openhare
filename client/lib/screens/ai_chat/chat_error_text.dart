import 'package:client/models/ai_chat.dart';
import 'package:client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

String aiChatErrorMessage(BuildContext context, AIChatSessionErrorModel error) {
  final l10n = AppLocalizations.of(context)!;
  final base = switch (error.code) {
    AIChatSessionErrorCodes.noModel => l10n.ai_chat_error_no_model,
    AIChatSessionErrorCodes.visionUnsupported => l10n.ai_chat_error_vision_unsupported,
    AIChatSessionErrorCodes.emptyMessage => l10n.ai_chat_error_empty_message,
    AIChatSessionErrorCodes.maxTurns => l10n.ai_chat_error_max_turns,
    _ => l10n.ai_chat_error_runtime,
  };
  final detail = error.detail?.trim();
  if (detail == null || detail.isEmpty) return base;
  if (error.code == AIChatSessionErrorCodes.noModel ||
      error.code == AIChatSessionErrorCodes.visionUnsupported ||
      error.code == AIChatSessionErrorCodes.emptyMessage ||
      error.code == AIChatSessionErrorCodes.maxTurns) {
    return base;
  }
  return '$base $detail';
}

String aiChatToolErrorText(BuildContext context, Map<String, Object?> data) {
  final l10n = AppLocalizations.of(context)!;
  for (final key in const ['error', 'message']) {
    final value = data[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  return l10n.ai_chat_execution_failed;
}
