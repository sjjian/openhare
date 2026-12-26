import 'package:flutter/services.dart';

import 'editing_ops.dart';
import 'highlight.dart';
import 'types.dart';

class SqlEditorController extends SqlHighlightTextEditingController {
  SqlEditorController({
    super.text,
    required super.dialectType,
  }) {
    _history.reset(super.value);
  }

  final _SqlUndoHistory _history = _SqlUndoHistory();
  bool _suspendHistory = false;
  int _batchDepth = 0;
  TextEditingValue? _batchOldValue;

  bool get canUndo => _history.canUndo;
  bool get canRedo => _history.canRedo;

  @override
  set value(TextEditingValue newValue) {
    final TextEditingValue oldValue = super.value;
    if (_suspendHistory) {
      super.value = newValue;
      return;
    }
    if (_batchDepth > 0) {
      super.value = newValue;
      return;
    }
    super.value = newValue;
    if (oldValue.text != newValue.text) {
      _history.push(oldValue, newValue);
    } else {
      _history.updateCurrentSelection(newValue);
    }
  }

  void setInitialText(String text) {
    _suspendHistory = true;
    super.value = TextEditingValue(
      text: text,
      selection: const TextSelection.collapsed(offset: 0),
    );
    _suspendHistory = false;
    _history.reset(super.value);
  }

  void runRevocableOp(VoidCallback op) {
    if (_batchDepth == 0) {
      _batchOldValue = super.value;
    }
    _batchDepth++;
    try {
      op();
    } finally {
      _batchDepth--;
      if (_batchDepth == 0) {
        final TextEditingValue? oldValue = _batchOldValue;
        _batchOldValue = null;
        if (oldValue != null && oldValue.text != super.value.text) {
          _history.push(oldValue, super.value);
        } else if (oldValue != null && oldValue.selection != super.value.selection) {
          _history.updateCurrentSelection(super.value);
        }
      }
    }
  }

  void undo() {
    final TextEditingValue? target = _history.undo();
    if (target == null) {
      return;
    }
    _suspendHistory = true;
    super.value = target.copyWith(composing: TextRange.empty);
    _suspendHistory = false;
  }

  void redo() {
    final TextEditingValue? target = _history.redo();
    if (target == null) {
      return;
    }
    _suspendHistory = true;
    super.value = target.copyWith(composing: TextRange.empty);
    _suspendHistory = false;
  }

  void selectAllText() {
    value = SqlEditorEditingOps.selectAll(value);
  }

  void cancelSelection() {
    value = SqlEditorEditingOps.cancelSelection(value);
  }

  void selectCurrentLines() {
    value = SqlEditorEditingOps.selectLines(value);
  }

  void deleteSelectedLines() {
    _runEditing((v) => SqlEditorEditingOps.deleteSelectionLines(v));
  }

  void deleteLineForward() {
    _runEditing((v) => SqlEditorEditingOps.deleteLineForward(v));
  }

  void deleteLineBackward() {
    _runEditing((v) => SqlEditorEditingOps.deleteLineBackward(v));
  }

  void moveSelectedLinesUp() {
    _runEditing((v) => SqlEditorEditingOps.moveLinesUp(v));
  }

  void moveSelectedLinesDown() {
    _runEditing((v) => SqlEditorEditingOps.moveLinesDown(v));
  }

  void applyIndent() {
    _runEditing((v) => SqlEditorEditingOps.applyIndent(v));
  }

  void applyOutdent() {
    _runEditing((v) => SqlEditorEditingOps.applyOutdent(v));
  }

  void applyNewLine() {
    _runEditing((v) => SqlEditorEditingOps.applyNewLine(v));
  }

  void transposeCharacters() {
    _runEditing((v) => SqlEditorEditingOps.transposeCharacters(v));
  }

  void moveCursorDirection(SqlMoveDirection direction) {
    value = SqlEditorEditingOps.moveCursor(value, direction);
  }

  void extendSelectionDirection(SqlMoveDirection direction) {
    value = SqlEditorEditingOps.extendSelection(value, direction);
  }

  void moveCursorToLineStart() {
    value = SqlEditorEditingOps.moveCursorToLineEdge(value, forward: false);
  }

