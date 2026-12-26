import 'dart:math';

import 'package:flutter/widgets.dart';

import 'types.dart';

const int _kUnitCodeWhitespace = 0x20;
const List<String> _kClosures = ['{}', '[]', '()'];
const List<String> _kClosureAndQuotes = ['{}', '[]', '()', "''", '""', '``'];
const int kSqlEditorIndentSize = 2;

class SqlEditorLine {
  const SqlEditorLine({
    required this.index,
    required this.start,
    required this.contentEnd,
    required this.end,
  });

  final int index;
  final int start;
  final int contentEnd;
  final int end;
}

class SqlEditorLines {
  SqlEditorLines._(this.text, this.lines);

  factory SqlEditorLines.parse(String text) {
    final List<String> parts = text.split('\n');
    final List<SqlEditorLine> lines = [];
    int offset = 0;
    for (int i = 0; i < parts.length; i++) {
      final int start = offset;
      final int contentEnd = start + parts[i].length;
      final int end = i < parts.length - 1 ? contentEnd + 1 : contentEnd;
      lines.add(
        SqlEditorLine(
          index: i,
          start: start,
          contentEnd: contentEnd,
          end: end,
        ),
      );
      offset = end;
    }
    return SqlEditorLines._(text, lines);
  }

  final String text;
  final List<SqlEditorLine> lines;

  int lineIndexAtOffset(int offset) {
    final int clamped = offset.clamp(0, text.length);
    for (int i = lines.length - 1; i >= 0; i--) {
      if (clamped >= lines[i].start) {
        return i;
      }
    }
    return 0;
  }

  SqlEditorLine lineAtOffset(int offset) => lines[lineIndexAtOffset(offset)];

  String lineText(int index) => text.substring(lines[index].start, lines[index].contentEnd);

  int offsetInLine(int lineIndex, int column) {
    final SqlEditorLine line = lines[lineIndex];
    return line.start + column.clamp(0, line.contentEnd - line.start);
  }

  String replaceRange(int start, int end, String replacement) {
    return text.replaceRange(start.clamp(0, text.length), end.clamp(0, text.length), replacement);
  }

  List<String> get texts => [for (final SqlEditorLine line in lines) lineText(line.index)];
}

TextEditingValue _withSelection(String text, TextSelection selection) {
  return TextEditingValue(
    text: text,
    selection: selection,
    composing: TextRange.empty,
  );
}

String _indentString() => ' ' * kSqlEditorIndentSize;

int _prefixWhitespaceCount(String text) {
  int index = 0;
  for (; index < text.length; index++) {
    if (text.codeUnitAt(index) != _kUnitCodeWhitespace) {
      break;
    }
  }
  return index;
}

bool _isAlphanumeric(int codeUnit) {
  return (codeUnit <= 57 && codeUnit >= 48) ||
      (codeUnit <= 90 && codeUnit >= 65) ||
      (codeUnit <= 122 && codeUnit >= 97);
}

bool _isWrappedByClosureSymbol(String text, int offset) {
  if (text.isEmpty || offset <= 0 || offset >= text.length) {
    return false;
  }
  return _kClosureAndQuotes.contains(text.substring(offset - 1, offset + 1));
}

bool _isMultipleIndent(String text) {
  return text.isNotEmpty &&
      text.length % kSqlEditorIndentSize == 0 &&
      _prefixWhitespaceCount(text) == text.length;
}

String _skipLastGrapheme(String text) => text.characters.skipLast(1).string;

String _skipFirstGrapheme(String text) => text.characters.skip(1).string;

class SqlEditorEditingOps {
  const SqlEditorEditingOps._();

  static TextEditingValue selectAll(TextEditingValue value) {
    return value.copyWith(
      selection: TextSelection(
        baseOffset: 0,
        extentOffset: value.text.length,
      ),
      composing: TextRange.empty,
    );
  }

  static TextEditingValue cancelSelection(TextEditingValue value) {
    if (value.selection.isCollapsed) {
      return value;
    }
    return value.copyWith(
      selection: TextSelection.collapsed(
        offset: value.selection.extentOffset.clamp(0, value.text.length),
        affinity: value.selection.affinity,
      ),
      composing: TextRange.empty,
    );
  }

