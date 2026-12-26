import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_chat.dart';
import 'package:client/screens/ai_chats/side_panel.dart';
import 'package:client/screens/ai_chats/chat_view.dart';
import 'package:client/screens/page_skeleton.dart';
import 'package:client/screens/ai_chat/chat_guide.dart';
import 'package:client/services/ai/sessions.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/dialog.dart';
import 'package:client/widgets/split_view.dart';
import 'package:client/widgets/tab_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AIChatsPage extends StatelessWidget {
  const AIChatsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const PageSkeleton(
      key: Key('ai_chats'),
      topBar: AIChatTabs(),
      child: AIChatsBody(),
    );
  }
}

class AIChatTabs extends ConsumerWidget {
  const AIChatTabs({super.key});

  void _closeChat(BuildContext context, WidgetRef ref, AIChatSessionModel chat) {
    final l10n = AppLocalizations.of(context)!;
    doActionDialog(
      context,
      l10n.ai_chat_delete_title,
      l10n.ai_chat_delete_desc,
      () {
        ref.read(aIChatSessionServiceProvider.notifier).deleteSession(chat.id);
      },
      icon: Icon(Icons.warning_amber_rounded, color: Theme.of(context).colorScheme.error),
    );
  }

  Future<void> _renameChat(BuildContext context, WidgetRef ref, AIChatSessionModel chat) async {
    final l10n = AppLocalizations.of(context)!;
    final controller = TextEditingController(text: chat.title);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
        title: Text(l10n.ai_chat_rename_title, style: Theme.of(context).textTheme.titleLarge),
        content: SizedBox(
          width: 320,
          child: TextField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: l10n.ai_chat_name,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (value) => Navigator.of(context).pop(value),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(l10n.confirm),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result != null) {
      ref.read(aIChatSessionsServiceProvider.notifier).updateSessionTitle(chat.id, result);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(aIChatSessionsServiceProvider);
    final chats = list.sessions;
    final selectedId = list.selectedSessionId;
    final l10n = AppLocalizations.of(context)!;
    if (chats.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.only(top: kSpacingTiny, bottom: kSpacingTiny),
      child: Row(
        children: [
          Expanded(
            child: CommonTabBar(
              tabStyle: CommonTabStyle(
                minWidth: 110,
                maxWidth: 200,
                color: Theme.of(context).colorScheme.surfaceContainerLow, // AI 对话 tab 背景色
                selectedColor: Theme.of(context).colorScheme.primaryContainer, // AI 对话 tab 选择色
                hoverColor: Theme.of(context).colorScheme.surfaceContainer, // AI 对话 tab 悬停色
                borderRadius: const BorderRadius.all(Radius.circular(8)),
              ),
              addTab: () {
                ref.read(aIChatSessionsServiceProvider.notifier).newSession();
              },
              onReorder: (oldIndex, newIndex) {
                ref.read(aIChatSessionsServiceProvider.notifier).reorderSessions(oldIndex, newIndex);
              },
              tabs: [
                for (final chat in chats)
                  CommonTabWrap(
                    avatar: Icon(
                      Icons.auto_awesome,
                      size: kIconSizeSmall,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    label: chat.title.trim().isEmpty ? l10n.ai_chat_new_conversation : chat.title,
                    selected: chat.id == selectedId,
                    items: <PopupMenuEntry>[
                      PopupMenuItem<String>(
                        height: 30,
                        onTap: () => _renameChat(context, ref, chat),
                        child: Text(l10n.ai_chat_rename),
                      ),
                      PopupMenuItem<String>(
                        height: 30,
                        onTap: () => _closeChat(context, ref, chat),
                        child: Text(AppLocalizations.of(context)!.close),
                      ),
                    ],
                    onTap: () {
                      ref.read(aIChatSessionsServiceProvider.notifier).selectSession(chat.id);
                    },
                    onDeleted: () {
                      _closeChat(context, ref, chat);
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class AIChatsBody extends ConsumerStatefulWidget {
  const AIChatsBody({super.key});

  @override
  ConsumerState<AIChatsBody> createState() => _AIChatsBodyState();
}

class _AIChatsBodyState extends ConsumerState<AIChatsBody> {
  late final SplitViewController _sidebarSplitViewController;

  @override
  void initState() {
    super.initState();
    _sidebarSplitViewController = SplitViewController(
      secondSize: 400,
      firstMinSize: 360,
      secondMinSize: 360,
    );
  }

  @override
  void dispose() {
    _sidebarSplitViewController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(aIChatSessionDetailProvider);
    if (detail == null) {
      return const SizedBox.shrink();
    }
    if (detail.llmAgents.agents.isEmpty) {
      return const AIChatGuide();
    }
    return SplitView(
      controller: _sidebarSplitViewController,
      first: AIChatView(
        key: ValueKey(detail.session.id.value),
        detail: detail,
      ),
      second: AIChatSidePanel(
        key: ValueKey('ai-chat-side-${detail.session.id.value}'),
        detail: detail,
      ),
    );
  }
}
