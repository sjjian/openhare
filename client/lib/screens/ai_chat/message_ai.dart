import 'package:ai_agent/ai_agent.dart';
import 'package:client/l10n/app_localizations.dart';
import 'package:client/screens/ai_chat/block_sql.dart';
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = widget.message.reasoningContent?.trim() ?? '';
    if (text.isEmpty && !widget.active) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: kSpacingMedium),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Row(
              children: [
                Icon(
                  _expanded ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_right,
                  size: 16,
                  color: Theme.of(context).colorScheme.onSurface, // 思考过程下拉按钮的颜色
                ),
                const SizedBox(width: kSpacingTiny),
                Text(
                  widget.active ? l10n.ai_chat_thinking : l10n.ai_chat_thinking_process,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant, // 思考过程文字颜色
                    fontStyle: FontStyle.italic,
                  ),
                ),
                if (widget.active && !_expanded) ...[
                  const SizedBox(width: kSpacingSmall),
                  SizedBox(
                    width: 10,
                    height: 10,
                    child: CircularProgressIndicator(
                      strokeWidth: 1,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        Theme.of(context).colorScheme.onSurfaceVariant, // 思考过程 loading 颜色
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (_expanded && text.isNotEmpty) ...[
            const SizedBox(height: kSpacingTiny),
            RichText(
              text: TextSpan(
                text: text,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant, // 思考过程文字颜色
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          ],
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
            AppLocalizations.of(context)!.ai_chat_waiting_api,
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