  void moveCursorToLineEnd() {
    value = SqlEditorEditingOps.moveCursorToLineEdge(value, forward: true);
  }

  void moveCursorToDocumentStart() {
    value = SqlEditorEditingOps.moveCursorToDocumentEdge(value, forward: false);
  }

  void moveCursorToDocumentEnd() {
    value = SqlEditorEditingOps.moveCursorToDocumentEdge(value, forward: true);
  }

  void moveCursorToWordBoundaryForward() {
    value = SqlEditorEditingOps.moveCursorToWordBoundary(value, forward: true);
  }

  void moveCursorToWordBoundaryBackward() {
    value = SqlEditorEditingOps.moveCursorToWordBoundary(value, forward: false);
  }

  void extendSelectionToLineStart() {
    value = SqlEditorEditingOps.extendSelectionToLineEdge(value, forward: false);
  }

  void extendSelectionToLineEnd() {
    value = SqlEditorEditingOps.extendSelectionToLineEdge(value, forward: true);
  }

  void extendSelectionToDocumentStart() {
    value = SqlEditorEditingOps.extendSelectionToDocumentEdge(value, forward: false);
  }

  void extendSelectionToDocumentEnd() {
    value = SqlEditorEditingOps.extendSelectionToDocumentEdge(value, forward: true);
  }

  void extendSelectionToWordBoundaryForward() {
    value = SqlEditorEditingOps.extendSelectionToWordBoundary(value, forward: false);
  }

  void extendSelectionToWordBoundaryBackward() {
    value = SqlEditorEditingOps.extendSelectionToWordBoundary(value, forward: true);
  }

  void deleteWordBackward() {
    _runEditing((v) => SqlEditorEditingOps.deleteWord(v, forward: false));
  }

  void deleteWordForward() {
    _runEditing((v) => SqlEditorEditingOps.deleteWord(v, forward: true));
  }

  void deleteBackward() {
    _runEditing((v) => SqlEditorEditingOps.deleteBackward(v));
  }

  void deleteForward() {
    _runEditing((v) => SqlEditorEditingOps.deleteForward(v));
  }

  Future<void> copySelectionOrLine() async {
    await Clipboard.setData(ClipboardData(text: SqlEditorEditingOps.copyText(value)));
  }

  Future<void> cutSelectionOrLine() async {
    final String text = SqlEditorEditingOps.copyText(value);
    await Clipboard.setData(ClipboardData(text: text));
    _runEditing((v) => SqlEditorEditingOps.cut(v));
  }

  Future<void> pasteText() async {
    final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    final String? text = data?.text;
    if (text == null || text.isEmpty) {
      return;
    }
    _runEditing((v) => SqlEditorEditingOps.paste(v, text));
  }

  void _runEditing(TextEditingValue Function(TextEditingValue) op) {
    final TextEditingValue next = op(value);
    if (next == value) {
      return;
    }
    runRevocableOp(() {
      super.value = next;
    });
  }
}

class _SqlUndoHistory {
  final List<TextEditingValue> _entries = [];
  int _index = -1;

  bool get canUndo => _index > 0;
  bool get canRedo => _index >= 0 && _index < _entries.length - 1;

  void reset(TextEditingValue value) {
    _entries
      ..clear()
      ..add(value);
    _index = 0;
  }

  void push(TextEditingValue oldValue, TextEditingValue newValue) {
    if (_entries.isEmpty) {
      _entries.add(oldValue);
      _index = 0;
    } else if (_entries[_index] != oldValue) {
      _entries[_index] = oldValue;
    }
    if (_index < _entries.length - 1) {
      _entries.removeRange(_index + 1, _entries.length);
    }
    _entries.add(newValue);
    _index = _entries.length - 1;
  }

  void updateCurrentSelection(TextEditingValue value) {
    if (_index >= 0 && _index < _entries.length) {
      _entries[_index] = _entries[_index].copyWith(selection: value.selection);
    }
  }

  TextEditingValue? undo() {
    if (!canUndo) {
      return null;
    }
    _index--;
    return _entries[_index];
  }

  TextEditingValue? redo() {
    if (!canRedo) {
      return null;
    }
    _index++;
    return _entries[_index];
  }
}
