import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:sql_parser/parser.dart';

class SqlQueryRange {
  const SqlQueryRange({
    required this.startOffset,
    required this.endOffset,
    required this.startLine,
    required this.endLine,
  });

  final int startOffset;
  final int endOffset;
  final int startLine;
  final int endLine;
}

Pos sqlCursorPosAtOffset(String text, int offset) {
  final int target = offset.clamp(0, text.length);
  int line = 1;
  int row = 1;
  for (int i = 0; i < target; i++) {
    final int codeUnit = text.codeUnitAt(i);
    if (codeUnit == 0x0A ||
        (codeUnit == 0x0D &&
            (i + 1 >= text.length || text.codeUnitAt(i + 1) != 0x0A))) {
      line++;
      row = 1;
    } else {
      row++;
    }
  }
  return Pos(target, line, row);
}

int sqlLineNumberAtOffset(String text, int offset) {
  final int target = offset.clamp(0, text.length);
  int line = 1;
  for (int i = 0; i < target; i++) {
    if (text.codeUnitAt(i) == 0x0A) {
      line++;
    }
  }
  return line;
}

SQLChunk? _chunkAtCursor(List<SQLChunk> chunks, int offset) {
  // 先匹配光标落在语句字符范围内的语句；光标在块边界时优先选择下一个语句。
  for (final SQLChunk chunk in chunks) {
    if (chunk.start.cursor < 0) continue;
    if (offset >= chunk.start.cursor && offset <= chunk.end.cursor) {
      return chunk;
    }
  }
  // 光标位于语句末尾分号之后（当前行结尾）时仍归属该语句。
  for (final SQLChunk chunk in chunks) {
    if (chunk.start.cursor < 0) continue;
    if (offset == chunk.end.cursor + 1) {
      return chunk;
    }
  }
  return null;
}

SqlQueryRange? sqlQueryRangeAtSelection({
  required String text,
  required TextSelection selection,
  required DialectType dialect,
}) {
  final int base = selection.baseOffset.clamp(0, text.length);
  final int extent = selection.extentOffset.clamp(0, text.length);
  if (!selection.isCollapsed) {
    final int start = min(base, extent);
    final int end = max(base, extent);
    return SqlQueryRange(
      startOffset: start,
      endOffset: end,
      startLine: sqlLineNumberAtOffset(text, start),
      endLine: sqlLineNumberAtOffset(text, end),
    );
  }
  final List<SQLChunk> chunks = splitSQL(
    dialect,
    text,
    skipWhitespace: true,
    skipComment: true,
  );
  if (chunks.isEmpty) {
    return null;
  }
  final SQLChunk chunk = _chunkAtCursor(chunks, extent) ?? SQLChunk.empty();
  if (chunk.start.cursor < 0) {
    return null;
  }
  return SqlQueryRange(
    startOffset: chunk.start.cursor,
    endOffset: chunk.end.cursor,
    startLine: chunk.start.line,
    endLine: chunk.end.line,
  );
}

String sqlQueryTextAtSelection({
  required String text,
  required TextSelection selection,
  required DialectType dialect,
}) {
  final int base = selection.baseOffset.clamp(0, text.length);
  final int extent = selection.extentOffset.clamp(0, text.length);
  if (!selection.isCollapsed) {
    return text.substring(min(base, extent), max(base, extent)).trim();
  }
  final List<SQLChunk> chunks = splitSQL(
    dialect,
    text,
    skipWhitespace: true,
    skipComment: true,
  );
  if (chunks.isEmpty) {
    return '';
  }
  final SQLChunk chunk = _chunkAtCursor(chunks, extent) ?? SQLChunk.empty();
  return chunk.content.trim();
}

String sqlPrefixBeforeCursor({
  required String text,
  required int offset,
  required DialectType dialect,
}) {
  final int cursor = offset.clamp(0, text.length);
  final List<SQLChunk> chunks = splitSQL(
    dialect,
    text,
    skipWhitespace: true,
    skipComment: true,
  );
  for (final SQLChunk chunk in chunks) {
    if (cursor >= chunk.start.cursor && cursor <= chunk.end.cursor + 1) {
      if (chunk.start.cursor < 0) {
        return '';
      }
      final int end = cursor.clamp(chunk.start.cursor, chunk.end.cursor + 1);
      return text.substring(chunk.start.cursor, end);
    }
  }
  return '';
}

(int, int) sqlLineRangeAtOffset(String text, int offset) {
  final int target = offset.clamp(0, text.length);
  int start = target;
  while (start > 0 && text.codeUnitAt(start - 1) != 0x0A) {
    start--;
  }
  int end = target;
  while (end < text.length && text.codeUnitAt(end) != 0x0A) {
    end++;
  }
  return (start, end);
}
