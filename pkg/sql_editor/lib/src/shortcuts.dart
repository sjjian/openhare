import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

enum SqlEditorShortcut {
  selectAll,
  cut,
  copy,
  paste,
  undo,
  redo,
  lineSelect,
  lineDelete,
  lineDeleteForward,
  lineDeleteBackward,
  lineMoveUp,
  lineMoveDown,
  cursorMoveLineStart,
  cursorMoveLineEnd,
  cursorMovePageStart,
  cursorMovePageEnd,
  cursorMoveWordBoundaryForward,
  cursorMoveWordBoundaryBackward,
  selectionExtendUp,
  selectionExtendDown,
  selectionExtendForward,
  selectionExtendBackward,
  selectionExtendLineStart,
  selectionExtendLineEnd,
  selectionExtendPageStart,
  selectionExtendPageEnd,
  selectionExtendWordBoundaryForward,
  selectionExtendWordBoundaryBackward,
  wordDeleteForward,
  wordDeleteBackward,
  outdent,
  transposeCharacters,
  singleLineComment,
  multiLineComment,
  find,
  findToggleMatchCase,
  findToggleRegex,
  replace,
  save,
}

class SqlEditorShortcutBinding {
  const SqlEditorShortcutBinding({
    required this.keyId,
    this.meta = false,
    this.control = false,
    this.alt = false,
    this.shift = false,
  });

  final int keyId;
  final bool meta;
  final bool control;
  final bool alt;
  final bool shift;

  SingleActivator? toSingleActivator() {
    final LogicalKeyboardKey? key = LogicalKeyboardKey.findKeyByKeyId(keyId);
    if (key == null) {
      return null;
    }
    return SingleActivator(
      key,
      meta: meta,
      control: control,
      alt: alt,
      shift: shift,
    );
  }

  static SqlEditorShortcutBinding fromActivator(SingleActivator activator) {
    return SqlEditorShortcutBinding(
      keyId: activator.trigger.keyId,
      meta: activator.meta,
      control: activator.control,
      alt: activator.alt,
      shift: activator.shift,
    );
  }
}

SqlEditorShortcutBinding _b(
  LogicalKeyboardKey key, {
  bool meta = false,
  bool control = false,
  bool alt = false,
  bool shift = false,
}) {
  return SqlEditorShortcutBinding(
    keyId: key.keyId,
    meta: meta,
    control: control,
    alt: alt,
    shift: shift,
  );
}

