import 'package:flutter/material.dart';
import 'package:re_highlight/languages/json.dart';
import 'package:re_highlight/re_highlight.dart';
import 'package:re_highlight/styles/atom-one-dark.dart';
import 'package:re_highlight/styles/atom-one-light.dart';

final Highlight _jsonHighlighter = Highlight()..registerLanguage('json', langJson);

/// 将 JSON 文本按当前主题渲染为带语法高亮的 [TextSpan]。
TextSpan highlightJsonSpan(String text, ThemeData theme, {TextStyle? baseStyle}) {
  final style = baseStyle ?? theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace', height: 1.4);
  final result = _jsonHighlighter.highlight(code: text, language: 'json');
  final renderer = TextSpanRenderer(
    style,
    theme.brightness == Brightness.dark ? atomOneDarkTheme : atomOneLightTheme,
  );
  result.render(renderer);
  final span = renderer.span;
  if (span == null) return TextSpan(text: text, style: style);
  return TextSpan(style: style, children: [span]);
}

/// 可选择的 JSON 高亮文本块。
class JsonCodeText extends StatelessWidget {
  const JsonCodeText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return SelectableText.rich(highlightJsonSpan(text, Theme.of(context), baseStyle: style));
  }
}
