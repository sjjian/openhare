import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sql_editor/sql_editor.dart';

void main() {
  test('text layout wraps and aligns lines', () {
    const TextStyle style = TextStyle(fontSize: 14, height: 1.4, fontFamily: 'monospace');
    const StrutStyle strut = StrutStyle(fontSize: 14, height: 1.4, forceStrutHeight: true);
    final SqlEditorLayoutConfig config = SqlEditorLayoutConfig(
      style: style,
      strutStyle: strut,
      textScaler: TextScaler.noScaling,
      textDirection: TextDirection.ltr,
      maxWidth: 60,
      contentPadding: EdgeInsets.zero,
    );
    final SqlEditorTextLayout layout = SqlEditorTextLayoutCalculator.compute(
      config,
      'abcdefghijklmnopqrstuvwxyz\nselect 1',
    );
    expect(layout.lines.length, 2);
    expect(layout.lines[0].visualLineCount, greaterThan(1));
    expect(layout.lines[1].top, greaterThan(0));
    final Rect caret = layout.caretRect('abcdefghijklmnopqrstuvwxyz\nselect 1', 33);
    expect(caret.top, greaterThanOrEqualTo(layout.lines[1].top));

    final SqlEditorLayoutConfig noWrapConfig = SqlEditorLayoutConfig(
      style: style,
      strutStyle: strut,
      textScaler: TextScaler.noScaling,
      textDirection: TextDirection.ltr,
      maxWidth: double.infinity,
      contentPadding: EdgeInsets.zero,
    );
    final SqlEditorTextLayout noWrapLayout = SqlEditorTextLayoutCalculator.compute(
      noWrapConfig,
      'abcdefghijklmnopqrstuvwxyz\nselect 1',
    );
    expect(noWrapLayout.lines.length, 2);
    expect(noWrapLayout.lines[0].visualLineCount, 1);
    expect(noWrapLayout.maxLineWidth, greaterThan(100));
  });

  test('input formatter auto closes and wraps', () {
    const formatter = SqlEditorInputFormatter();
    final TextEditingValue closed = formatter.formatEditUpdate(
      const TextEditingValue(text: 'select ', selection: TextSelection.collapsed(offset: 7)),
      const TextEditingValue(text: 'select (', selection: TextSelection.collapsed(offset: 8)),
    );
    expect(closed.text, 'select ()');
    expect(closed.selection.baseOffset, 8);

    final TextEditingValue wrapped = formatter.formatEditUpdate(
      const TextEditingValue(text: 'select 1', selection: TextSelection(baseOffset: 7, extentOffset: 8)),
      const TextEditingValue(text: 'select (', selection: TextSelection.collapsed(offset: 8)),
    );
    expect(wrapped.text, 'select (1)');
  });

  test('shortcut defaults', () {
    final binding = defaultSqlEditorShortcutBinding(SqlEditorShortcut.save, TargetPlatform.macOS);
    expect(binding.keyId, isNotNull);
    expect(binding.meta, isTrue);
    final win = defaultSqlEditorShortcutBinding(SqlEditorShortcut.save, TargetPlatform.windows);
    expect(win.control, isTrue);
  });
}