final Map<SqlEditorShortcut, SqlEditorShortcutBinding> _macBindings = {
  SqlEditorShortcut.selectAll: _b(LogicalKeyboardKey.keyA, meta: true),
  SqlEditorShortcut.cut: _b(LogicalKeyboardKey.keyX, meta: true),
  SqlEditorShortcut.copy: _b(LogicalKeyboardKey.keyC, meta: true),
  SqlEditorShortcut.paste: _b(LogicalKeyboardKey.keyV, meta: true),
  SqlEditorShortcut.undo: _b(LogicalKeyboardKey.keyZ, meta: true),
  SqlEditorShortcut.redo: _b(LogicalKeyboardKey.keyZ, meta: true, shift: true),
  SqlEditorShortcut.lineSelect: _b(LogicalKeyboardKey.keyL, meta: true),
  SqlEditorShortcut.lineDelete: _b(LogicalKeyboardKey.keyD, meta: true),
  SqlEditorShortcut.lineDeleteForward: _b(LogicalKeyboardKey.delete, meta: true),
  SqlEditorShortcut.lineDeleteBackward: _b(LogicalKeyboardKey.backspace, meta: true),
  SqlEditorShortcut.lineMoveUp: _b(LogicalKeyboardKey.arrowUp, alt: true),
  SqlEditorShortcut.lineMoveDown: _b(LogicalKeyboardKey.arrowDown, alt: true),
  SqlEditorShortcut.cursorMoveLineStart: _b(LogicalKeyboardKey.arrowLeft, meta: true),
  SqlEditorShortcut.cursorMoveLineEnd: _b(LogicalKeyboardKey.arrowRight, meta: true),
  SqlEditorShortcut.cursorMovePageStart: _b(LogicalKeyboardKey.arrowUp, meta: true),
  SqlEditorShortcut.cursorMovePageEnd: _b(LogicalKeyboardKey.arrowDown, meta: true),
  SqlEditorShortcut.cursorMoveWordBoundaryForward: _b(LogicalKeyboardKey.arrowRight, alt: true),
  SqlEditorShortcut.cursorMoveWordBoundaryBackward: _b(LogicalKeyboardKey.arrowLeft, alt: true),
  SqlEditorShortcut.selectionExtendUp: _b(LogicalKeyboardKey.arrowUp, shift: true),
  SqlEditorShortcut.selectionExtendDown: _b(LogicalKeyboardKey.arrowDown, shift: true),
  SqlEditorShortcut.selectionExtendForward: _b(LogicalKeyboardKey.arrowRight, shift: true),
  SqlEditorShortcut.selectionExtendBackward: _b(LogicalKeyboardKey.arrowLeft, shift: true),
  SqlEditorShortcut.selectionExtendLineStart: _b(LogicalKeyboardKey.arrowLeft, meta: true, shift: true),
  SqlEditorShortcut.selectionExtendLineEnd: _b(LogicalKeyboardKey.arrowRight, meta: true, shift: true),
  SqlEditorShortcut.selectionExtendPageStart: _b(LogicalKeyboardKey.arrowUp, meta: true, shift: true),
  SqlEditorShortcut.selectionExtendPageEnd: _b(LogicalKeyboardKey.arrowDown, meta: true, shift: true),
  SqlEditorShortcut.selectionExtendWordBoundaryForward: _b(LogicalKeyboardKey.arrowLeft, alt: true, shift: true),
  SqlEditorShortcut.selectionExtendWordBoundaryBackward: _b(LogicalKeyboardKey.arrowRight, alt: true, shift: true),
  SqlEditorShortcut.wordDeleteForward: _b(LogicalKeyboardKey.delete, alt: true),
  SqlEditorShortcut.wordDeleteBackward: _b(LogicalKeyboardKey.backspace, alt: true),
  SqlEditorShortcut.outdent: _b(LogicalKeyboardKey.tab, shift: true),
  SqlEditorShortcut.transposeCharacters: _b(LogicalKeyboardKey.keyT, control: true),
  SqlEditorShortcut.singleLineComment: _b(LogicalKeyboardKey.slash, meta: true),
  SqlEditorShortcut.multiLineComment: _b(LogicalKeyboardKey.slash, meta: true, shift: true),
  SqlEditorShortcut.find: _b(LogicalKeyboardKey.keyF, meta: true),
  SqlEditorShortcut.findToggleMatchCase: _b(LogicalKeyboardKey.keyC, meta: true, alt: true),
  SqlEditorShortcut.findToggleRegex: _b(LogicalKeyboardKey.keyR, meta: true, alt: true),
  SqlEditorShortcut.replace: _b(LogicalKeyboardKey.keyF, meta: true, alt: true),
  SqlEditorShortcut.save: _b(LogicalKeyboardKey.keyS, meta: true),
};

