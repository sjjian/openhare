import 'dart:async';

import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/sessions.dart';
import 'package:client/screens/sessions/session_operation_bar.dart';
import 'package:client/services/sessions/sessions.dart';
import 'package:client/services/settings/settings.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/menu.dart';
import 'package:client/widgets/tooltip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sql_editor/sql_editor.dart';

class SqlEditorContextMenu extends ConsumerWidget {
  const SqlEditorContextMenu({super.key, required this.menuContext});

  final SqlEditorContextMenuContext menuContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SessionOpBarModel? barModel = ref.watch(sessionOpBarProvider);
    final AppLocalizations l10n = AppLocalizations.of(context)!;
    final shortcutSvc = ref.read(systemSettingServiceProvider.notifier);

    Widget menuItem({
      required IconData icon,
      required String label,
      required String? shortcutLabel,
      required VoidCallback? onTap,
      bool enabled = true,
    }) {
      return InkWell(
        onTap: onTap == null
            ? null
            : () {
                onTap();
                menuContext.hideToolbar();
              },
        child: OverlayMenuItem(
          height: 40,
          child: Opacity(
            opacity: enabled ? 1 : 0.38,
            child: _leadingRow(
              context,
              icon: icon,
              label: label,
              shortcutLabel: shortcutLabel,
            ),
          ),
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: Container(
        width: 250,
        constraints: const BoxConstraints(maxHeight: 400),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLowest,
          border: Border.all(color: Theme.of(context).colorScheme.outline),
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Theme.of(context).colorScheme.outline,
              blurRadius: 10,
            ),
          ],
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (barModel != null)
                _sqlActionsHeader(
                  context,
                  ref,
                  barModel,
                  l10n,
                  shortcutSvc,
                ),
              menuItem(
                icon: Icons.content_copy_rounded,
                label: MaterialLocalizations.of(context).copyButtonLabel,
                shortcutLabel: shortcutSvc.getShortcutModel(KeyboardShortcut.sqlEditorCopy).toDisplayString(),
                onTap: menuContext.hasSelection ? menuContext.copy : null,
                enabled: menuContext.hasSelection,
              ),
              menuItem(
                icon: Icons.content_paste_rounded,
                label: MaterialLocalizations.of(context).pasteButtonLabel,
                shortcutLabel: shortcutSvc.getShortcutModel(KeyboardShortcut.sqlEditorPaste).toDisplayString(),
                onTap: menuContext.paste,
              ),
              menuItem(
                icon: Icons.select_all_rounded,
                label: l10n.sql_editor_menu_select_all,
                shortcutLabel: shortcutSvc.getShortcutModel(KeyboardShortcut.sqlEditorSelectAll).toDisplayString(),
                onTap: menuContext.selectAll,
              ),
              menuItem(
                icon: Icons.undo_rounded,
                label: l10n.sql_editor_menu_undo,
                shortcutLabel: shortcutSvc.getShortcutModel(KeyboardShortcut.sqlEditorUndo).toDisplayString(),
                onTap: menuContext.canUndo ? menuContext.undo : null,
                enabled: menuContext.canUndo,
              ),
              menuItem(
                icon: Icons.redo_rounded,
                label: l10n.sql_editor_menu_redo,
                shortcutLabel: shortcutSvc.getShortcutModel(KeyboardShortcut.sqlEditorRedo).toDisplayString(),
                onTap: menuContext.canRedo ? menuContext.redo : null,
                enabled: menuContext.canRedo,
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sqlActionsHeader(
    BuildContext context,
    WidgetRef ref,
    SessionOpBarModel barModel,
    AppLocalizations l10n,
    SystemSettingService shortcutSvc,
  ) {
    final bool idle = SQLConnectState.isIdle(barModel.state);
    final Color outline = Theme.of(context).colorScheme.outlineVariant;
    return OverlayMenuHeader(
      height: 42,
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(kSpacingTiny, 0, 0, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: [
                    _MenuIconButton(
                      tooltip: tooltipWithShortcutDisplay(
                        l10n.button_tooltip_run_sql,
                        shortcutSvc.getShortcutModel(KeyboardShortcut.sqlExecute).toDisplayString(),
                      ),
                      icon: Icons.play_circle_outline_rounded,
                      iconColor: idle ? Colors.green : Colors.grey,
                      onPressed: () {
                        sessionOpBarRunExecute(
                          context: context,
                          ref: ref,
                          model: barModel,
                          codeController: menuContext.controller,
                        );
                        menuContext.hideToolbar();
                      },
                    ),
                    const SizedBox(width: kSpacingTiny),
                    _MenuIconButton(
                      tooltip: tooltipWithShortcutDisplay(
                        l10n.button_tooltip_run_sql_new_tab,
                        shortcutSvc.getShortcutModel(KeyboardShortcut.sqlExecuteAdd).toDisplayString(),
                      ),
                      icon: Icons.not_started_outlined,
                      iconColor: idle ? Colors.green : Colors.grey,
                      onPressed: () {
                        sessionOpBarRunExecuteAdd(
                          context: context,
                          ref: ref,
                          model: barModel,
                          codeController: menuContext.controller,
                        );
                        menuContext.hideToolbar();
                      },
                    ),
                    const SizedBox(width: kSpacingTiny),
                    if (sessionOpBarSupportsExplain(barModel))
                      _MenuIconButton(
                        tooltip: tooltipWithShortcutDisplay(
                          l10n.button_tooltip_explain_sql,
                          shortcutSvc.getShortcutModel(KeyboardShortcut.sqlExplain).toDisplayString(),
                        ),
                        icon: Icons.poll_outlined,
                        iconColor: idle ? const Color.fromARGB(255, 241, 192, 84) : Colors.grey,
                        onPressed: () {
                          sessionOpBarExplain(
                            context: context,
                            ref: ref,
                            model: barModel,
                            codeController: menuContext.controller,
                          );
                          menuContext.hideToolbar();
                        },
                      ),
                    const SizedBox(width: kSpacingTiny),
                    _MenuIconButton(
                      tooltip: tooltipWithShortcutDisplay(
                        l10n.button_tooltip_sql_result_download,
                        shortcutSvc.getShortcutModel(KeyboardShortcut.sqlExport).toDisplayString(),
                      ),
                      icon: Icons.file_download_sharp,
                      iconColor: Colors.green,
                      verticalOffset: 1,
                      onPressed: () {
                        sessionOpBarExportDownload(
                          context: context,
                          model: barModel,
                          codeController: menuContext.controller,
                        );
                        menuContext.hideToolbar();
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          Divider(height: 1, thickness: 1, color: outline),
        ],
      ),
    );
  }

  Widget _leadingRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    String? shortcutLabel,
  }) {
    final ThemeData theme = Theme.of(context);
    final Color color = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kSpacingTiny),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Row(
          children: [
            RectangleIconButton.medium(
              icon: icon,
              iconColor: color,
              onPressed: null,
            ),
            const SizedBox(width: kSpacingTiny),
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (shortcutLabel != null) ...[
              const SizedBox(width: kSpacingTiny),
              Text(
                shortcutLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: kSpacingSmall),
            ],
          ],
        ),
      ),
    );
  }
}


