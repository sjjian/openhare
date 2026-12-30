import 'package:flutter/material.dart';
import 'package:re_highlight/languages/json.dart';
import 'package:re_highlight/re_highlight.dart';
import 'package:re_highlight/styles/atom-one-dark.dart';
import 'package:re_highlight/styles/atom-one-light.dart';

final Highlight _jsonHighlighter = Highlight()..registerLanguage('json', langJson);

final Map<(String, Brightness, TextStyle?), TextSpan> _jsonHighlightCache = {};
const int _jsonHighlightCacheLimit = 32;

/// 将 JSON 文本按当前主题渲染为带语法高亮的 [TextSpan]。
TextSpan highlightJsonSpan(String text, ThemeData theme, {TextStyle? baseStyle}) {
  final style = baseStyle ?? theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace', height: 1.4);
  final key = (text, theme.brightness, style);
  final cached = _jsonHighlightCache.remove(key);
  if (cached != null) {
    _jsonHighlightCache[key] = cached;
    return cached;
  }
  final result = _jsonHighlighter.highlight(code: text, language: 'json');
  final renderer = TextSpanRenderer(
    style,
    theme.brightness == Brightness.dark ? atomOneDarkTheme : atomOneLightTheme,
  );
  result.render(renderer);
  final span = renderer.span;
  final highlighted = span == null ? TextSpan(text: text, style: style) : TextSpan(style: style, children: [span]);
  _jsonHighlightCache[key] = highlighted;
  if (_jsonHighlightCache.length > _jsonHighlightCacheLimit) {
    _jsonHighlightCache.remove(_jsonHighlightCache.keys.first);
  }
  return highlighted;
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