final Map<SqlEditorShortcut, SqlEditorShortcutBinding> _winLinuxBindings = {
  SqlEditorShortcut.selectAll: _b(LogicalKeyboardKey.keyA, control: true),
  SqlEditorShortcut.cut: _b(LogicalKeyboardKey.keyX, control: true),
  SqlEditorShortcut.copy: _b(LogicalKeyboardKey.keyC, control: true),
  SqlEditorShortcut.paste: _b(LogicalKeyboardKey.keyV, control: true),
  SqlEditorShortcut.undo: _b(LogicalKeyboardKey.keyZ, control: true),
  SqlEditorShortcut.redo: _b(LogicalKeyboardKey.keyZ, control: true, shift: true),
  SqlEditorShortcut.lineSelect: _b(LogicalKeyboardKey.keyL, control: true),
  SqlEditorShortcut.lineDelete: _b(LogicalKeyboardKey.keyD, control: true),
  SqlEditorShortcut.lineDeleteForward: _b(LogicalKeyboardKey.delete, control: true),
  SqlEditorShortcut.lineDeleteBackward: _b(LogicalKeyboardKey.backspace, control: true),
  SqlEditorShortcut.lineMoveUp: _b(LogicalKeyboardKey.arrowUp, alt: true),
  SqlEditorShortcut.lineMoveDown: _b(LogicalKeyboardKey.arrowDown, alt: true),
  SqlEditorShortcut.cursorMoveLineStart: _b(LogicalKeyboardKey.arrowLeft, control: true),
  SqlEditorShortcut.cursorMoveLineEnd: _b(LogicalKeyboardKey.arrowRight, control: true),
  SqlEditorShortcut.cursorMovePageStart: _b(LogicalKeyboardKey.arrowUp, control: true),
  SqlEditorShortcut.cursorMovePageEnd: _b(LogicalKeyboardKey.arrowDown, control: true),
  SqlEditorShortcut.cursorMoveWordBoundaryForward: _b(LogicalKeyboardKey.arrowRight, alt: true),
  SqlEditorShortcut.cursorMoveWordBoundaryBackward: _b(LogicalKeyboardKey.arrowLeft, alt: true),
  SqlEditorShortcut.selectionExtendUp: _b(LogicalKeyboardKey.arrowUp, shift: true),
  SqlEditorShortcut.selectionExtendDown: _b(LogicalKeyboardKey.arrowDown, shift: true),
  SqlEditorShortcut.selectionExtendForward: _b(LogicalKeyboardKey.arrowRight, shift: true),
  SqlEditorShortcut.selectionExtendBackward: _b(LogicalKeyboardKey.arrowLeft, shift: true),
  SqlEditorShortcut.selectionExtendLineStart: _b(LogicalKeyboardKey.home, shift: true),
  SqlEditorShortcut.selectionExtendLineEnd: _b(LogicalKeyboardKey.end, shift: true),
  SqlEditorShortcut.selectionExtendPageStart: _b(LogicalKeyboardKey.home, control: true, shift: true),
  SqlEditorShortcut.selectionExtendPageEnd: _b(LogicalKeyboardKey.end, control: true, shift: true),
  SqlEditorShortcut.selectionExtendWordBoundaryForward: _b(LogicalKeyboardKey.arrowLeft, alt: true, shift: true),
  SqlEditorShortcut.selectionExtendWordBoundaryBackward: _b(LogicalKeyboardKey.arrowRight, alt: true, shift: true),
  SqlEditorShortcut.wordDeleteForward: _b(LogicalKeyboardKey.delete, alt: true),
  SqlEditorShortcut.wordDeleteBackward: _b(LogicalKeyboardKey.backspace, alt: true),
  SqlEditorShortcut.outdent: _b(LogicalKeyboardKey.tab, shift: true),
  SqlEditorShortcut.transposeCharacters: _b(LogicalKeyboardKey.keyT, control: true),
  SqlEditorShortcut.singleLineComment: _b(LogicalKeyboardKey.slash, control: true),
  SqlEditorShortcut.multiLineComment: _b(LogicalKeyboardKey.slash, control: true, shift: true),
  SqlEditorShortcut.find: _b(LogicalKeyboardKey.keyF, control: true),
  SqlEditorShortcut.findToggleMatchCase: _b(LogicalKeyboardKey.keyC, control: true, alt: true),
  SqlEditorShortcut.findToggleRegex: _b(LogicalKeyboardKey.keyR, control: true, alt: true),
  SqlEditorShortcut.replace: _b(LogicalKeyboardKey.keyF, control: true, alt: true),
  SqlEditorShortcut.save: _b(LogicalKeyboardKey.keyS, control: true),
};

Map<SqlEditorShortcut, SqlEditorShortcutBinding> _bindingsFor(TargetPlatform platform) {
  return platform == TargetPlatform.macOS ? _macBindings : _winLinuxBindings;
}

SqlEditorShortcutBinding defaultSqlEditorShortcutBinding(
  SqlEditorShortcut shortcut, [
  TargetPlatform? platform,
]) {
  final TargetPlatform target = platform ?? defaultTargetPlatform;
  return _bindingsFor(target)[shortcut] ?? _winLinuxBindings[shortcut]!;
}