  static TextEditingValue selectLines(TextEditingValue value) {
    final SqlEditorLines lines = SqlEditorLines.parse(value.text);
    final int baseLine = lines.lineIndexAtOffset(value.selection.baseOffset);
    final int extentLine = lines.lineIndexAtOffset(value.selection.extentOffset);
    final int startLine = min(baseLine, extentLine);
    final int endLine = max(baseLine, extentLine);
    final int start = lines.lines[startLine].start;
    final int end = lines.lines[endLine].contentEnd;
    final TextSelection selection;
    if (baseLine > extentLine) {
      selection = TextSelection(baseOffset: end, extentOffset: start);
    } else {
      selection = TextSelection(baseOffset: start, extentOffset: end);
    }
    return value.copyWith(selection: selection, composing: TextRange.empty);
  }

  static TextEditingValue selectLine(TextEditingValue value) {
    final SqlEditorLines lines = SqlEditorLines.parse(value.text);
    final int lineIndex = lines.lineIndexAtOffset(value.selection.extentOffset);
    final SqlEditorLine line = lines.lines[lineIndex];
    return value.copyWith(
      selection: TextSelection(baseOffset: line.start, extentOffset: line.contentEnd),
      composing: TextRange.empty,
    );
  }

  static TextEditingValue replaceSelection(TextEditingValue value, String replacement) {
    final int start = min(value.selection.start, value.selection.end).clamp(0, value.text.length);
    final int end = max(value.selection.start, value.selection.end).clamp(0, value.text.length);
    final String newText = value.text.replaceRange(start, end, replacement);
    return _withSelection(
      newText,
      TextSelection.collapsed(offset: start + replacement.length, affinity: value.selection.affinity),
    );
  }

  static TextEditingValue deleteSelection(TextEditingValue value) {
    if (value.selection.isCollapsed) {
      return value;
    }
    return replaceSelection(value, '');
  }

  static TextEditingValue moveCursor(TextEditingValue value, SqlMoveDirection direction) {
    return _move(value, direction, extend: false);
  }

  static TextEditingValue extendSelection(TextEditingValue value, SqlMoveDirection direction) {
    return _move(value, direction, extend: true);
  }

  static TextEditingValue _move(
    TextEditingValue value,
    SqlMoveDirection direction, {
    required bool extend,
  }) {
    final String text = value.text;
    final TextSelection selection = value.selection;
    final int extent = selection.extentOffset.clamp(0, text.length);
    int newExtent = extent;
    switch (direction) {
      case SqlMoveDirection.left:
        if (!extend && !selection.isCollapsed) {
          newExtent = selection.start;
        } else if (extent > 0) {
          newExtent = extent - text.substring(0, extent).characters.takeLast(1).first.length;
        }
        break;
      case SqlMoveDirection.right:
        if (!extend && !selection.isCollapsed) {
          newExtent = selection.end;
        } else if (extent < text.length) {
          newExtent = extent + text.substring(extent).characters.first.length;
        }
        break;
      case SqlMoveDirection.up:
        final SqlEditorLines lines = SqlEditorLines.parse(text);
        final int pos = extend ? extent : (selection.isCollapsed ? extent : selection.start);
        final int lineIndex = lines.lineIndexAtOffset(pos);
        if (lineIndex == 0) {
          newExtent = lines.lines.first.start;
        } else {
          final int column = pos - lines.lines[lineIndex].start;
          newExtent = lines.offsetInLine(lineIndex - 1, column);
        }
        break;
      case SqlMoveDirection.down:
        final SqlEditorLines lines = SqlEditorLines.parse(text);
        final int pos = extend ? extent : (selection.isCollapsed ? extent : selection.end);
        final int lineIndex = lines.lineIndexAtOffset(pos);
        if (lineIndex == lines.lines.length - 1) {
          newExtent = lines.lines.last.contentEnd;
        } else {
          final int column = pos - lines.lines[lineIndex].start;
          newExtent = lines.offsetInLine(lineIndex + 1, column);
        }
        break;
    }

    final TextSelection newSelection;
    if (extend) {
      newSelection = TextSelection(
        baseOffset: selection.baseOffset,
        extentOffset: newExtent.clamp(0, text.length),
        affinity: selection.affinity,
      );
    } else {
      newSelection = TextSelection.collapsed(offset: newExtent.clamp(0, text.length));
    }
    return value.copyWith(selection: newSelection, composing: TextRange.empty);
  }

