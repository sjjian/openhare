import 'package:client/widgets/const.dart';
import 'package:client/widgets/data_type_icon.dart';
import 'package:db_driver/db_driver.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:sql_complete/sql_complete.dart';
import 'package:sql_editor/sql_editor.dart';

SqlEditorCompletionProvider buildSqlEditorCompletionProvider({
  required SqlCompleteCatalog catalog,
  required DialectType dialect,
  required Map<String, Map<MetaDataPropType, MetaDataProp>> objectProps,
}) {
  SqlCompletionEngine? engine;
  return (SqlEditorCompletionRequest request) {
    engine ??= SqlCompletionEngine(
      catalog: catalog,
      dialect: dialect,
    );
    final SqlCompletionResult result = engine!.complete(
      SqlCompletionRequest(
        sqlPrefix: request.sqlPrefix,
        lineBefore: request.lineBefore,
        lineAfter: request.lineAfter,
      ),
    );
    if (result.isEmpty) {
      return null;
    }
    return SqlEditorCompletionResult(
      input: result.input,
      items: [
        for (final SqlCompleteItem item in result.items)
          SqlEditorCompletionItem(
            word: item.text,
            matchPositions: item.matchPositions,
            kind: _mapKind(item.kind),
            payload: objectProps[item.text],
          ),
      ],
    );
  };
}

SqlEditorCompletionItemKind _mapKind(SqlCompleteKind kind) {
  return switch (kind) {
    SqlCompleteKind.keyword => SqlEditorCompletionItemKind.keyword,
    SqlCompleteKind.database => SqlEditorCompletionItemKind.database,
    SqlCompleteKind.table || SqlCompleteKind.alias => SqlEditorCompletionItemKind.table,
    SqlCompleteKind.column || SqlCompleteKind.object => SqlEditorCompletionItemKind.column,
  };
}

Widget buildSqlEditorCompletionItem(
  BuildContext context,
  SqlEditorCompletionItem item,
  String input,
  TextStyle baseStyle,
) {
  final Map<MetaDataPropType, MetaDataProp>? props = item.payload is Map<MetaDataPropType, MetaDataProp>
      ? item.payload as Map<MetaDataPropType, MetaDataProp>
      : null;
  return Row(
    children: [
      _buildIcon(item.kind),
      const SizedBox(width: kSpacingTiny),
      Expanded(
        child: Text.rich(
          FuzzyMatchCodePrompt(
            word: item.word,
            matchPositions: item.matchPositions,
          ).getTextSpan(context, input, style: baseStyle),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      const SizedBox(width: kSpacingTiny),
      if (item.kind == SqlEditorCompletionItemKind.column)
        DataTypeIcon(
          size: 16,
          type: props?[MetaDataPropType.dataType]?.value as DataType? ?? DataType.blob,
        ),
      const SizedBox(width: kSpacingTiny),
    ],
  );
}

Widget _buildIcon(SqlEditorCompletionItemKind kind) {
  switch (kind) {
    case SqlEditorCompletionItemKind.keyword:
      return const HugeIcon(
        icon: HugeIcons.strokeRoundedTag01,
        color: SQLHighlightColor.keyword,
        size: 16,
      );
    case SqlEditorCompletionItemKind.database:
      return const HugeIcon(
        icon: HugeIcons.strokeRoundedDatabase,
        color: SQLHighlightColor.ident,
        size: 16,
      );
    case SqlEditorCompletionItemKind.table:
      return const HugeIcon(
        icon: HugeIcons.strokeRoundedTable,
        color: SQLHighlightColor.doubleQValue,
        size: 16,
      );
    case SqlEditorCompletionItemKind.column:
    case SqlEditorCompletionItemKind.object:
      return const HugeIcon(
        icon: HugeIcons.strokeRoundedMenu09,
        color: SQLHighlightColor.number,
        size: 16,
      );
  }
}
