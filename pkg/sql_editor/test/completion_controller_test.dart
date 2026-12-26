import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sql_editor/sql_editor.dart';
import 'package:sql_parser/parser.dart';

void main() {
  TextEditingValue valueOf(String text) {
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  SqlEditorCompletionResult? provider(SqlEditorCompletionRequest request) {
    if (request.lineBefore.trim().isEmpty) {
      return null;
    }
    return const SqlEditorCompletionResult(
      input: 's',
      items: [
        SqlEditorCompletionItem(word: 'select', kind: SqlEditorCompletionItemKind.keyword),
      ],
    );
  }

  test('whitespace triggers predictive completion and Esc suppresses whitespace until next character', () {
    final TextEditingController controller = TextEditingController();
    final SqlEditorCompletionController completion = SqlEditorCompletionController(
      controller: controller,
      provider: provider,
      dialect: DialectType.mysql,
    );

    controller.value = valueOf('s');
    expect(completion.isActive, isTrue);

    controller.value = valueOf('s ');
    expect(completion.isActive, isTrue);

    controller.value = valueOf('s  ');
    expect(completion.isActive, isTrue);

    completion.cancel();
    expect(completion.isActive, isFalse);

    controller.value = valueOf('s   ');
    expect(completion.isActive, isFalse);

    controller.value = valueOf('s   \n');
    expect(completion.isActive, isFalse);

    controller.value = valueOf('s   \n\n');
    expect(completion.isActive, isFalse);

    controller.value = valueOf('s   \n\nx');
    expect(completion.isActive, isTrue);

    completion.dispose();
    controller.dispose();
  });
}
