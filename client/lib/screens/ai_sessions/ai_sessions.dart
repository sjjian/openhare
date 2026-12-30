import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/screens/ai_sessions/side_panel.dart';
import 'package:client/screens/ai_sessions/session_view.dart';
import 'package:client/screens/page_skeleton.dart';
import 'package:client/screens/ai_agent/ai_guide.dart';
import 'package:client/services/ai/session_drawer.dart';
import 'package:client/services/ai/sessions.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/dialog.dart';
import 'package:client/widgets/split_view.dart';
import 'package:client/widgets/tab_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AISessionsPage extends ConsumerWidget {
  const AISessionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(aISessionDetailProvider);
    final showDrawer = detail != null && detail.llmAgents.agents.isNotEmpty;
    return PageSkeleton(
      key: const Key('ai_sessions'),
      topBar: const AISessionsTabs(),
      topBarTrailing: showDrawer ? const AISessionDrawerBar() : null,
      child: const AISessionsBody(),
    );
  }
}

class AISessionDrawerBar extends ConsumerWidget {
  const AISessionDrawerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(aISessionDrawerProvider);
    final services = ref.read(aISessionDrawerServicesProvider(model.sessionId).notifier);
    final l10n = AppLocalizations.of(context)!;
    if (model.isRightPageOpen) {
      return RectangleIconButton.medium(
        tooltip: l10n.session_drawer_collapse,
        icon: Icons.menu,
        iconColor: Theme.of(context).colorScheme.onSurface,
        onPressed: () => services.hideRightPage(),
      );
    }
    return RectangleIconButton.medium(
      tooltip: l10n.session_drawer_expand,
      icon: Icons.menu_open,
      iconColor: Theme.of(context).colorScheme.onSurface,
      onPressed: () => services.showRightPage(),
    );
  }
}

class AISessionsTabs extends ConsumerWidget {
  const AISessionsTabs({super.key});

  void _closeChat(BuildContext context, WidgetRef ref, AISessionModel chat) {
    final l10n = AppLocalizations.of(context)!;
    doActionDialog(
      context,
      l10n.ai_delete_title,
      l10n.ai_delete_desc,
      () {
        ref.read(aISessionsServiceProvider.notifier).deleteSession(chat.id);
      },
      icon: Icon(Icons.warning_amber_rounded, color: Theme.of(context).colorScheme.error),
    );
  }

  Future<void> _renameChat(BuildContext context, WidgetRef ref, AISessionModel chat) async {
    final l10n = AppLocalizations.of(context)!;
    final controller = TextEditingController(text: chat.title);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
        title: Text(l10n.ai_rename_title, style: Theme.of(context).textTheme.titleLarge),
        content: SizedBox(
          width: 320,
          child: TextField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: l10n.ai_name,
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
      ref.read(aISessionsServiceProvider.notifier).updateTitle(chat.id, result);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(aISessionsServiceProvider);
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
                ref.read(aISessionsServiceProvider.notifier).newSession();
              },
              onReorder: (oldIndex, newIndex) {
                ref.read(aISessionsServiceProvider.notifier).reorderSessions(oldIndex, newIndex);
              },
              tabs: [
                for (final chat in chats)
                  CommonTabWrap(
                    avatar: Icon(
                      Icons.auto_awesome,
                      size: kIconSizeSmall,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    label: chat.title.trim().isEmpty ? l10n.ai_new_conversation : chat.title,
                    selected: chat.id == selectedId,
                    items: <PopupMenuEntry>[
                      PopupMenuItem<String>(
                        height: 30,
                        onTap: () => _renameChat(context, ref, chat),
                        child: Text(l10n.ai_rename),
                      ),
                      PopupMenuItem<String>(
                        height: 30,
                        onTap: () => _closeChat(context, ref, chat),
                        child: Text(AppLocalizations.of(context)!.close),
                      ),
                    ],
                    onTap: () {
                      ref.read(aISessionsServiceProvider.notifier).selectSession(chat.id);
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

class AISessionsBody extends ConsumerStatefulWidget {
  const AISessionsBody({super.key});

  @override
  ConsumerState<AISessionsBody> createState() => _AISessionsBodyState();
}

class _AISessionsBodyState extends ConsumerState<AISessionsBody> {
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
    final detail = ref.watch(aISessionDetailProvider);
    if (detail == null) {
      return const SizedBox.shrink();
    }
    if (detail.llmAgents.agents.isEmpty) {
      return const AIAgentGuide();
    }
    final drawer = ref.watch(aISessionDrawerProvider);
    return SplitView(
      controller: _sidebarSplitViewController,
      showSecond: drawer.isRightPageOpen,
      first: AISessionView(
        key: ValueKey(detail.session.id.value),
        detail: detail,
      ),
      second: AISessionSidePanel(
        key: ValueKey('ai-side-${detail.session.id.value}'),
        detail: detail,
      ),
    );
  }
}