  static TextEditingValue moveCursorToLineEdge(TextEditingValue value, {required bool forward}) {
    final SqlEditorLines lines = SqlEditorLines.parse(value.text);
    final int offset = value.selection.extentOffset.clamp(0, value.text.length);
    final SqlEditorLine line = lines.lineAtOffset(offset);
    final int target;
    if (forward) {
      target = line.contentEnd;
    } else {
      final String current = lines.lineText(line.index);
      final int prefix = _prefixWhitespaceCount(current);
      final int column = offset - line.start;
      if (column == 0) {
        target = line.start + prefix;
      } else if (column == prefix) {
        target = line.start;
      } else {
        target = line.start + prefix;
      }
    }
    return _moveSelectionTo(value, target);
  }

  static TextEditingValue extendSelectionToLineEdge(TextEditingValue value, {required bool forward}) {
    final SqlEditorLines lines = SqlEditorLines.parse(value.text);
    final int offset = value.selection.extentOffset.clamp(0, value.text.length);
    final SqlEditorLine line = lines.lineAtOffset(offset);
    final int target = forward ? line.contentEnd : line.start;
    return _extendSelectionTo(value, target);
  }

  static TextEditingValue moveCursorToDocumentEdge(TextEditingValue value, {required bool forward}) {
    return _moveSelectionTo(value, forward ? value.text.length : 0);
  }

  static TextEditingValue extendSelectionToDocumentEdge(TextEditingValue value, {required bool forward}) {
    return _extendSelectionTo(value, forward ? value.text.length : 0);
  }

  static TextEditingValue _moveSelectionTo(TextEditingValue value, int target) {
    return value.copyWith(
      selection: TextSelection.collapsed(offset: target.clamp(0, value.text.length)),
      composing: TextRange.empty,
    );
  }

  static TextEditingValue _extendSelectionTo(TextEditingValue value, int target) {
    return value.copyWith(
      selection: TextSelection(
        baseOffset: value.selection.baseOffset,
        extentOffset: target.clamp(0, value.text.length),
        affinity: value.selection.affinity,
      ),
      composing: TextRange.empty,
    );
  }

  static TextEditingValue moveCursorToWordBoundary(TextEditingValue value, {required bool forward}) {
    return _wordBoundary(value, forward: forward, extend: false);
  }

  static TextEditingValue extendSelectionToWordBoundary(TextEditingValue value, {required bool forward}) {
    return _wordBoundary(value, forward: forward, extend: true);
  }

  static TextEditingValue _wordBoundary(
    TextEditingValue value, {
    required bool forward,
    required bool extend,
  }) {
    final String text = value.text;
    final SqlEditorLines lines = SqlEditorLines.parse(text);
    final int extent = value.selection.extentOffset.clamp(0, text.length);
    int lineIndex = lines.lineIndexAtOffset(extent);
    int column = extent - lines.lines[lineIndex].start;

    if (forward) {
      if (column == lines.lineText(lineIndex).length) {
        if (lineIndex >= lines.lines.length - 1) {
          return _applyExtent(value, value.selection.end, extend);
        }
        lineIndex++;
        column = 0;
        if (lines.lineText(lineIndex).isEmpty) {
          return _applyExtent(value, lines.lines[lineIndex].start, extend);
        }
      }
      final String current = lines.lineText(lineIndex);
      int offset = column;
      while (offset < current.length && current.codeUnitAt(offset) == _kUnitCodeWhitespace) {
        offset++;
      }
      if (offset >= current.length) {
        return _applyExtent(value, lines.offsetInLine(lineIndex, offset), extend);
      }
      bool beforeAlnum = _isAlphanumeric(current.codeUnitAt(offset));
      int i = offset + 1;
      while (i < current.length) {
        final bool alnum = _isAlphanumeric(current.codeUnitAt(i));
        if (alnum != beforeAlnum) {
          break;
        }
        beforeAlnum = alnum;
        i++;
      }
      return _applyExtent(value, lines.offsetInLine(lineIndex, i), extend);
    } else {
      if (column == 0) {
        if (lineIndex == 0) {
          return _applyExtent(value, 0, extend);
        }
        lineIndex--;
        column = lines.lineText(lineIndex).length;
        if (lines.lineText(lineIndex).isEmpty) {
          return _applyExtent(value, lines.lines[lineIndex].start, extend);
        }
      }
      final String current = lines.lineText(lineIndex);
      if (current.isEmpty) {
        return _applyExtent(value, lines.lines[lineIndex].start, extend);
      }
      int offset = column - 1;
      while (offset > 0 && current.codeUnitAt(offset) == _kUnitCodeWhitespace) {
        offset--;
      }
      bool beforeAlnum = _isAlphanumeric(current.codeUnitAt(offset));
      int i = offset - 1;
      while (i > 0) {
        final bool alnum = _isAlphanumeric(current.codeUnitAt(i));
        if (alnum != beforeAlnum) {
          break;
        }
        beforeAlnum = alnum;
        i--;
      }
      if (i <= 0) {
        i = 0;
      } else {
        i++;
      }
      return _applyExtent(value, lines.offsetInLine(lineIndex, i), extend);
    }
  }