List<ShortcutActivator> buildSqlEditorShortcutActivators(
  SqlEditorShortcut shortcut, [
  TargetPlatform? platform,
]) {
  final SingleActivator? activator = defaultSqlEditorShortcutBinding(shortcut, platform).toSingleActivator();
  return activator == null ? const [] : [activator];
}

enum SqlEditorAction {
  selectAll,
  cut,
  copy,
  paste,
  undo,
  redo,
  lineSelect,
  lineDelete,
  lineDeleteForward,
  lineDeleteBackward,
  lineMoveUp,
  lineMoveDown,
  cursorMoveLineStart,
  cursorMoveLineEnd,
  cursorMoveDocumentStart,
  cursorMoveDocumentEnd,
  cursorMoveWordForward,
  cursorMoveWordBackward,
  cursorMoveUp,
  cursorMoveDown,
  cursorMoveLeft,
  cursorMoveRight,
  extendSelectionUp,
  extendSelectionDown,
  extendSelectionLeft,
  extendSelectionRight,
  extendSelectionLineStart,
  extendSelectionLineEnd,
  extendSelectionDocumentStart,
  extendSelectionDocumentEnd,
  extendSelectionWordForward,
  extendSelectionWordBackward,
  wordDeleteForward,
  wordDeleteBackward,
  indent,
  outdent,
  newLine,
  transposeCharacters,
  deleteBackward,
  deleteForward,
  save,
  cancelSelection,
  noop,
}

class SqlEditorActionIntent extends Intent {
  const SqlEditorActionIntent(this.action);

  final SqlEditorAction action;
}

const Map<SqlEditorShortcut, SqlEditorAction> sqlEditorShortcutActions = {
  SqlEditorShortcut.selectAll: SqlEditorAction.selectAll,
  SqlEditorShortcut.cut: SqlEditorAction.cut,
  SqlEditorShortcut.copy: SqlEditorAction.copy,
  SqlEditorShortcut.paste: SqlEditorAction.paste,
  SqlEditorShortcut.undo: SqlEditorAction.undo,
  SqlEditorShortcut.redo: SqlEditorAction.redo,
  SqlEditorShortcut.lineSelect: SqlEditorAction.lineSelect,
  SqlEditorShortcut.lineDelete: SqlEditorAction.lineDelete,
  SqlEditorShortcut.lineDeleteForward: SqlEditorAction.lineDeleteForward,
  SqlEditorShortcut.lineDeleteBackward: SqlEditorAction.lineDeleteBackward,
  SqlEditorShortcut.lineMoveUp: SqlEditorAction.lineMoveUp,
  SqlEditorShortcut.lineMoveDown: SqlEditorAction.lineMoveDown,
  SqlEditorShortcut.cursorMoveLineStart: SqlEditorAction.cursorMoveLineStart,
  SqlEditorShortcut.cursorMoveLineEnd: SqlEditorAction.cursorMoveLineEnd,
  SqlEditorShortcut.cursorMovePageStart: SqlEditorAction.cursorMoveDocumentStart,
  SqlEditorShortcut.cursorMovePageEnd: SqlEditorAction.cursorMoveDocumentEnd,
  SqlEditorShortcut.cursorMoveWordBoundaryForward: SqlEditorAction.cursorMoveWordForward,
  SqlEditorShortcut.cursorMoveWordBoundaryBackward: SqlEditorAction.cursorMoveWordBackward,
  SqlEditorShortcut.selectionExtendUp: SqlEditorAction.extendSelectionUp,
  SqlEditorShortcut.selectionExtendDown: SqlEditorAction.extendSelectionDown,
  SqlEditorShortcut.selectionExtendForward: SqlEditorAction.extendSelectionRight,
  SqlEditorShortcut.selectionExtendBackward: SqlEditorAction.extendSelectionLeft,
  SqlEditorShortcut.selectionExtendLineStart: SqlEditorAction.extendSelectionLineStart,
  SqlEditorShortcut.selectionExtendLineEnd: SqlEditorAction.extendSelectionLineEnd,
  SqlEditorShortcut.selectionExtendPageStart: SqlEditorAction.extendSelectionDocumentStart,
  SqlEditorShortcut.selectionExtendPageEnd: SqlEditorAction.extendSelectionDocumentEnd,
  SqlEditorShortcut.selectionExtendWordBoundaryForward: SqlEditorAction.extendSelectionWordForward,
  SqlEditorShortcut.selectionExtendWordBoundaryBackward: SqlEditorAction.extendSelectionWordBackward,
  SqlEditorShortcut.wordDeleteForward: SqlEditorAction.wordDeleteForward,
  SqlEditorShortcut.wordDeleteBackward: SqlEditorAction.wordDeleteBackward,
  SqlEditorShortcut.outdent: SqlEditorAction.outdent,
  SqlEditorShortcut.transposeCharacters: SqlEditorAction.transposeCharacters,
  SqlEditorShortcut.singleLineComment: SqlEditorAction.noop,
  SqlEditorShortcut.multiLineComment: SqlEditorAction.noop,
  SqlEditorShortcut.find: SqlEditorAction.noop,
  SqlEditorShortcut.findToggleMatchCase: SqlEditorAction.noop,
  SqlEditorShortcut.findToggleRegex: SqlEditorAction.noop,
  SqlEditorShortcut.replace: SqlEditorAction.noop,
  SqlEditorShortcut.save: SqlEditorAction.save,
};

