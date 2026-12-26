import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show SingleActivator;
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:sql_editor/sql_editor.dart';

part 'keyboard.freezed.dart';
part 'keyboard.g.dart';

enum KeyboardShortcut {
  sqlExecute,
  sqlExecuteAdd,
  sqlExplain,
  sqlExport,
  // 以下对应 pkg/sql_editor 的 SqlEditorShortcut（仅含组合键；单键如方向键/Tab/Enter 等不纳入）
  sqlEditorSelectAll,
  sqlEditorCut,
  sqlEditorCopy,
  sqlEditorPaste,
  sqlEditorUndo,
  sqlEditorRedo,
  sqlEditorLineSelect,
  sqlEditorLineDelete,
  sqlEditorLineDeleteForward,
  sqlEditorLineDeleteBackward,
  sqlEditorLineMoveUp,
  sqlEditorLineMoveDown,
  sqlEditorCursorMoveLineStart,
  sqlEditorCursorMoveLineEnd,
  sqlEditorCursorMovePageStart,
  sqlEditorCursorMovePageEnd,
  sqlEditorCursorMoveWordBoundaryForward,
  sqlEditorCursorMoveWordBoundaryBackward,
  sqlEditorSelectionExtendUp,
  sqlEditorSelectionExtendDown,
  sqlEditorSelectionExtendForward,
  sqlEditorSelectionExtendBackward,
  sqlEditorSelectionExtendLineStart,
  sqlEditorSelectionExtendLineEnd,
  sqlEditorSelectionExtendPageStart,
  sqlEditorSelectionExtendPageEnd,
  sqlEditorSelectionExtendWordBoundaryForward,
  sqlEditorSelectionExtendWordBoundaryBackward,
  sqlEditorWordDeleteForward,
  sqlEditorWordDeleteBackward,
  sqlEditorOutdent,
  sqlEditorTransposeCharacters,
  sqlEditorSingleLineComment,
  sqlEditorMultiLineComment,
  sqlEditorFind,
  sqlEditorFindToggleMatchCase,
  sqlEditorFindToggleRegex,
  sqlEditorReplace,
  sqlEditorSave;

  static KeyboardShortcut fromName(String name) {
    return KeyboardShortcut.values.firstWhere((e) => e.name == name, orElse: () => KeyboardShortcut.values.first);
  }
}

const canUpdateShortcutKinds = <KeyboardShortcut>{
  KeyboardShortcut.sqlExecute,
  KeyboardShortcut.sqlExecuteAdd,
  KeyboardShortcut.sqlExplain,
  KeyboardShortcut.sqlExport,
};

/// 内置 SQL 编辑器快捷键（不含可配置的 sqlExecute*）
List<KeyboardShortcut> get sqlEditorBuiltinShortcutKinds =>
    KeyboardShortcut.values.where((k) => !canUpdateShortcutKinds.contains(k)).toList(growable: false);

/// 已登记默认键位、客户端/sql_editor 侧尚未完整接入（设置弹窗中灰色展示，仍参与冲突检测）。
const sqlEditorShortcutKindsNotYetImplemented = <KeyboardShortcut>{
  KeyboardShortcut.sqlEditorFind,
  KeyboardShortcut.sqlEditorFindToggleMatchCase,
  KeyboardShortcut.sqlEditorFindToggleRegex,
  KeyboardShortcut.sqlEditorReplace,
  KeyboardShortcut.sqlEditorSingleLineComment,
  KeyboardShortcut.sqlEditorMultiLineComment,
};

bool isSqlEditorShortcutNotYetImplemented(KeyboardShortcut kind) =>
    sqlEditorShortcutKindsNotYetImplemented.contains(kind);

ShortcutModel _shortcut(
  LogicalKeyboardKey key, {
  bool meta = false,
  bool control = false,
  bool alt = false,
  bool shift = false,
}) => ShortcutModel(keyId: key.keyId, meta: meta, control: control, alt: alt, shift: shift);

final _keyboardShortcutDefaultsMacOS = <KeyboardShortcut, ShortcutModel>{
  KeyboardShortcut.sqlExecute: _shortcut(LogicalKeyboardKey.digit1, meta: true),
  KeyboardShortcut.sqlExecuteAdd: _shortcut(LogicalKeyboardKey.digit2, meta: true),
  KeyboardShortcut.sqlExplain: _shortcut(LogicalKeyboardKey.digit3, meta: true),
  KeyboardShortcut.sqlExport: _shortcut(LogicalKeyboardKey.digit4, meta: true),
};

final _keyboardShortcutDefaultsWinLinux = <KeyboardShortcut, ShortcutModel>{
  KeyboardShortcut.sqlExecute: _shortcut(LogicalKeyboardKey.digit1, control: true),
  KeyboardShortcut.sqlExecuteAdd: _shortcut(LogicalKeyboardKey.digit2, control: true),
  KeyboardShortcut.sqlExplain: _shortcut(LogicalKeyboardKey.digit3, control: true),
  KeyboardShortcut.sqlExport: _shortcut(LogicalKeyboardKey.digit4, control: true),
};

