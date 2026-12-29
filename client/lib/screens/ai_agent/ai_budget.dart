import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/widgets/const.dart';
import 'package:flutter/material.dart';

String formatAITokens(int v) {
  if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}k';
  return '$v';
}

class AIAgentBudgetIndicator extends StatelessWidget {
  final AISessionProgressModel progress;
  final int contextWindowTokens;

  const AIAgentBudgetIndicator({
    super.key,
    required this.progress,
    required this.contextWindowTokens,
  });

  double get _contextProgress {
    if (contextWindowTokens <= 0) return 0;
    final v = progress.contextTokens / contextWindowTokens;
    if (v < 0) return 0;
    if (v > 1) return 1;
    return v;
  }

  bool get _contextNearLimit => contextWindowTokens > 0 && progress.contextTokens >= contextWindowTokens * 0.8;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tooltip = l10n.ai_budget_tooltip_context(
      formatAITokens(progress.contextTokens),
      formatAITokens(contextWindowTokens),
    );
    final color = _contextNearLimit
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.primary; // 上下文进度条颜色
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 250),
      child: SizedBox(
        width: kIconSizeSmall,
        height: kIconSizeSmall,
        child: CircularProgressIndicator(
          value: _contextProgress,
          strokeWidth: 3,
          backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest, // 上下文进度条背景色
          valueColor: AlwaysStoppedAnimation(color),
        ),
      ),
    );
  }
}
