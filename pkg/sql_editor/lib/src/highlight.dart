import 'package:flutter/widgets.dart';
import 'package:sql_parser/parser.dart';

// 枚举类型颜色
class SQLHighlightColor {
  static const keyword = Color(0xffa626a4);
  static const comment = Color(0xffa0a1a7);
  static const singleQValue = Color(0xff50a14f);
  static const doubleQValue = Color(0xff50a14f);
  static const number = Color(0xff986801);
  static const ident = Color(0xff4078f2);
  static const backQValue = Color(0xff4078f2);
}

const sqlLightTheme = {
  TokenType.keyword: TextStyle(color: SQLHighlightColor.keyword),
  TokenType.comment: TextStyle(
    color: SQLHighlightColor.comment,
    fontStyle: FontStyle.italic,
  ),
  TokenType.singleQValue: TextStyle(color: SQLHighlightColor.singleQValue),
  TokenType.doubleQValue: TextStyle(color: SQLHighlightColor.doubleQValue),
  TokenType.number: TextStyle(color: SQLHighlightColor.number),
  TokenType.ident: TextStyle(color: SQLHighlightColor.ident),
  TokenType.backQValue: TextStyle(color: SQLHighlightColor.backQValue),
};

TextStyle? getStyle(TokenType type) {
  return sqlLightTheme[type];
}

TextSpan getSQLHighlightTextSpan(
  DialectType dialectType,
  String text, {
  TextStyle? defalutStyle,
}) {
  return TextSpan(
    style: defalutStyle,
    children: createLexer(dialectType, text)
        .tokens()
        .map<TextSpan>(
          (tok) => TextSpan(
            text: tok.content,
            style: getStyle(tok.id) ?? defalutStyle,
          ),
        )
        .toList(),
  );
}

TextSpan _buildComposingSpan({
  required DialectType dialectType,
  required String text,
  required TextRange composing,
  required TextStyle? style,
}) {
  if (!composing.isValid || composing.isCollapsed) {
    return getSQLHighlightTextSpan(dialectType, text, defalutStyle: style);
  }
  final start = composing.start.clamp(0, text.length);
  final end = composing.end.clamp(0, text.length);
  return TextSpan(
    children: [
      TextSpan(
        children: getSQLHighlightTextSpan(
          dialectType,
          text.substring(0, start),
          defalutStyle: style,
        ).children,
      ),
      TextSpan(
        children: getSQLHighlightTextSpan(
          dialectType,
          text.substring(start, end),
          defalutStyle: style,
        ).children,
        style: const TextStyle(decoration: TextDecoration.underline),
      ),
      TextSpan(
        children: getSQLHighlightTextSpan(
          dialectType,
          text.substring(end),
          defalutStyle: style,
        ).children,
      ),
    ],
  );
}

class SqlHighlightTextEditingController extends TextEditingController {
  SqlHighlightTextEditingController({super.text, required this.dialectType});

  final DialectType dialectType;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (withComposing &&
        value.composing.isValid &&
        !value.composing.isCollapsed) {
      return _buildComposingSpan(
        dialectType: dialectType,
        text: text,
        composing: value.composing,
        style: style,
      );
    }
    return getSQLHighlightTextSpan(dialectType, text, defalutStyle: style);
  }
}
