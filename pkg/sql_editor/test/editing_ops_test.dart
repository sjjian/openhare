import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sql_editor/sql_editor.dart';
import 'package:sql_parser/parser.dart';

void main() {
  group('editing ops', () {
    test('select lines and delete lines', () {
      const TextEditingValue value = TextEditingValue(
        text: 'select 1;\nselect 2;\nselect 3;',
        selection: TextSelection.collapsed(offset: 11),
      );
      final TextEditingValue selected = SqlEditorEditingOps.selectLines(value);
      expect(selected.selection.start, 10);
      expect(selected.selection.end, 19);
      final TextEditingValue deleted = SqlEditorEditingOps.deleteSelectionLines(selected);
      expect(deleted.text, 'select 1;\nselect 3;');
    });

    test('indent and outdent multi lines', () {
      const TextEditingValue value = TextEditingValue(
        text: 'select 1;\nselect 2;',
        selection: TextSelection(baseOffset: 0, extentOffset: 19),
      );
      final TextEditingValue indented = SqlEditorEditingOps.applyIndent(value);
      expect(indented.text, '  select 1;\n  select 2;');
      final TextEditingValue outdented = SqlEditorEditingOps.applyOutdent(indented);
      expect(outdented.text, 'select 1;\nselect 2;');
    });

    test('new line keeps indentation', () {
      const TextEditingValue value = TextEditingValue(
        text: '  select 1',
        selection: TextSelection.collapsed(offset: 10),
      );
      final TextEditingValue next = SqlEditorEditingOps.applyNewLine(value);
      expect(next.text, '  select 1\n  ');
    });

    test('delete line forward and backward', () {
      const TextEditingValue value = TextEditingValue(
        text: 'select 1;',
        selection: TextSelection.collapsed(offset: 4),
      );
      expect(SqlEditorEditingOps.deleteLineForward(value).text, 'sele');
      expect(SqlEditorEditingOps.deleteLineBackward(value).text, 'ct 1;');
    });

    test('transpose characters', () {
      const TextEditingValue value = TextEditingValue(
        text: 'abc',
        selection: TextSelection.collapsed(offset: 2),
      );
      final TextEditingValue next = SqlEditorEditingOps.transposeCharacters(value);
      expect(next.text, 'acb');
    });


    test('transpose across lines', () {
      const TextEditingValue value = TextEditingValue(
        text: 'a\n',
        selection: TextSelection.collapsed(offset: 2),
      );
      final TextEditingValue next = SqlEditorEditingOps.transposeCharacters(value);
      expect(next.text, '\na');
      expect(next.selection.extentOffset, 2);

      const TextEditingValue value2 = TextEditingValue(
        text: 'ab\nc',
        selection: TextSelection.collapsed(offset: 3),
      );
      final TextEditingValue next2 = SqlEditorEditingOps.transposeCharacters(value2);
      expect(next2.text, 'abc\n');
      expect(next2.selection.extentOffset, 4);
    });

    test('undo and redo', () {
      final SqlEditorController controller = SqlEditorController(
        text: 'select 1',
        dialectType: DialectType.mysql,
      );
      controller.applyIndent();
      expect(controller.text, '  select 1');
      expect(controller.canUndo, isTrue);
      controller.undo();
      expect(controller.text, 'select 1');
      controller.redo();
      expect(controller.text, '  select 1');
      controller.dispose();
    });
  });
}