/// 右键菜单处于 [CompositedTransformFollower] 内，Flutter 原生 [Tooltip]
/// 通过 [OverlayPortal] 实现，在该场景下会触发 RenderFollowerLayer 布局断言。
/// 这里使用独立的根 OverlayEntry 实现悬浮提示。
class _MenuIconButton extends StatefulWidget {
  const _MenuIconButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.iconColor,
    this.verticalOffset = 0,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final Color? iconColor;
  final double verticalOffset;

  @override
  State<_MenuIconButton> createState() => _MenuIconButtonState();
}

class _MenuIconButtonState extends State<_MenuIconButton> {
  OverlayEntry? _tooltipEntry;
  Timer? _showTimer;

  void _scheduleShow() {
    _showTimer?.cancel();
    _showTimer = Timer(const Duration(milliseconds: 500), _show);
  }

  void _show() {
    _hide();
    if (!mounted) {
      return;
    }
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    if (box == null) {
      return;
    }
    final OverlayState? overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) {
      return;
    }
    final Offset origin = box.localToGlobal(Offset.zero);
    final Size screen = MediaQuery.sizeOf(context);
    _tooltipEntry = OverlayEntry(
      builder: (BuildContext overlayContext) {
        final double top = origin.dy + box.size.height + 4 <= screen.height - 32
            ? origin.dy + box.size.height + 4
            : (origin.dy - 32).clamp(8.0, screen.height - 32);
        final double left = origin.dx.clamp(8.0, screen.width - 220);
        return Positioned(
          left: left,
          top: top,
          child: IgnorePointer(
            child: Material(
              color: Colors.transparent,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 210),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xDE000000),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  widget.tooltip,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_tooltipEntry!);
  }

  void _hide() {
    _showTimer?.cancel();
    _showTimer = null;
    _tooltipEntry?.remove();
    _tooltipEntry = null;
  }

  @override
  void dispose() {
    _hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => _scheduleShow(),
      onExit: (_) => _hide(),
      child: RectangleIconButton.medium(
        icon: widget.icon,
        iconColor: widget.iconColor,
        verticalOffset: widget.verticalOffset,
        onPressed: () {
          _hide();
          widget.onPressed?.call();
        },
      ),
    );
  }
}