  static TextEditingValue _applyExtent(TextEditingValue value, int offset, bool extend) {
    if (extend) {
      return _extendSelectionTo(value, offset);
    }
    return _moveSelectionTo(value, offset);
  }

  static TextEditingValue deleteBackward(TextEditingValue value) {
    if (!value.selection.isCollapsed) {
      return deleteSelection(value);
    }
    final String text = value.text;
    final int offset = value.selection.extentOffset.clamp(0, text.length);
    if (offset == 0) {
      return value;
    }
    final SqlEditorLines lines = SqlEditorLines.parse(text);
    final SqlEditorLine line = lines.lineAtOffset(offset);
    if (offset == line.start && line.index > 0) {
      return _withSelection(
        text.replaceRange(offset - 1, offset, ''),
        TextSelection.collapsed(offset: offset - 1),
      );
    }
    if (_isWrappedByClosureSymbol(text, offset)) {
      return _withSelection(
        text.replaceRange(offset - 1, offset + 1, ''),
        TextSelection.collapsed(offset: offset - 1),
      );
    }
    final String before = text.substring(line.start, offset);
    if (_isMultipleIndent(before)) {
      final String newText = text.replaceRange(offset - kSqlEditorIndentSize, offset, '');
      return _withSelection(newText, TextSelection.collapsed(offset: offset - kSqlEditorIndentSize));
    }
    final String skipped = _skipLastGrapheme(before);
    final String newText = text.replaceRange(line.start, offset, skipped);
    return _withSelection(newText, TextSelection.collapsed(offset: line.start + skipped.length));
  }

  static TextEditingValue deleteForward(TextEditingValue value) {
    if (!value.selection.isCollapsed) {
      return deleteSelection(value);
    }
    final String text = value.text;
    final int offset = value.selection.extentOffset.clamp(0, text.length);
    if (offset >= text.length) {
      return value;
    }
    final SqlEditorLines lines = SqlEditorLines.parse(text);
    final SqlEditorLine line = lines.lineAtOffset(offset);
    if (offset == line.contentEnd && line.index < lines.lines.length - 1) {
      return _withSelection(
        text.replaceRange(offset, offset + 1, ''),
        TextSelection.collapsed(offset: offset),
      );
    }
    if (offset >= line.contentEnd) {
      return value;
    }
    final String after = text.substring(offset, line.contentEnd);
    final int prefixWhitespace = _prefixWhitespaceCount(after);
    if (prefixWhitespace > 0 && prefixWhitespace % kSqlEditorIndentSize == 0) {
      return _withSelection(
        text.replaceRange(offset, offset + kSqlEditorIndentSize, ''),
        TextSelection.collapsed(offset: offset),
      );
    }
    final String skipped = _skipFirstGrapheme(after);
    final String newText = text.replaceRange(offset, line.contentEnd, skipped);
    return _withSelection(newText, TextSelection.collapsed(offset: offset));
  }

  static TextEditingValue deleteSelectionLines(TextEditingValue value, {bool keepExtentOffset = true}) {
    if (value.text.isEmpty) {
      return value;
    }
    final SqlEditorLines lines = SqlEditorLines.parse(value.text);
    final int baseLine = lines.lineIndexAtOffset(value.selection.start);
    final int extentLine = lines.lineIndexAtOffset(value.selection.end);
    final int startLine = min(baseLine, extentLine);
    final int endLine = max(baseLine, extentLine);
    final List<String> parts = [for (final SqlEditorLine line in lines.lines) lines.lineText(line.index)];
    final int oldExtentColumn = value.selection.extentOffset - lines.lines[lines.lineIndexAtOffset(value.selection.extentOffset)].start;
    parts.removeRange(startLine, endLine + 1);
    if (parts.isEmpty) {
      parts.add('');
    }
    final String newText = parts.join('\n');
    final SqlEditorLines newLines = SqlEditorLines.parse(newText);
    final int newLineIndex = min(startLine, newLines.lines.length - 1);
    final int column = keepExtentOffset
        ? min(newLines.lineText(newLineIndex).length, oldExtentColumn)
        : 0;
    return _withSelection(
      newText,
      TextSelection.collapsed(offset: newLines.lines[newLineIndex].start + column),
    );
  }