Map<ShortcutActivator, Intent> buildSqlEditorShortcuts({
  required TargetPlatform platform,
  Map<SqlEditorShortcut, SqlEditorShortcutBinding> overrides = const {},
}) {
  final Map<ShortcutActivator, Intent> shortcuts = {};
  for (final SqlEditorShortcut shortcut in SqlEditorShortcut.values) {
    final SqlEditorAction action = sqlEditorShortcutActions[shortcut]!;
    final SqlEditorShortcutBinding binding = overrides[shortcut] ?? defaultSqlEditorShortcutBinding(shortcut, platform);
    final SingleActivator? activator = binding.toSingleActivator();
    if (activator != null) {
      shortcuts[activator] = SqlEditorActionIntent(action);
    }
  }
  // Single-key bindings not represented in KeyboardShortcut.
  shortcuts[const SingleActivator(LogicalKeyboardKey.arrowUp)] = const SqlEditorActionIntent(SqlEditorAction.cursorMoveUp);
  shortcuts[const SingleActivator(LogicalKeyboardKey.arrowDown)] =
      const SqlEditorActionIntent(SqlEditorAction.cursorMoveDown);
  shortcuts[const SingleActivator(LogicalKeyboardKey.arrowLeft)] =
      const SqlEditorActionIntent(SqlEditorAction.cursorMoveLeft);
  shortcuts[const SingleActivator(LogicalKeyboardKey.arrowRight)] =
      const SqlEditorActionIntent(SqlEditorAction.cursorMoveRight);
  shortcuts[const SingleActivator(LogicalKeyboardKey.home)] =
      const SqlEditorActionIntent(SqlEditorAction.cursorMoveLineStart);
  shortcuts[const SingleActivator(LogicalKeyboardKey.end)] =
      const SqlEditorActionIntent(SqlEditorAction.cursorMoveLineEnd);
  shortcuts[const SingleActivator(LogicalKeyboardKey.home, shift: true)] =
      const SqlEditorActionIntent(SqlEditorAction.extendSelectionLineStart);
  shortcuts[const SingleActivator(LogicalKeyboardKey.end, shift: true)] =
      const SqlEditorActionIntent(SqlEditorAction.extendSelectionLineEnd);
  shortcuts[const SingleActivator(LogicalKeyboardKey.tab)] =
      const SqlEditorActionIntent(SqlEditorAction.indent);
  shortcuts[const SingleActivator(LogicalKeyboardKey.enter)] =
      const SqlEditorActionIntent(SqlEditorAction.newLine);
  shortcuts[const SingleActivator(LogicalKeyboardKey.enter, shift: true)] =
      const SqlEditorActionIntent(SqlEditorAction.newLine);
  shortcuts[const SingleActivator(LogicalKeyboardKey.enter, meta: true)] =
      const SqlEditorActionIntent(SqlEditorAction.newLine);
  shortcuts[const SingleActivator(LogicalKeyboardKey.enter, control: true)] =
      const SqlEditorActionIntent(SqlEditorAction.newLine);
  shortcuts[const SingleActivator(LogicalKeyboardKey.backspace)] =
      const SqlEditorActionIntent(SqlEditorAction.deleteBackward);
  shortcuts[const SingleActivator(LogicalKeyboardKey.backspace, shift: true)] =
      const SqlEditorActionIntent(SqlEditorAction.deleteBackward);
  shortcuts[const SingleActivator(LogicalKeyboardKey.delete)] =
      const SqlEditorActionIntent(SqlEditorAction.deleteForward);
  shortcuts[const SingleActivator(LogicalKeyboardKey.delete, shift: true)] =
      const SqlEditorActionIntent(SqlEditorAction.deleteForward);
  shortcuts[const SingleActivator(LogicalKeyboardKey.escape)] =
      const SqlEditorActionIntent(SqlEditorAction.cancelSelection);
  if (platform == TargetPlatform.macOS) {
    shortcuts[const SingleActivator(LogicalKeyboardKey.home, meta: true)] =
        const SqlEditorActionIntent(SqlEditorAction.cursorMoveDocumentStart);
    shortcuts[const SingleActivator(LogicalKeyboardKey.end, meta: true)] =
        const SqlEditorActionIntent(SqlEditorAction.cursorMoveDocumentEnd);
    shortcuts[const SingleActivator(LogicalKeyboardKey.home, meta: true, shift: true)] =
        const SqlEditorActionIntent(SqlEditorAction.extendSelectionDocumentStart);
    shortcuts[const SingleActivator(LogicalKeyboardKey.end, meta: true, shift: true)] =
        const SqlEditorActionIntent(SqlEditorAction.extendSelectionDocumentEnd);
    shortcuts[const SingleActivator(LogicalKeyboardKey.delete, alt: true, shift: true)] =
        const SqlEditorActionIntent(SqlEditorAction.wordDeleteForward);
    shortcuts[const SingleActivator(LogicalKeyboardKey.delete, meta: true, shift: true)] =
        const SqlEditorActionIntent(SqlEditorAction.wordDeleteForward);
    shortcuts[const SingleActivator(LogicalKeyboardKey.backspace, alt: true, shift: true)] =
        const SqlEditorActionIntent(SqlEditorAction.wordDeleteBackward);
    shortcuts[const SingleActivator(LogicalKeyboardKey.backspace, meta: true, shift: true)] =
        const SqlEditorActionIntent(SqlEditorAction.wordDeleteBackward);
  } else {
    shortcuts[const SingleActivator(LogicalKeyboardKey.home, control: true)] =
        const SqlEditorActionIntent(SqlEditorAction.cursorMoveDocumentStart);
    shortcuts[const SingleActivator(LogicalKeyboardKey.end, control: true)] =
        const SqlEditorActionIntent(SqlEditorAction.cursorMoveDocumentEnd);
    shortcuts[const SingleActivator(LogicalKeyboardKey.home, control: true, shift: true)] =
        const SqlEditorActionIntent(SqlEditorAction.extendSelectionDocumentStart);
    shortcuts[const SingleActivator(LogicalKeyboardKey.end, control: true, shift: true)] =
        const SqlEditorActionIntent(SqlEditorAction.extendSelectionDocumentEnd);
    shortcuts[const SingleActivator(LogicalKeyboardKey.delete, control: true)] =
        const SqlEditorActionIntent(SqlEditorAction.wordDeleteForward);
    shortcuts[const SingleActivator(LogicalKeyboardKey.delete, alt: true, shift: true)] =
        const SqlEditorActionIntent(SqlEditorAction.wordDeleteForward);
    shortcuts[const SingleActivator(LogicalKeyboardKey.backspace, control: true)] =
        const SqlEditorActionIntent(SqlEditorAction.wordDeleteBackward);
    shortcuts[const SingleActivator(LogicalKeyboardKey.backspace, alt: true, shift: true)] =
        const SqlEditorActionIntent(SqlEditorAction.wordDeleteBackward);
  }
  return shortcuts;
}
