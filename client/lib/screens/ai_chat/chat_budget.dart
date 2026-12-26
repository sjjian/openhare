import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_chat.dart';
import 'package:client/widgets/const.dart';
import 'package:flutter/material.dart';

extension _AIChatSessionProgressUi on AIChatSessionProgressModel {
  double get contextProgress {
    if (contextTokenLimit <= 0) return 0;
    final v = contextTokens / contextTokenLimit;
    if (v < 0) return 0;
    if (v > 1) return 1;
    return v;
  }

  bool get contextNearLimit => contextTokenLimit > 0 && contextTokens >= contextTokenLimit * 0.8;
}

String formatAIChatTokens(int v) {
  if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}k';
  return '$v';
}

class AIChatBudgetIndicator extends StatelessWidget {
  final AIChatSessionProgressModel progress;

  const AIChatBudgetIndicator({super.key, required this.progress});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tooltip = l10n.ai_chat_budget_tooltip_context(
      formatAIChatTokens(progress.contextTokens),
      formatAIChatTokens(progress.contextTokenLimit),
    );
    final color = progress.contextNearLimit
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.primary; // 上下文进度条颜色
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 250),
      child: SizedBox(
        width: kIconSizeSmall,
        height: kIconSizeSmall,
        child: CircularProgressIndicator(
          value: progress.contextProgress,
          strokeWidth: 3,
          backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest, // 上下文进度条背景色
          valueColor: AlwaysStoppedAnimation(color),
        ),
      ),
    );
  }
}
