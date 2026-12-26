import 'package:flutter/widgets.dart';
import 'package:sql_parser/parser.dart';

enum SqlMoveDirection { left, right, up, down }

enum SqlEditorCompletionItemKind {
  keyword,
  database,
  table,
  column,
  object,
}

class SqlEditorCompletionRequest {
  const SqlEditorCompletionRequest({
    required this.text,
    required this.selection,
    required this.cursorOffset,
    required this.sqlPrefix,
    required this.lineBefore,
    required this.lineAfter,
    required this.dialect,
  });

  final String text;
  final TextSelection selection;
  final int cursorOffset;
  final String sqlPrefix;
  final String lineBefore;
  final String lineAfter;
  final DialectType dialect;
}

class SqlEditorCompletionItem {
  const SqlEditorCompletionItem({
    required this.word,
    this.matchPositions,
    this.kind = SqlEditorCompletionItemKind.object,
    this.payload,
  });

  final String word;
  final List<int>? matchPositions;
  final SqlEditorCompletionItemKind kind;
  final Object? payload;
}

class SqlEditorCompletionResult {
  const SqlEditorCompletionResult({
    required this.input,
    required this.items,
  });

  final String input;
  final List<SqlEditorCompletionItem> items;
}