  static TextEditingValue deleteLineForward(TextEditingValue value) {
    if (!value.selection.isCollapsed) {
      return deleteForward(value);
    }
    final SqlEditorLines lines = SqlEditorLines.parse(value.text);
    final int offset = value.selection.extentOffset.clamp(0, value.text.length);
    final SqlEditorLine line = lines.lineAtOffset(offset);
    if (offset >= line.contentEnd) {
      return deleteForward(value);
    }
    return _withSelection(
      value.text.replaceRange(offset, line.contentEnd, ''),
      TextSelection.collapsed(offset: offset),
    );
  }

  static TextEditingValue deleteLineBackward(TextEditingValue value) {
    if (!value.selection.isCollapsed) {
      return deleteBackward(value);
    }
    final SqlEditorLines lines = SqlEditorLines.parse(value.text);
    final int offset = value.selection.extentOffset.clamp(0, value.text.length);
    final SqlEditorLine line = lines.lineAtOffset(offset);
    if (offset == line.start) {
      return deleteBackward(value);
    }
    return _withSelection(
      value.text.replaceRange(line.start, offset, ''),
      TextSelection.collapsed(offset: line.start),
    );
  }

  static TextEditingValue deleteWord(TextEditingValue value, {required bool forward}) {
    if (!value.selection.isCollapsed) {
      return forward ? deleteForward(value) : deleteBackward(value);
    }
    final String text = value.text;
    final int extent = value.selection.extentOffset.clamp(0, text.length);
    final SqlEditorLines lines = SqlEditorLines.parse(text);
    final int lineIndex = lines.lineIndexAtOffset(extent);
    final String current = lines.lineText(lineIndex);
    final int column = extent - lines.lines[lineIndex].start;
    if (!forward && column == 0) {
      return deleteBackward(value);
    }
    if (forward && column >= current.length) {
      return deleteForward(value);
    }
    if (forward) {
      int offset = column;
      while (offset < current.length && current.codeUnitAt(offset) == _kUnitCodeWhitespace) {
        offset++;
      }
      if (offset >= current.length) {
        return deleteForward(value);
      }
      bool beforeAlnum = _isAlphanumeric(current.codeUnitAt(offset));
      int i = offset + 1;
      while (i < current.length) {
        final bool alnum = _isAlphanumeric(current.codeUnitAt(i));
        if (alnum != beforeAlnum) {
          break;
        }
        beforeAlnum = alnum;
        i++;
      }
      final String newText = text.replaceRange(extent, lines.offsetInLine(lineIndex, i), '');
      return _withSelection(newText, TextSelection.collapsed(offset: extent));
    }
    int offset = column - 1;
    while (offset > 0 && current.codeUnitAt(offset) == _kUnitCodeWhitespace) {
      offset--;
    }
    bool beforeAlnum = _isAlphanumeric(current.codeUnitAt(offset));
    int i = offset - 1;
    while (i > 0) {
      final bool alnum = _isAlphanumeric(current.codeUnitAt(i));
      if (alnum != beforeAlnum) {
        break;
      }
      beforeAlnum = alnum;
      i--;
    }
    if (i <= 0) {
      i = 0;
    } else {
      i++;
    }
    final int target = lines.offsetInLine(lineIndex, i);
    final String newText = text.replaceRange(target, extent, '');
    return _withSelection(newText, TextSelection.collapsed(offset: target));
  }

  static TextEditingValue applyNewLine(TextEditingValue value) {
    final String text = value.text;
    final int start = min(value.selection.start, value.selection.end).clamp(0, text.length);
    final int end = max(value.selection.start, value.selection.end).clamp(0, text.length);
    final SqlEditorLines lines = SqlEditorLines.parse(text);
    final SqlEditorLine startLine = lines.lineAtOffset(start);
    final SqlEditorLine endLine = lines.lineAtOffset(end);
    final String beforeText = text.substring(startLine.start, start);
    final String alignIndent = ' ' * _prefixWhitespaceCount(beforeText);
    final bool inClosure = _selectionInClosure(text, lines, startLine, start, endLine, end);
    final String extraIndent = inClosure ? _indentString() : '';
    final String inserted = inClosure
        ? '\n$alignIndent$extraIndent\n$alignIndent'
        : '\n$alignIndent';
    final String newText = text.replaceRange(start, end, inserted);
    final int cursorOffset = start + 1 + alignIndent.length + extraIndent.length;
    return _withSelection(newText, TextSelection.collapsed(offset: cursorOffset));
  }

