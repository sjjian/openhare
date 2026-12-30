import 'package:client/models/ai_config.dart';
import 'package:client/models/settings.dart';
import 'package:client/screens/page_skeleton.dart';
import 'package:client/services/ai/ai_config.dart';
import 'package:client/services/settings/settings.dart';
import 'package:client/screens/settings/llm_api_setting_dialog.dart';
import 'package:client/screens/settings/mcp_settings.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/dialog.dart';
import 'package:client/widgets/form.dart';
import 'package:client/widgets/loading.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:client/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:client/widgets/divider.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(settingProvider);
    final tab = ref.watch(settingTabServiceProvider).selectedSettingType;
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return PageSkeleton(
      key: const Key("settings"),
      child: BodyPageSkeleton(
        header: Row(
          children: [
            Text(
              l10n.settings,
              style: theme.textTheme.titleLarge,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _SettingsNavTab(
                  label: l10n.settings_tab_general,
                  selected: tab == SettingType.system,
                  onTap: () => ref.read(settingTabServiceProvider.notifier).setSelectedSettingType(SettingType.system),
                ),
                SizedBox(width: kSpacingMedium),
                _SettingsNavTab(
                  label: l10n.llm_api,
                  selected: tab == SettingType.llmApi,
                  onTap: () => ref.read(settingTabServiceProvider.notifier).setSelectedSettingType(SettingType.llmApi),
                ),
                SizedBox(width: kSpacingMedium),
                _SettingsNavTab(
                  label: l10n.settings_tab_mcp,
                  selected: tab == SettingType.mcp,
                  onTap: () => ref.read(settingTabServiceProvider.notifier).setSelectedSettingType(SettingType.mcp),
                ),
              ],
            ),
            Expanded(
              child: IndexedStack(
                index: switch (tab) {
                  SettingType.system => 0,
                  SettingType.llmApi => 1,
                  SettingType.mcp => 2,
                },
                sizing: StackFit.expand,
                children: [
                  SingleChildScrollView(
                    padding: const EdgeInsets.only(top: kSpacingMedium),
                    child: SystemSettingPage(model: model.systemSetting),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: kSpacingMedium),
                    child: const LLMApiSettingPage(),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: kSpacingMedium),
                    child: const MCPSettingPage(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsNavTab extends StatefulWidget {
  const _SettingsNavTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SettingsNavTab> createState() => _SettingsNavTabState();
}

class _SettingsNavTabState extends State<_SettingsNavTab> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final muted = theme.colorScheme.onSurfaceVariant;

    final Color labelColor;
    if (widget.selected) {
      labelColor = _hovering ? Color.lerp(primary, theme.colorScheme.onSurface, 0.15)! : primary;
    } else {
      labelColor = _hovering ? primary : muted;
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: IntrinsicWidth(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.label,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: labelColor,
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 2,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.selected ? primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SystemSettingPage extends ConsumerWidget {
  final SystemSettingModel model;
  const SystemSettingPage({super.key, required this.model});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kSettingsContentMaxWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.preferences,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: kSpacingSmall),
            const PixelDivider(),
            const SizedBox(height: kSpacingMedium),
            _PreferenceRow(
              icon: Icons.language,
              label: l10n.language,
              child: _SettingEnumDropdown(
                value: model.language,
                values: const ["en", "zh"],
                labels: const {"en": "English", "zh": "中文"},
                onChanged: ref.read(systemSettingServiceProvider.notifier).setLanguage,
              ),
            ),
            const SizedBox(height: kSpacingSmall),
            _PreferenceRow(
              icon: Icons.color_lens,
              label: l10n.theme,
              child: _SettingEnumDropdown(
                value: model.theme,
                values: const ["light", "dark"],
                labels: {
                  "light": l10n.theme_light,
                  "dark": l10n.theme_dark,
                },
                onChanged: ref.read(systemSettingServiceProvider.notifier).setTheme,
              ),
            ),
            const SizedBox(height: kSpacingLarge),
            Row(
              children: [
                Text(
                  l10n.settings_shortcuts_section,
                  style: theme.textTheme.titleMedium,
                ),
                const Spacer(),
                LinkButton(
                  text: l10n.settings_shortcut_view_all,
                  onPressed: () => showSqlEditorShortcutsDialog(context, ref),
                ),
              ],
            ),
            const SizedBox(height: kSpacingSmall),
            const PixelDivider(),
            const SizedBox(height: kSpacingMedium),
            ShortcutSettingField(
              label: l10n.button_tooltip_run_sql,
              kind: KeyboardShortcut.sqlExecute,
              leading: const _SettingLeadingIcon(
                icon: Icons.play_circle_outline_rounded,
                iconColor: Colors.green,
              ),
            ),
            const SizedBox(height: kSpacingSmall),
            ShortcutSettingField(
              label: l10n.button_tooltip_run_sql_new_tab,
              kind: KeyboardShortcut.sqlExecuteAdd,
              leading: const _SettingLeadingIcon(
                icon: Icons.not_started_outlined,
                iconColor: Colors.green,
              ),
            ),
            const SizedBox(height: kSpacingSmall),
            ShortcutSettingField(
              label: l10n.button_tooltip_explain_sql,
              kind: KeyboardShortcut.sqlExplain,
              leading: const _SettingLeadingIcon(
                icon: Icons.poll_outlined,
                iconColor: Color.fromARGB(255, 241, 192, 84),
              ),
            ),
            const SizedBox(height: kSpacingSmall),
            ShortcutSettingField(
              label: l10n.button_tooltip_sql_result_download,
              kind: KeyboardShortcut.sqlExport,
              leading: const _SettingLeadingIcon(
                icon: Icons.file_download_sharp,
                iconColor: Colors.green,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreferenceRow extends StatelessWidget {
  const _PreferenceRow({
    required this.icon,
    required this.label,
    required this.child,
  });

  final IconData icon;
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 140,
          child: Row(
            children: [
              _SettingLeadingIcon(icon: icon),
              const SizedBox(width: kSpacingSmall),
              Flexible(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: child,
          ),
        ),
      ],
    );
  }
}

/// 设置项左侧图标容器，统一圆角底色与图标尺寸。
class _SettingLeadingIcon extends StatelessWidget {
  const _SettingLeadingIcon({
    required this.icon,
    this.iconColor,
  });

  final IconData icon;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: kIconButtonSizeMedium,
      height: kIconButtonSizeMedium,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: Alignment.center,
      child: Icon(
        icon,
        size: kIconSizeMedium,
        color: iconColor ?? colorScheme.onSurfaceVariant,
      ),
    );
  }
}

void showSqlEditorShortcutsDialog(BuildContext context, WidgetRef ref) {
  final l10n = AppLocalizations.of(context)!;
  final kinds = sqlEditorBuiltinShortcutKinds;
  final settingService = ref.read(systemSettingServiceProvider.notifier);
  showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return CustomDialog(
        titleIcon: const Icon(Icons.keyboard_rounded),
        title: l10n.settings_shortcut_all_dialog_title,
        subtitle: l10n.settings_shortcut_all_dialog_subtitle,
        maxWidth: 720,
        maxHeight: 640,
        actions: [],
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 表头行
              _ShortcutListRow(
                category: l10n.settings_shortcut_table_category,
                action: l10n.settings_shortcut_table_action,
                binding: l10n.settings_shortcut_table_binding,
              ),
              const PixelDivider(),
              for (var i = 0; i < kinds.length; i++) ...[
                _ShortcutListRow(
                  category: l10n.settings_shortcut_category_sql_editor,
                  action: _shortcutKindLabel(kinds[i], l10n),
                  binding: settingService.getShortcutModel(kinds[i]).toDisplayString(),
                  color: isSqlEditorShortcutNotYetImplemented(kinds[i])
                      ? Theme.of(
                          dialogContext,
                        ).colorScheme.onSurfaceVariant.withValues(alpha: 0.5) // 未启用的快捷键颜色，onSurfaceVariant 颜色不够灰
                      : null,
                ),
                if (i < kinds.length - 1) const PixelDivider(),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class _ShortcutListRow extends StatelessWidget {
  const _ShortcutListRow({
    required this.category,
    required this.action,
    required this.binding,
    this.color,
  });

  static const double _categoryWidth = 112;
  static const double _bindingMinWidth = 96;

  final String category;
  final String action;
  final String binding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final style = color == null ? null : TextStyle(color: color);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: kSpacingSmall, vertical: kSpacingSmall),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: _categoryWidth,
            child: Text(category, style: style),
          ),
          const SizedBox(width: kSpacingSmall),
          Expanded(child: Text(action, style: style)),
          const SizedBox(width: kSpacingMedium),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: _bindingMinWidth),
            child: Text(
              binding,
              style: style,
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }
}

String _shortcutKindLabel(KeyboardShortcut kind, AppLocalizations l10n) {
  return switch (kind) {
    KeyboardShortcut.sqlEditorSelectAll => l10n.settings_shortcut_sql_editor_select_all,
    KeyboardShortcut.sqlEditorCut => l10n.settings_shortcut_sql_editor_cut,
    KeyboardShortcut.sqlEditorCopy => l10n.settings_shortcut_sql_editor_copy,
    KeyboardShortcut.sqlEditorPaste => l10n.settings_shortcut_sql_editor_paste,
    KeyboardShortcut.sqlEditorUndo => l10n.settings_shortcut_sql_editor_undo,
    KeyboardShortcut.sqlEditorRedo => l10n.settings_shortcut_sql_editor_redo,
    KeyboardShortcut.sqlEditorLineSelect => l10n.settings_shortcut_sql_editor_line_select,
    KeyboardShortcut.sqlEditorLineDelete => l10n.settings_shortcut_sql_editor_line_delete,
    KeyboardShortcut.sqlEditorLineDeleteForward => l10n.settings_shortcut_sql_editor_line_delete_forward,
    KeyboardShortcut.sqlEditorLineDeleteBackward => l10n.settings_shortcut_sql_editor_line_delete_backward,
    KeyboardShortcut.sqlEditorLineMoveUp => l10n.settings_shortcut_sql_editor_line_move_up,
    KeyboardShortcut.sqlEditorLineMoveDown => l10n.settings_shortcut_sql_editor_line_move_down,
    KeyboardShortcut.sqlEditorCursorMoveLineStart => l10n.settings_shortcut_sql_editor_cursor_move_line_start,
    KeyboardShortcut.sqlEditorCursorMoveLineEnd => l10n.settings_shortcut_sql_editor_cursor_move_line_end,
    KeyboardShortcut.sqlEditorCursorMovePageStart => l10n.settings_shortcut_sql_editor_cursor_move_page_start,
    KeyboardShortcut.sqlEditorCursorMovePageEnd => l10n.settings_shortcut_sql_editor_cursor_move_page_end,
    KeyboardShortcut.sqlEditorCursorMoveWordBoundaryForward =>
      l10n.settings_shortcut_sql_editor_cursor_move_word_boundary_forward,
    KeyboardShortcut.sqlEditorCursorMoveWordBoundaryBackward =>
      l10n.settings_shortcut_sql_editor_cursor_move_word_boundary_backward,
    KeyboardShortcut.sqlEditorSelectionExtendUp => l10n.settings_shortcut_sql_editor_selection_extend_up,
    KeyboardShortcut.sqlEditorSelectionExtendDown => l10n.settings_shortcut_sql_editor_selection_extend_down,
    KeyboardShortcut.sqlEditorSelectionExtendForward => l10n.settings_shortcut_sql_editor_selection_extend_forward,
    KeyboardShortcut.sqlEditorSelectionExtendBackward => l10n.settings_shortcut_sql_editor_selection_extend_backward,
    KeyboardShortcut.sqlEditorSelectionExtendLineStart => l10n.settings_shortcut_sql_editor_selection_extend_line_start,
    KeyboardShortcut.sqlEditorSelectionExtendLineEnd => l10n.settings_shortcut_sql_editor_selection_extend_line_end,
    KeyboardShortcut.sqlEditorSelectionExtendPageStart => l10n.settings_shortcut_sql_editor_selection_extend_page_start,
    KeyboardShortcut.sqlEditorSelectionExtendPageEnd => l10n.settings_shortcut_sql_editor_selection_extend_page_end,
    KeyboardShortcut.sqlEditorSelectionExtendWordBoundaryForward =>
      l10n.settings_shortcut_sql_editor_selection_extend_word_boundary_forward,
    KeyboardShortcut.sqlEditorSelectionExtendWordBoundaryBackward =>
      l10n.settings_shortcut_sql_editor_selection_extend_word_boundary_backward,
    KeyboardShortcut.sqlEditorWordDeleteForward => l10n.settings_shortcut_sql_editor_word_delete_forward,
    KeyboardShortcut.sqlEditorWordDeleteBackward => l10n.settings_shortcut_sql_editor_word_delete_backward,
    KeyboardShortcut.sqlEditorOutdent => l10n.settings_shortcut_sql_editor_outdent,
    KeyboardShortcut.sqlEditorTransposeCharacters => l10n.settings_shortcut_sql_editor_transpose_characters,
    KeyboardShortcut.sqlEditorSingleLineComment => l10n.settings_shortcut_sql_editor_single_line_comment,
    KeyboardShortcut.sqlEditorMultiLineComment => l10n.settings_shortcut_sql_editor_multi_line_comment,
    KeyboardShortcut.sqlEditorFind => l10n.settings_shortcut_sql_editor_find,
    KeyboardShortcut.sqlEditorFindToggleMatchCase => l10n.settings_shortcut_sql_editor_find_toggle_match_case,
    KeyboardShortcut.sqlEditorFindToggleRegex => l10n.settings_shortcut_sql_editor_find_toggle_regex,
    KeyboardShortcut.sqlEditorReplace => l10n.settings_shortcut_sql_editor_replace,
    KeyboardShortcut.sqlEditorSave => l10n.settings_shortcut_sql_editor_save,
    _ => kind.name,
  };
}

class ShortcutSettingField extends ConsumerStatefulWidget {
  const ShortcutSettingField({
    super.key,
    required this.kind,
    required this.leading,
    required this.label,
  });

  final KeyboardShortcut kind;
  final Widget leading;
  final String label;

  @override
  ConsumerState<ShortcutSettingField> createState() => ShortcutSettingFieldState();
}

class ShortcutSettingFieldState extends ConsumerState<ShortcutSettingField> {
  String? _conflictMessage;
  final FocusNode _focusNode = FocusNode();
  late final bool Function(KeyEvent) _hardwareHandler;
  bool _hardwareHandlerAttached = false;

  @override
  void initState() {
    super.initState();
    _hardwareHandler = _onHardwareKeyEvent;
    _focusNode.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (_focusNode.hasFocus) {
      setState(() => _conflictMessage = null);
      if (!_hardwareHandlerAttached) {
        HardwareKeyboard.instance.addHandler(_hardwareHandler);
        _hardwareHandlerAttached = true;
      }
    } else {
      _detachHardwareHandler();
    }
    setState(() {});
  }

  void _detachHardwareHandler() {
    if (_hardwareHandlerAttached) {
      HardwareKeyboard.instance.removeHandler(_hardwareHandler);
      _hardwareHandlerAttached = false;
    }
  }

  bool _tryApply(ShortcutModel? committed) {
    final attempted = committed ?? defaultShortcutModel(widget.kind);
    try {
      ref.read(systemSettingServiceProvider.notifier).setShortcutModel(widget.kind, attempted);
    } on ShortcutCombinationRequiredException {
      setState(() {
        _conflictMessage = AppLocalizations.of(context)!.settings_shortcut_requires_combination;
      });
      return false;
    } on ShortcutBindingConflictException {
      setState(() {
        _conflictMessage = AppLocalizations.of(context)!.settings_shortcut_conflict(attempted.toDisplayString());
      });
      return false;
    }
    setState(() => _conflictMessage = null);
    return true;
  }

  bool _isModifierLogicalKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.shift ||
        key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight ||
        key == LogicalKeyboardKey.control ||
        key == LogicalKeyboardKey.controlLeft ||
        key == LogicalKeyboardKey.controlRight ||
        key == LogicalKeyboardKey.alt ||
        key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight ||
        key == LogicalKeyboardKey.meta ||
        key == LogicalKeyboardKey.metaLeft ||
        key == LogicalKeyboardKey.metaRight ||
        key == LogicalKeyboardKey.capsLock;
  }

  ShortcutModel? _shortcutFromKeyDown(KeyDownEvent event) {
    if (_isModifierLogicalKey(event.logicalKey)) {
      return null;
    }
    final hw = HardwareKeyboard.instance;
    return ShortcutModel(
      keyId: event.logicalKey.keyId,
      meta: hw.isMetaPressed,
      control: hw.isControlPressed,
      alt: hw.isAltPressed,
      shift: hw.isShiftPressed,
    );
  }

  bool _onHardwareKeyEvent(KeyEvent event) {
    if (!_focusNode.hasFocus) {
      return false;
    }
    if (event is! KeyDownEvent) {
      return false;
    }

    if (event.logicalKey == LogicalKeyboardKey.tab) {
      return false;
    }

    if (event.logicalKey == LogicalKeyboardKey.backspace || event.logicalKey == LogicalKeyboardKey.delete) {
      _tryApply(null);
      return true;
    }

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _focusNode.unfocus();
      return true;
    }

    final stored = _shortcutFromKeyDown(event);
    if (stored == null) {
      return false;
    }

    _tryApply(stored);
    return true;
  }

  @override
  void dispose() {
    _detachHardwareHandler();
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final notifier = ref.read(systemSettingServiceProvider.notifier);
    final displayLabel = notifier.getShortcutModel(widget.kind).toDisplayString();

    final colorScheme = theme.colorScheme;
    final primary = colorScheme.primary;
    final outlineVariant = colorScheme.outlineVariant;
    final hasFocus = _focusNode.hasFocus;

    final captureField = Tooltip(
      message: l10n.settings_shortcut_field_hint,
      waitDuration: const Duration(milliseconds: 400),
      child: Focus(
        focusNode: _focusNode,
        child: MouseRegion(
          cursor: SystemMouseCursors.text,
          child: GestureDetector(
            onTap: () => _focusNode.requestFocus(),
            behavior: HitTestBehavior.opaque,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              height: 36,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: hasFocus ? colorScheme.surfaceContainerLowest : colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: hasFocus ? primary : outlineVariant,
                  width: hasFocus ? 1.5 : 1,
                ),
              ),
              child: Text(
                displayLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return TapRegion(
      onTapOutside: (_) {
        _focusNode.unfocus();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              widget.leading,
              const SizedBox(width: kSpacingSmall),
              Expanded(
                child: Text(
                  widget.label,
                  style: theme.textTheme.bodyMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: kSpacingMedium),
              SizedBox(width: 140, child: captureField),
            ],
          ),
          if (_conflictMessage != null) ...[
            const SizedBox(height: kSpacingTiny),
            Padding(
              padding: const EdgeInsets.only(left: kIconButtonSizeMedium + kSpacingSmall),
              child: Text(
                _conflictMessage!,
                style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.error),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SettingEnumDropdown extends StatefulWidget {
  const _SettingEnumDropdown({
    required this.value,
    required this.values,
    required this.labels,
    required this.onChanged,
  });

  final String value;
  final List<String> values;
  final Map<String, String> labels;
  final ValueChanged<String> onChanged;

  @override
  State<_SettingEnumDropdown> createState() => _SettingEnumDropdownState();
}

class _SettingEnumDropdownState extends State<_SettingEnumDropdown> {
  late final TextEditingController _controller;
  final TrackedFormValidationController _validationController = TrackedFormValidationController();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
    _controller.addListener(_handleControllerChanged);
  }

  @override
  void didUpdateWidget(covariant _SettingEnumDropdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _controller.text = widget.value;
    }
  }

  void _handleControllerChanged() {
    final value = _controller.text;
    if (value != widget.value) {
      widget.onChanged(value);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handleControllerChanged);
    _controller.dispose();
    _validationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 140,
      child: TrackedEnumFormField(
        validationController: _validationController,
        fieldName: 'setting',
        label: '',
        hideLabel: true,
        controller: _controller,
        enumValues: widget.values,
        labels: widget.labels,
      ),
    );
  }
}

class LLMApiSettingPage extends ConsumerWidget {
  const LLMApiSettingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final models = ref.watch(lLMAgentServiceProvider);

    return GridView.extent(
      maxCrossAxisExtent: 360,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.08,
      children: [
        for (var id in models.agents.keys)
          LLMApiSettingItem(
            key: Key(id.value.toString()),
            model: models.agents[id]!,
            onUpdate: (m) {
              ref.read(lLMAgentServiceProvider.notifier).updateSetting(id, m);
            },
            onDelete: (m) {
              ref.read(lLMAgentServiceProvider.notifier).delete(m);
            },
          ),
        AddLLMApiSettingItem(
          onAdd: (m) {
            ref.read(lLMAgentServiceProvider.notifier).create(m);
          },
        ),
      ],
    );
  }
}

class LLMApiSettingItem extends ConsumerWidget {
  final LLMAgentModel model;
  final Function(LLMAgentSettingModel) onUpdate;
  final Function(LLMAgentId) onDelete;

  const LLMApiSettingItem({
    super.key,
    required this.model,
    required this.onUpdate,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(lLMAgentServiceProvider).agents[model.id]!.status;

    return Container(
      constraints: const BoxConstraints(),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow, // LLM API配置卡片的背景颜色
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant), // 添加模型的卡片边框颜色
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(kSpacingMedium, kSpacingSmall, kSpacingMedium, kSpacingSmall),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    model.setting.name,
                    style: Theme.of(context).textTheme.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                RectangleIconButton.small(
                  icon: Icons.close,
                  onPressed: () {
                    onDelete(model.id); // todo: 需要二次确认
                  },
                ),
              ],
            ),
            const SizedBox(height: kSpacingSmall),
            _InfoRow(label: 'Provider', value: model.setting.provider.displayName),
            const SizedBox(height: kSpacingTiny),
            _InfoRow(label: 'Base URL', value: model.setting.baseUrl),
            const SizedBox(height: kSpacingTiny),
            _InfoRow(
              label: 'API Key',
              value: model.setting.apiKey.length > 10
                  ? model.setting.apiKey.replaceRange(
                      4,
                      model.setting.apiKey.length - 4,
                      '*' * (model.setting.apiKey.length - 8),
                    )
                  : model.setting.apiKey,
            ),
            const SizedBox(height: kSpacingTiny),
            _InfoRow(label: 'Model', value: model.setting.modelName),
            const SizedBox(height: kSpacingTiny),
            _InfoRow(
              label: 'Context',
              value: '${model.setting.contextWindow}${model.setting.vision ? ' · vision' : ''}',
            ),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                const Spacer(),
                switch (status.state) {
                  LLMAgentState.testing => const Loading.small(),
                  LLMAgentState.available => RectangleIconButton.small(
                    tooltip: AppLocalizations.of(context)!.button_tooltip_ai_test,
                    icon: Icons.check_circle_outline,
                    iconColor: Colors.green,
                    onPressed: () {
                      ref.read(lLMAgentServiceProvider.notifier).ping(model.id);
                    },
                  ),
                  LLMAgentState.unavailable => RectangleIconButton.small(
                    tooltip: status.error ?? "",
                    icon: Icons.error_outline,
                    iconColor: Colors.red,
                    onPressed: () {
                      ref.read(lLMAgentServiceProvider.notifier).ping(model.id);
                    },
                  ),
                  LLMAgentState.unknown => RectangleIconButton.small(
                    tooltip: AppLocalizations.of(context)!.button_tooltip_ai_test,
                    icon: Icons.flash_on,
                    onPressed: () {
                      ref.read(lLMAgentServiceProvider.notifier).ping(model.id);
                    },
                  ),
                },
                RectangleIconButton.small(
                  icon: Icons.edit,
                  onPressed: () {
                    showLLMApiSettingDialog(
                      context,
                      '${AppLocalizations.of(context)!.update}: ${model.setting.name}',
                      model,
                      onUpdate,
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class AddLLMApiSettingItem extends StatelessWidget {
  final Function(LLMAgentSettingModel) onAdd;
  const AddLLMApiSettingItem({super.key, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow, // 添加模型的卡片背景颜色
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant), // 添加模型的卡片边框颜色
      ),
      child: Center(
        child: IconButton(
          onPressed: () {
            showLLMApiSettingDialog(
              context,
              AppLocalizations.of(context)!.create,
              null,
              onAdd,
            );
          },
          icon: Icon(
            Icons.add,
            size: kIconSizeLarge,
            color: Theme.of(context).colorScheme.onSurfaceVariant, // 添加模型的按钮颜色
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          "$label: ",
          style: Theme.of(context).textTheme.bodySmall,
        ),
        Expanded(
          child: Text(
            value,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
