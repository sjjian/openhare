import 'package:ai_agent/ai_agent.dart';
import 'package:client/l10n/app_localizations.dart';
import 'package:client/screens/ai_agent/block_sql.dart';
import 'package:client/widgets/const.dart';
import 'package:db_driver/db_driver.dart';
import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

class AIMessage extends StatelessWidget {
  final AgentAssistantMessage message;
  final DatabaseType dbType;
  final Function(String)? onRunSQL;

  const AIMessage({
    super.key,
    required this.message,
    required this.dbType,
    this.onRunSQL,
  });

  Widget _buildContent(BuildContext context, String content) {
    return SelectionArea(
      child: GptMarkdownTheme(
        gptThemeData: GptMarkdownThemeData(
          brightness: Theme.of(context).brightness,
          h1: Theme.of(context).textTheme.titleLarge,
          h2: Theme.of(context).textTheme.titleMedium,
          h3: Theme.of(context).textTheme.titleSmall,
          h4: Theme.of(context).textTheme.bodyLarge,
          h5: Theme.of(context).textTheme.bodyMedium,
          h6: Theme.of(context).textTheme.bodySmall,
          hrLineThickness: 0.2,
          highlightColor: Theme.of(context).colorScheme.surfaceContainerLowest, // 高亮色设置成和背景色一致，等于取消高亮
        ),
        child: GptMarkdown(
          content,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface, // 内容文字颜色
          ),
          codeBuilder: (context, name, code, closed) {
            return SqlChatField(
              name: name,
              codes: code,
              dbType: dbType,
              onRun: (name == "sql" && onRunSQL != null) ? onRunSQL : null,
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = message.text;
    if (content.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: kSpacingMedium),
      child: _buildContent(context, content),
    );
  }
}

/// 思考过程卡片：展示 assistant 的 reasoningContent
class AIReasoningMessage extends StatefulWidget {
  final AgentAssistantMessage message;
  final bool active;

  const AIReasoningMessage({super.key, required this.message, this.active = false});

  @override
  State<AIReasoningMessage> createState() => _AIReasoningMessageState();
}

class _AIReasoningMessageState extends State<AIReasoningMessage> {
  bool _expanded = false;

  Widget _buildCollapsedRow(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        hoverColor: scheme.surfaceContainerLow,
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: kSpacingTiny, vertical: kSpacingTiny),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.psychology_outlined, size: kIconSizeSmall, color: scheme.onSurfaceVariant),
              const SizedBox(width: kSpacingTiny),
              Text(
                widget.active ? l10n.ai_thinking : l10n.ai_thinking_process,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (widget.active) ...[
                const SizedBox(width: kSpacingSmall),
                SizedBox(
                  width: 10,
                  height: 10,
                  child: CircularProgressIndicator(
                    strokeWidth: 1,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      scheme.onSurfaceVariant, // 思考过程 loading 颜色
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 2),
              Icon(
                _expanded ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_right,
                size: kIconSizeSmall,
                color: scheme.onSurfaceVariant, // 思考过程展开按钮的颜色
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetailPanel(BuildContext context, String text) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: kSpacingSmall),
      padding: const EdgeInsets.all(kSpacingSmall),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: SelectableText(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant, // 思考过程文字颜色
          height: 1.4,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.message.reasoningContent?.trim() ?? '';
    if (text.isEmpty && !widget.active) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: kSpacingSmall),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCollapsedRow(context),
          if (_expanded && text.isNotEmpty) _buildDetailPanel(context, text),
        ],
      ),
    );
  }
}

class AIWaitingIndicator extends StatelessWidget {
  const AIWaitingIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: kSpacingMedium),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const SizedBox(width: kSpacingTiny),
          Text(
            AppLocalizations.of(context)!.ai_waiting_api,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontStyle: FontStyle.italic,
            ),
          ),
          const SizedBox(width: kSpacingSmall),
          SizedBox(
            width: 10,
            height: 10,
            child: CircularProgressIndicator(
              strokeWidth: 1,
              valueColor: AlwaysStoppedAnimation<Color>(
                Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