  static bool _selectionInClosure(
    String text,
    SqlEditorLines lines,
    SqlEditorLine startLine,
    int start,
    SqlEditorLine endLine,
    int end,
  ) {
    int? left;
    for (int i = start - 1; i >= startLine.start; i--) {
      final int codeUnit = text.codeUnitAt(i);
      if (codeUnit == _kUnitCodeWhitespace) {
        continue;
      }
      left = codeUnit;
      break;
    }
    if (left == null) {
      return false;
    }
    int? right;
    for (int i = end; i < endLine.contentEnd; i++) {
      final int codeUnit = text.codeUnitAt(i);
      if (codeUnit == _kUnitCodeWhitespace) {
        continue;
      }
      right = codeUnit;
      break;
    }
    if (right == null) {
      return false;
    }
    return _kClosures.contains(String.fromCharCodes([left, right]));
  }

  static TextEditingValue applyIndent(TextEditingValue value) {
    final SqlEditorLines lines = SqlEditorLines.parse(value.text);
    final int start = min(value.selection.start, value.selection.end).clamp(0, value.text.length);
    final int end = max(value.selection.start, value.selection.end).clamp(0, value.text.length);
    final int startLineIndex = lines.lineIndexAtOffset(start);
    final int endLineIndex = lines.lineIndexAtOffset(end);
    if (startLineIndex == endLineIndex) {
      final SqlEditorLine line = lines.lines[startLineIndex];
      final bool wholeLine = !value.selection.isCollapsed && start == line.start && end == line.contentEnd;
      if (!wholeLine) {
        final int prefixLength = start - line.start;
        final int indentLength = kSqlEditorIndentSize - prefixLength % kSqlEditorIndentSize;
        final String inserted = ' ' * indentLength;
        final String newText = value.text.replaceRange(start, end, inserted);
        return _withSelection(newText, TextSelection.collapsed(offset: start + indentLength));
      }
      final String lineText = lines.lineText(startLineIndex);
      final String indented = _applyTextIndent(lineText);
      final String newText = value.text.replaceRange(line.start, line.contentEnd, indented);
      final int delta = indented.length - lineText.length;
      return _adjustValueForLineEdits(
        value,
        newText,
        {startLineIndex: delta},
      );
    }
    final List<String> parts = [for (final SqlEditorLine line in lines.lines) lines.lineText(line.index)];
    final Map<int, int> deltas = {};
    for (int i = startLineIndex; i <= endLineIndex; i++) {
      if (i == endLineIndex && end == lines.lines[i].start) {
        continue;
      }
      final String oldText = parts[i];
      final String newLine = _applyTextIndent(oldText);
      deltas[i] = newLine.length - oldText.length;
      parts[i] = newLine;
    }
    final String newText = parts.join('\n');
    return _adjustValueForLineEdits(value, newText, deltas);
  }

  static TextEditingValue applyOutdent(TextEditingValue value) {
    final SqlEditorLines lines = SqlEditorLines.parse(value.text);
    final int start = min(value.selection.start, value.selection.end).clamp(0, value.text.length);
    final int end = max(value.selection.start, value.selection.end).clamp(0, value.text.length);
    final int startLineIndex = lines.lineIndexAtOffset(start);
    final int endLineIndex = lines.lineIndexAtOffset(end);
    if (startLineIndex == endLineIndex) {
      final SqlEditorLine line = lines.lines[startLineIndex];
      final String oldLine = lines.lineText(startLineIndex);
      final String outdented = _applyTextOutdent(oldLine);
      if (outdented == oldLine) {
        return value;
      }
      final String newText = value.text.replaceRange(line.start, line.contentEnd, outdented);
      final int delta = outdented.length - oldLine.length;
      return _adjustValueForLineEdits(
        value,
        newText,
        {startLineIndex: delta},
      );
    }
    final List<String> parts = [for (final SqlEditorLine line in lines.lines) lines.lineText(line.index)];
    final Map<int, int> deltas = {};
    bool changed = false;
    for (int i = startLineIndex; i <= endLineIndex; i++) {
      if (i == endLineIndex && end == lines.lines[i].start) {
        continue;
      }
      final String oldLine = parts[i];
      final String newLine = _applyTextOutdent(oldLine);
      if (newLine != oldLine) {
        changed = true;
        deltas[i] = newLine.length - oldLine.length;
        parts[i] = newLine;
      }
    }
    if (!changed) {
      return value;
    }
    final String newText = parts.join('\n');
    return _adjustValueForLineEdits(value, newText, deltas);
  }

