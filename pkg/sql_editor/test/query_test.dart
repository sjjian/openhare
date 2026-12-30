import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sql_editor/sql_editor.dart';
import 'package:sql_parser/parser.dart';

void main() {
  test('query text at cursor and selection', () {
    const String text = 'select 1;\nselect 2;\nselect 3;';
    expect(
      sqlQueryTextAtSelection(
        text: text,
        selection: const TextSelection.collapsed(offset: 12),
        dialect: DialectType.mysql,
      ),
      'select 2;',
    );
    expect(
      sqlQueryTextAtSelection(
        text: text,
        selection: const TextSelection(baseOffset: 0, extentOffset: 8),
        dialect: DialectType.mysql,
      ),
      'select 1',
    );
    final SqlQueryRange? range = sqlQueryRangeAtSelection(
      text: text,
      selection: const TextSelection.collapsed(offset: 12),
      dialect: DialectType.mysql,
    );
    expect(range?.startLine, 2);
    expect(range?.endLine, 2);
  });

  test('query at cursor after statement semicolon at line end', () {
    const String text =
        'select * from contacts;\n\nselect * from t1;\nselect * from\n\ncontacts;';
    expect(
      sqlQueryTextAtSelection(
        text: text,
        selection: const TextSelection.collapsed(offset: 23),
        dialect: DialectType.mysql,
      ),
      'select * from contacts;',
    );
    expect(
      sqlQueryTextAtSelection(
        text: text,
        selection: const TextSelection.collapsed(offset: 22),
        dialect: DialectType.mysql,
      ),
      'select * from contacts;',
    );
    expect(
      sqlQueryTextAtSelection(
        text: text,
        selection: const TextSelection.collapsed(offset: text.length),
        dialect: DialectType.mysql,
      ),
      'select * from\n\ncontacts;',
    );
    final SqlQueryRange? range = sqlQueryRangeAtSelection(
      text: text,
      selection: const TextSelection.collapsed(offset: 23),
      dialect: DialectType.mysql,
    );
    expect(range?.startLine, 1);
    expect(range?.endLine, 1);
  });

  test('prefix before cursor', () {
    expect(
      sqlPrefixBeforeCursor(
        text: 'select 1; select 2',
        offset: 18,
        dialect: DialectType.mysql,
      ),
      'select 2',
    );
  });
}