final _keyboardShortcutDefaultsByPlatform = <TargetPlatform, Map<KeyboardShortcut, ShortcutModel>>{
  TargetPlatform.macOS: _keyboardShortcutDefaultsMacOS,
  TargetPlatform.windows: _keyboardShortcutDefaultsWinLinux,
  TargetPlatform.linux: _keyboardShortcutDefaultsWinLinux,
};

SqlEditorShortcut? _toSqlEditorShortcut(KeyboardShortcut shortcut) {
  return switch (shortcut) {
    KeyboardShortcut.sqlEditorSelectAll => SqlEditorShortcut.selectAll,
    KeyboardShortcut.sqlEditorCut => SqlEditorShortcut.cut,
    KeyboardShortcut.sqlEditorCopy => SqlEditorShortcut.copy,
    KeyboardShortcut.sqlEditorPaste => SqlEditorShortcut.paste,
    KeyboardShortcut.sqlEditorUndo => SqlEditorShortcut.undo,
    KeyboardShortcut.sqlEditorRedo => SqlEditorShortcut.redo,
    KeyboardShortcut.sqlEditorLineSelect => SqlEditorShortcut.lineSelect,
    KeyboardShortcut.sqlEditorLineDelete => SqlEditorShortcut.lineDelete,
    KeyboardShortcut.sqlEditorLineDeleteForward => SqlEditorShortcut.lineDeleteForward,
    KeyboardShortcut.sqlEditorLineDeleteBackward => SqlEditorShortcut.lineDeleteBackward,
    KeyboardShortcut.sqlEditorLineMoveUp => SqlEditorShortcut.lineMoveUp,
    KeyboardShortcut.sqlEditorLineMoveDown => SqlEditorShortcut.lineMoveDown,
    KeyboardShortcut.sqlEditorCursorMoveLineStart => SqlEditorShortcut.cursorMoveLineStart,
    KeyboardShortcut.sqlEditorCursorMoveLineEnd => SqlEditorShortcut.cursorMoveLineEnd,
    KeyboardShortcut.sqlEditorCursorMovePageStart => SqlEditorShortcut.cursorMovePageStart,
    KeyboardShortcut.sqlEditorCursorMovePageEnd => SqlEditorShortcut.cursorMovePageEnd,
    KeyboardShortcut.sqlEditorCursorMoveWordBoundaryForward => SqlEditorShortcut.cursorMoveWordBoundaryForward,
    KeyboardShortcut.sqlEditorCursorMoveWordBoundaryBackward => SqlEditorShortcut.cursorMoveWordBoundaryBackward,
    KeyboardShortcut.sqlEditorSelectionExtendUp => SqlEditorShortcut.selectionExtendUp,
    KeyboardShortcut.sqlEditorSelectionExtendDown => SqlEditorShortcut.selectionExtendDown,
    KeyboardShortcut.sqlEditorSelectionExtendForward => SqlEditorShortcut.selectionExtendForward,
    KeyboardShortcut.sqlEditorSelectionExtendBackward => SqlEditorShortcut.selectionExtendBackward,
    KeyboardShortcut.sqlEditorSelectionExtendLineStart => SqlEditorShortcut.selectionExtendLineStart,
    KeyboardShortcut.sqlEditorSelectionExtendLineEnd => SqlEditorShortcut.selectionExtendLineEnd,
    KeyboardShortcut.sqlEditorSelectionExtendPageStart => SqlEditorShortcut.selectionExtendPageStart,
    KeyboardShortcut.sqlEditorSelectionExtendPageEnd => SqlEditorShortcut.selectionExtendPageEnd,
    KeyboardShortcut.sqlEditorSelectionExtendWordBoundaryForward =>
      SqlEditorShortcut.selectionExtendWordBoundaryForward,
    KeyboardShortcut.sqlEditorSelectionExtendWordBoundaryBackward =>
      SqlEditorShortcut.selectionExtendWordBoundaryBackward,
    KeyboardShortcut.sqlEditorWordDeleteForward => SqlEditorShortcut.wordDeleteForward,
    KeyboardShortcut.sqlEditorWordDeleteBackward => SqlEditorShortcut.wordDeleteBackward,
    KeyboardShortcut.sqlEditorOutdent => SqlEditorShortcut.outdent,
    KeyboardShortcut.sqlEditorTransposeCharacters => SqlEditorShortcut.transposeCharacters,
    KeyboardShortcut.sqlEditorSingleLineComment => SqlEditorShortcut.singleLineComment,
    KeyboardShortcut.sqlEditorMultiLineComment => SqlEditorShortcut.multiLineComment,
    KeyboardShortcut.sqlEditorFind => SqlEditorShortcut.find,
    KeyboardShortcut.sqlEditorFindToggleMatchCase => SqlEditorShortcut.findToggleMatchCase,
    KeyboardShortcut.sqlEditorFindToggleRegex => SqlEditorShortcut.findToggleRegex,
    KeyboardShortcut.sqlEditorReplace => SqlEditorShortcut.replace,
    KeyboardShortcut.sqlEditorSave => SqlEditorShortcut.save,
    KeyboardShortcut.sqlExecute ||
    KeyboardShortcut.sqlExecuteAdd ||
    KeyboardShortcut.sqlExplain ||
    KeyboardShortcut.sqlExport =>
      null,
  };
}