  static String _applyTextIndent(String text) {
    final int mod = _prefixWhitespaceCount(text) % kSqlEditorIndentSize;
    return ' ' * (mod == 0 ? kSqlEditorIndentSize : mod) + text;
  }

  static String _applyTextOutdent(String text) {
    final int index = _prefixWhitespaceCount(text);
    if (index == 0) {
      return text;
    }
    final int mod = index % kSqlEditorIndentSize;
    return text.substring(mod == 0 ? kSqlEditorIndentSize : mod);
  }

  static TextEditingValue _adjustValueForLineEdits(
    TextEditingValue value,
    String newText,
    Map<int, int> deltas,
  ) {
    final SqlEditorLines oldLines = SqlEditorLines.parse(value.text);
    final SqlEditorLines newLines = SqlEditorLines.parse(newText);
    int adjust(int offset) {
      final int oldLineIndex = oldLines.lineIndexAtOffset(offset);
      final SqlEditorLine oldLine = oldLines.lines[oldLineIndex];
      int column = offset - oldLine.start;
      final int delta = deltas[oldLineIndex] ?? 0;
      final int indentDelta = delta;
      final String oldLineText = oldLines.lineText(oldLineIndex);
      final int leadingWhitespace = _prefixWhitespaceCount(oldLineText);
      if (indentDelta > 0) {
        final int whitespaceBefore = offset - oldLine.start;
        if (whitespaceBefore > 0 && whitespaceBefore <= leadingWhitespace) {
          // cursor inside leading whitespace stays at same column
        } else if (column > 0 || value.selection.isCollapsed) {
          column += indentDelta;
        }
      } else if (indentDelta < 0) {
        final int removed = -indentDelta;
        final int whitespaceAfterOffset = max(0, leadingWhitespace - column);
        final int removedBeforeCursor = max(0, removed - whitespaceAfterOffset);
        column -= removedBeforeCursor;
      }
      final int newLineIndex = min(oldLineIndex, newLines.lines.length - 1);
      final SqlEditorLine newLine = newLines.lines[newLineIndex];
      final int target = newLine.start + column.clamp(0, newLine.contentEnd - newLine.start);
      return target;
    }

    final int newBase = adjust(value.selection.baseOffset);
    final int newExtent = adjust(value.selection.extentOffset);
    return _withSelection(
      newText,
      TextSelection(
        baseOffset: newBase,
        extentOffset: newExtent,
        affinity: value.selection.affinity,
      ),
    );
  }

  static TextEditingValue moveLinesUp(TextEditingValue value) {
    return _moveLines(value, up: true);
  }

  static TextEditingValue moveLinesDown(TextEditingValue value) {
    return _moveLines(value, up: false);
  }

  static TextEditingValue _moveLines(TextEditingValue value, {required bool up}) {
    final SqlEditorLines lines = SqlEditorLines.parse(value.text);
    final int baseLine = lines.lineIndexAtOffset(value.selection.baseOffset);
    final int extentLine = lines.lineIndexAtOffset(value.selection.extentOffset);
    final int startLine = min(baseLine, extentLine);
    final int endLine = max(baseLine, extentLine);
    if (up && startLine == 0) {
      return value;
    }
    if (!up && endLine == lines.lines.length - 1) {
      return value;
    }
    final List<String> parts = [for (final SqlEditorLine line in lines.lines) lines.lineText(line.index)];
    final int baseColumn = value.selection.baseOffset - lines.lines[baseLine].start;
    final int extentColumn = value.selection.extentOffset - lines.lines[extentLine].start;
    if (up) {
      final String moved = parts[startLine - 1];
      final List<String> selected = parts.sublist(startLine, endLine + 1);
      for (int i = 0; i < selected.length; i++) {
        parts[startLine - 1 + i] = selected[i];
      }
      parts[endLine] = moved;
    } else {
      final String moved = parts[endLine + 1];
      final List<String> selected = parts.sublist(startLine, endLine + 1);
      for (int i = 0; i < selected.length; i++) {
        parts[startLine + 1 + i] = selected[i];
      }
      parts[startLine] = moved;
    }
    final String newText = parts.join('\n');
    final SqlEditorLines newLines = SqlEditorLines.parse(newText);
    final int lineDelta = up ? -1 : 1;
    final int newBaseLine = baseLine + lineDelta;
    final int newExtentLine = extentLine + lineDelta;
    final int newBase = newLines.lines[newBaseLine].start + min(baseColumn, newLines.lineText(newBaseLine).length);
    final int newExtent =
        newLines.lines[newExtentLine].start + min(extentColumn, newLines.lineText(newExtentLine).length);
    return _withSelection(
      newText,
      TextSelection(
        baseOffset: newBase,
        extentOffset: newExtent,
        affinity: value.selection.affinity,
      ),
    );
  }

