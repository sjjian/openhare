import 'dart:math';

import 'package:flutter/widgets.dart';

class SqlEditorLayoutConfig {
  const SqlEditorLayoutConfig({
    required this.style,
    required this.strutStyle,
    required this.textScaler,
    required this.textDirection,
    this.locale,
    this.textHeightBehavior,
    required this.maxWidth,
    this.contentPadding = EdgeInsets.zero,
  });

  final TextStyle style;
  final StrutStyle strutStyle;
  final TextScaler textScaler;
  final TextDirection textDirection;
  final Locale? locale;
  final TextHeightBehavior? textHeightBehavior;
  final double maxWidth;
  final EdgeInsets contentPadding;
}

class SqlEditorLogicalLine {
  const SqlEditorLogicalLine({
    required this.index,
    required this.startOffset,
    required this.contentEndOffset,
    required this.endOffset,
    required this.top,
    required this.height,
    required this.visualLineCount,
  });

  final int index;
  final int startOffset;
  final int contentEndOffset;
  final int endOffset;
  final double top;
  final double height;
  final int visualLineCount;
}

class SqlEditorTextLayout {
  const SqlEditorTextLayout({
    required this.text,
    required this.lines,
    required this.totalHeight,
    required this.maxLineWidth,
    required this.baseLineHeight,
    required this.config,
  });

  final String text;
  final List<SqlEditorLogicalLine> lines;
  final double totalHeight;
  final double maxLineWidth;
  final double baseLineHeight;
  final SqlEditorLayoutConfig config;

  int lineIndexAtOffset(int offset) {
    for (int i = lines.length - 1; i >= 0; i--) {
      if (offset >= lines[i].startOffset) {
        return i;
      }
    }
    return 0;
  }

  Rect caretRect(String text, int offset) {
    if (lines.isEmpty) {
      return Rect.zero;
    }
    final int target = offset.clamp(0, text.length);
    final int lineIndex = lineIndexAtOffset(target).clamp(0, lines.length - 1);
    final SqlEditorLogicalLine line = lines[lineIndex];
    final int lineStart = line.startOffset.clamp(0, text.length);
    final int lineEnd = line.contentEndOffset.clamp(lineStart, text.length);
    final String lineText = text.substring(lineStart, lineEnd);
    final TextPainter painter = TextPainter(
      text: TextSpan(text: lineText, style: config.style),
      textDirection: config.textDirection,
      textScaler: config.textScaler,
      maxLines: null,
      strutStyle: config.strutStyle,
      locale: config.locale,
      textHeightBehavior: config.textHeightBehavior,
    )..layout(maxWidth: config.maxWidth);
    final int localOffset = (target - lineStart).clamp(0, lineText.length);
    final Offset caret = painter.getOffsetForCaret(TextPosition(offset: localOffset), Rect.zero);
    double caretHeight = baseLineHeight;
    if (lineText.isNotEmpty) {
      final List<LineMetrics> metrics = painter.computeLineMetrics();
      for (final LineMetrics metric in metrics) {
        if (caret.dy >= metric.baseline - metric.ascent - 0.5 &&
            caret.dy < metric.baseline + metric.descent + 0.5) {
          caretHeight = metric.ascent + metric.descent;
          break;
        }
      }
    }
    painter.dispose();
    return Rect.fromLTWH(caret.dx, line.top + caret.dy, 1, caretHeight);
  }
}

class SqlEditorTextLayoutCalculator {
  const SqlEditorTextLayoutCalculator._();

  static double measureBaseLineHeight(SqlEditorLayoutConfig config) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: '0', style: config.style),
      textDirection: config.textDirection,
      textScaler: config.textScaler,
      maxLines: 1,
      strutStyle: config.strutStyle,
      locale: config.locale,
      textHeightBehavior: config.textHeightBehavior,
    )..layout(maxWidth: config.maxWidth);
    final double height = painter.height;
    painter.dispose();
    return height;
  }

  static SqlEditorTextLayout compute(SqlEditorLayoutConfig config, String text) {
    final double baseHeight = measureBaseLineHeight(config);
    final List<String> lineTexts = text.split('\n');
    final List<SqlEditorLogicalLine> lines = [];
    int offset = 0;
    double top = 0;
    double maxLineWidth = 0;
    for (int i = 0; i < lineTexts.length; i++) {
      final String lineText = lineTexts[i];
      final int start = offset;
      final int contentEnd = start + lineText.length;
      final int end = i < lineTexts.length - 1 ? contentEnd + 1 : contentEnd;
      double height = baseHeight;
      int visualLineCount = 1;
      if (lineText.isNotEmpty) {
        final TextPainter painter = TextPainter(
          text: TextSpan(text: lineText, style: config.style),
          textDirection: config.textDirection,
          textScaler: config.textScaler,
          maxLines: null,
          strutStyle: config.strutStyle,
          locale: config.locale,
          textHeightBehavior: config.textHeightBehavior,
        )..layout(maxWidth: config.maxWidth);
        height = painter.height > 0 ? painter.height : baseHeight;
        visualLineCount = painter.computeLineMetrics().length;
        if (visualLineCount < 1) {
          visualLineCount = 1;
        }
        maxLineWidth = max(maxLineWidth, painter.width);
        painter.dispose();
      }
      lines.add(
        SqlEditorLogicalLine(
          index: i,
          startOffset: start,
          contentEndOffset: contentEnd,
          endOffset: end,
          top: top,
          height: height,
          visualLineCount: visualLineCount,
        ),
      );
      top += height;
      offset = end;
    }
    return SqlEditorTextLayout(
      text: text,
      lines: lines,
      totalHeight: top,
      maxLineWidth: maxLineWidth,
      baseLineHeight: baseHeight,
      config: config,
    );
  }
}
