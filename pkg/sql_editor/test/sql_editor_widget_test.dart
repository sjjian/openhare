import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sql_editor/sql_editor.dart';
import 'package:sql_parser/parser.dart';

void main() {
  testWidgets('SqlEditor renders line numbers and completes', (tester) async {
    final SqlEditorController controller = SqlEditorController(
      text: 'select 1;\nselect 2;',
      dialectType: DialectType.mysql,
    );
    SqlEditorCompletionResult? provider(SqlEditorCompletionRequest request) {
      if (request.lineBefore.endsWith('se')) {
        return const SqlEditorCompletionResult(
          input: 'se',
          items: [
            SqlEditorCompletionItem(word: 'select', kind: SqlEditorCompletionItemKind.keyword),
            SqlEditorCompletionItem(word: 'set', kind: SqlEditorCompletionItemKind.keyword),
          ],
        );
      }
      return null;
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 300,
            child: SqlEditor(
              controller: controller,
              dialect: DialectType.mysql,
              completionProvider: provider,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);

    controller.value = const TextEditingValue(
      text: 's',
      selection: TextSelection.collapsed(offset: 1),
    );
    await tester.pump();
    controller.value = const TextEditingValue(
      text: 'se',
      selection: TextSelection.collapsed(offset: 2),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('select'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.text, 'select');
    controller.dispose();
  });

  testWidgets('SqlEditor handles editing shortcuts and save', (tester) async {
    final SqlEditorController controller = SqlEditorController(
      text: '  select 1',
      dialectType: DialectType.mysql,
    );
    int saveCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 300,
            child: SqlEditor(
              controller: controller,
              dialect: DialectType.mysql,
              onSave: () => saveCount++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byType(TextField));
    await tester.pump();
    controller.selection = const TextSelection.collapsed(offset: 10);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.text, '  select 1\n  ');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(saveCount, 1);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.text, '  select 1');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.text, isEmpty);
    controller.dispose();
  });

  testWidgets('SqlEditor lines stay on one line with horizontal and vertical scrolling', (tester) async {
    final SqlEditorController controller = SqlEditorController(
      text: List.generate(50, (int i) => i == 0 ? 'x' * 200 : 'line ${i + 1}').join('\n'),
      dialectType: DialectType.mysql,
    );
    final ScrollController scrollController = ScrollController();
    final ScrollController horizontalScrollController = ScrollController();
    const TextStyle style = TextStyle(fontFamily: 'monospace', fontSize: 14, height: 1.5);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 220,
            height: 160,
            child: SqlEditor(
              controller: controller,
              dialect: DialectType.mysql,
              scrollController: scrollController,
              horizontalScrollController: horizontalScrollController,
              theme: const SqlEditorTheme(textStyle: style, contentPadding: EdgeInsets.all(5)),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    final double top1 = tester.getTopLeft(find.text('1')).dy;
    final double top2 = tester.getTopLeft(find.text('2')).dy;
    expect(top2 - top1, lessThan(40));
    expect(horizontalScrollController.hasClients, isTrue);
    expect(horizontalScrollController.position.maxScrollExtent, greaterThan(100));

    expect(scrollController.hasClients, isTrue);
    final double top2Before = tester.getTopLeft(find.text('2')).dy;
    scrollController.jumpTo(40);
    await tester.pump();
    expect(tester.getTopLeft(find.text('2')).dy, closeTo(top2Before - 40, 0.01));

    controller.selection = const TextSelection.collapsed(offset: 200);
    await tester.pump();
    await tester.pump();
    expect(horizontalScrollController.offset, greaterThan(0));
    controller.dispose();
    scrollController.dispose();
    horizontalScrollController.dispose();
  });

  testWidgets('SqlEditor shows context menu', (tester) async {
    final SqlEditorController controller = SqlEditorController(
      text: 'select 1',
      dialectType: DialectType.mysql,
    );
    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 6);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 300,
            child: SqlEditor(
              controller: controller,
              dialect: DialectType.mysql,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final Offset center = tester.getCenter(find.byType(TextField));
    final TestGesture gesture = await tester.startGesture(
      center,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('SqlEditor accepts predictive completion on Enter and supports newline after Esc', (tester) async {
    final SqlEditorController controller = SqlEditorController(
      text: 's',
      dialectType: DialectType.mysql,
    );
    SqlEditorCompletionResult? provider(SqlEditorCompletionRequest request) {
      if (request.lineBefore.trim().isEmpty) {
        return null;
      }
      return const SqlEditorCompletionResult(
        input: '',
        items: [
          SqlEditorCompletionItem(word: 'select', kind: SqlEditorCompletionItemKind.keyword),
        ],
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 300,
            child: SqlEditor(
              controller: controller,
              dialect: DialectType.mysql,
              completionProvider: provider,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byType(TextField));
    await tester.pump();
    controller.value = const TextEditingValue(
      text: 's ',
      selection: TextSelection.collapsed(offset: 2),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('select'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.text, 's select');

    controller.value = const TextEditingValue(
      text: 's',
      selection: TextSelection.collapsed(offset: 1),
    );
    await tester.pump();
    controller.value = const TextEditingValue(
      text: 's ',
      selection: TextSelection.collapsed(offset: 2),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('select'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('select'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.text, 's \n');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.text, 's \n\n');
    controller.dispose();
  });

  testWidgets('SqlEditor blank area focuses editor and supports wheel vertical scroll', (tester) async {
    final SqlEditorController controller = SqlEditorController(
      text: 'select 1',
      dialectType: DialectType.mysql,
    );
    final ScrollController scrollController = ScrollController();
    final ScrollController horizontalScrollController = ScrollController();
    final FocusNode focusNode = FocusNode();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 300,
            child: SqlEditor(
              controller: controller,
              dialect: DialectType.mysql,
              scrollController: scrollController,
              horizontalScrollController: horizontalScrollController,
              focusNode: focusNode,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(scrollController.hasClients, isTrue);
    expect(scrollController.position.maxScrollExtent, 0);

    await tester.tapAt(const Offset(150, 250));
    await tester.pump();
    expect(focusNode.hasFocus, isTrue);
    expect(controller.selection.baseOffset, controller.text.length);
    controller.dispose();
    focusNode.dispose();
  });

  testWidgets('SqlEditor wheel scrolls vertically over the text field', (tester) async {
    final SqlEditorController controller = SqlEditorController(
      text: List.generate(60, (int i) => 'line ${i + 1}').join('\n'),
      dialectType: DialectType.mysql,
    );
    final ScrollController scrollController = ScrollController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 160,
            child: SqlEditor(
              controller: controller,
              dialect: DialectType.mysql,
              scrollController: scrollController,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(scrollController.position.maxScrollExtent, greaterThan(100));
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    final Offset center = tester.getCenter(find.byType(TextField));
    await tester.sendEventToBinding(pointer.hover(center));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 80)));
    await tester.pump();
    expect(scrollController.offset, greaterThan(0));
    controller.dispose();
    scrollController.dispose();
  });
}