  static TextEditingValue transposeCharacters(TextEditingValue value) {
    if (!value.selection.isCollapsed) {
      return value;
    }
    final String text = value.text;
    final int offset = value.selection.extentOffset.clamp(0, text.length);
    if (offset == 0) {
      return value;
    }
    final SqlEditorLines lines = SqlEditorLines.parse(text);
    final SqlEditorLine line = lines.lineAtOffset(offset);
    final int column = offset - line.start;
    final String lineText = lines.lineText(line.index);
    if (column == 0) {
      if (line.index == 0) {
        return value;
      }
      final SqlEditorLine prevLine = lines.lines[line.index - 1];
      final String prevText = lines.lineText(prevLine.index);
      if (lineText.isEmpty) {
        if (prevText.isEmpty) {
          return value;
        }
        final String take = prevText.characters.takeLast(1).string;
        final String newPrev = _skipLastGrapheme(prevText);
        final String newText = text.replaceRange(
          prevLine.start,
          line.contentEnd,
          '$newPrev\n$take',
        );
        final int cursorOffset = prevLine.start + newPrev.length + 1 + take.length;
        return _withSelection(newText, TextSelection.collapsed(offset: cursorOffset));
      }
      final String first = lineText.characters.first;
      final String newText = text.replaceRange(
        prevLine.start,
        line.contentEnd,
        '$prevText$first\n${_skipFirstGrapheme(lineText)}',
      );
      final int cursorOffset = prevLine.start + prevText.length + first.length + 1;
      return _withSelection(newText, TextSelection.collapsed(offset: cursorOffset));
    }
    final Characters characters = lineText.characters;
    final int charIndex = lineText.substring(0, column).characters.length;
    if (charIndex == characters.length && characters.length == 1) {
      if (line.index == 0) {
        return value;
      }
      final SqlEditorLine prevLine = lines.lines[line.index - 1];
      final String prevText = lines.lineText(prevLine.index);
      final String built = text.replaceRange(
        prevLine.start,
        line.contentEnd,
        '$prevText$lineText\n',
      );
      final int cursorOffset = prevLine.start + prevText.length + lineText.length + 1;
      return _withSelection(built, TextSelection.collapsed(offset: cursorOffset));
    }
    if (charIndex == characters.length) {
      if (characters.length < 2) {
        return value;
      }
      final String last = characters.elementAt(characters.length - 1);
      final String beforeLast = characters.elementAt(characters.length - 2);
      final String start = characters.take(characters.length - 2).string;
      final String newLine = '$start$last$beforeLast';
      final String newText = text.replaceRange(line.start, line.contentEnd, newLine);
      return _withSelection(newText, TextSelection.collapsed(offset: offset));
    }
    if (charIndex <= 0) {
      return value;
    }
    final String left = characters.elementAt(charIndex - 1);
    final String right = characters.elementAt(charIndex);
    final String start = characters.take(charIndex - 1).string;
    final String end = characters.skip(charIndex + 1).string;
    final String newLine = '$start$right$left$end';
    final String newText = text.replaceRange(line.start, line.contentEnd, newLine);
    return _withSelection(newText, TextSelection.collapsed(offset: offset + right.length));
  }

  static String copyText(TextEditingValue value) {
    if (value.selection.isCollapsed) {
      final SqlEditorLines lines = SqlEditorLines.parse(value.text);
      final SqlEditorLine line = lines.lineAtOffset(value.selection.extentOffset);
      return '${lines.lineText(line.index)}\n';
    }
    return value.selection.textInside(value.text);
  }

  static TextEditingValue cut(TextEditingValue value) {
    if (value.selection.isCollapsed) {
      return deleteSelectionLines(value, keepExtentOffset: true);
    }
    return deleteSelection(value);
  }

  static TextEditingValue paste(TextEditingValue value, String text) {
    if (text.isEmpty) {
      return value;
    }
    return replaceSelection(value, text);
  }
}