ShortcutModel defaultShortcutModel(KeyboardShortcut shortcut) {
  final SqlEditorShortcut? editorShortcut = _toSqlEditorShortcut(shortcut);
  if (editorShortcut != null) {
    final SqlEditorShortcutBinding binding = defaultSqlEditorShortcutBinding(editorShortcut, defaultTargetPlatform);
    return ShortcutModel(
      keyId: binding.keyId,
      meta: binding.meta,
      control: binding.control,
      alt: binding.alt,
      shift: binding.shift,
    );
  }
  final map = _keyboardShortcutDefaultsByPlatform[defaultTargetPlatform] ?? _keyboardShortcutDefaultsWinLinux;
  return map[shortcut] ?? _keyboardShortcutDefaultsWinLinux[shortcut]!;
}

@freezed
abstract class ShortcutModel with _$ShortcutModel {
  const ShortcutModel._();

  bool get isCombinationShortcut => meta || control || alt || shift;

  const factory ShortcutModel({
    required int keyId,
    @Default(false) bool meta,
    @Default(false) bool control,
    @Default(false) bool alt,
    @Default(false) bool shift,
  }) = _ShortcutModel;

  factory ShortcutModel.fromJson(Map<String, dynamic> json) => _$ShortcutModelFromJson(json);

  factory ShortcutModel.fromSingleActivator(SingleActivator a) {
    return ShortcutModel(
      keyId: a.trigger.keyId,
      meta: a.meta,
      control: a.control,
      alt: a.alt,
      shift: a.shift,
    );
  }

  SingleActivator? toSingleActivator() {
    final trigger = LogicalKeyboardKey.findKeyByKeyId(keyId);
    if (trigger == null) {
      return null;
    }
    return SingleActivator(
      trigger,
      meta: meta,
      control: control,
      alt: alt,
      shift: shift,
    );
  }

  static ShortcutModel? fromStorageJson(String raw) {
    if (raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      final model = ShortcutModel.fromJson(decoded);
      final activator = model.toSingleActivator();
      if (activator == null) {
        return null;
      }
      return ShortcutModel.fromSingleActivator(activator);
    } catch (_) {
      return null;
    }
  }

  String toStorageJson() => jsonEncode(toJson());

  static final Map<int, String> _triggerDisplaySymbolByKeyId = {
    LogicalKeyboardKey.arrowUp.keyId: '↑',
    LogicalKeyboardKey.arrowDown.keyId: '↓',
    LogicalKeyboardKey.arrowLeft.keyId: '←',
    LogicalKeyboardKey.arrowRight.keyId: '→',
    LogicalKeyboardKey.pageUp.keyId: 'PgUp',
    LogicalKeyboardKey.pageDown.keyId: 'PgDn',
    LogicalKeyboardKey.enter.keyId: '↵',
    LogicalKeyboardKey.numpadEnter.keyId: '↵',
    LogicalKeyboardKey.tab.keyId: 'Tab',
    LogicalKeyboardKey.backspace.keyId: 'Backspace',
    LogicalKeyboardKey.delete.keyId: 'Delete',
    LogicalKeyboardKey.escape.keyId: 'Esc',
  };

  static String _triggerDisplayLabel(LogicalKeyboardKey trigger) {
    final symbol = _triggerDisplaySymbolByKeyId[trigger.keyId];
    if (symbol != null) {
      return symbol;
    }
    final label = trigger.keyLabel;
    if (label.isNotEmpty && label != ' ') {
      return label.length == 1 ? label.toUpperCase() : label;
    }
    return trigger.debugName ?? '?';
  }

  String toDisplayString() {
    final trigger = LogicalKeyboardKey.findKeyByKeyId(keyId);
    final String triggerLabel;
    if (trigger == null) {
      triggerLabel = '?';
    } else {
      triggerLabel = _triggerDisplayLabel(trigger);
    }
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final mods = <String>[];
    if (mac) {
      if (meta) mods.add('⌘');
      if (control) mods.add('⌃');
      if (alt) mods.add('⌥');
      if (shift) mods.add('⇧');
    } else {
      if (meta) mods.add('Meta');
      if (control) mods.add('Ctrl');
      if (alt) mods.add('Alt');
      if (shift) mods.add('Shift');
    }
    return mac ? [...mods, triggerLabel].join(' ') : [...mods, triggerLabel].join(' + ');
  }
}
