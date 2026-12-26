import 'dart:math';

import 'package:flutter/material.dart';

import 'layout.dart';

class SqlEditorLineNumbers extends StatelessWidget {
  const SqlEditorLineNumbers({
    super.key,
    required this.layout,
    required this.scrollController,
    required this.style,
    required this.numberColor,
    required this.viewportHeight,
    required this.topPadding,
    this.gutterSpacing = 4,
    this.highlightStartLine,
    this.highlightEndLine,
    this.highlightColor = Colors.green,
  });

  final SqlEditorTextLayout layout;
  final ScrollController scrollController;
  final TextStyle style;
  final Color numberColor;
  final double viewportHeight;
  final double topPadding;
  final double gutterSpacing;
  final int? highlightStartLine;
  final int? highlightEndLine;
  final Color highlightColor;

  double _gutterWidth() {
    final int digits = max(3, layout.lines.length.toString().length);
    final TextPainter tp = TextPainter(
      text: TextSpan(text: '0' * digits, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final double width = tp.width;
    tp.dispose();
    return width + gutterSpacing * 3 + 2;
  }

  @override
  Widget build(BuildContext context) {
    final double width = _gutterWidth();
    return SizedBox(
      width: width,
      height: viewportHeight,
      child: ClipRect(
        child: AnimatedBuilder(
          animation: scrollController,
          builder: (context, _) {
            final double offset = scrollController.hasClients ? scrollController.offset : 0;
            final List<Widget> children = [];
            for (final SqlEditorLogicalLine line in layout.lines) {
              final double top = topPadding + line.top - offset;
              if (top + line.height < 0) {
                continue;
              }
              if (top > viewportHeight) {
                break;
              }
              final bool highlighted = highlightStartLine != null &&
                  highlightEndLine != null &&
                  line.index + 1 >= highlightStartLine! &&
                  line.index + 1 <= highlightEndLine!;
              children.add(
                Positioned(
                  top: top,
                  left: 0,
                  right: 0,
                  height: line.height,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: gutterSpacing),
                      Expanded(
                        child: Align(
                          alignment: Alignment.topRight,
                          child: Text(
                            (line.index + 1).toString(),
                            overflow: TextOverflow.clip,
                            softWrap: false,
                            textAlign: TextAlign.right,
                            style: style.copyWith(color: numberColor),
                          ),
                        ),
                      ),
                      SizedBox(width: gutterSpacing),
                      SizedBox(
                        width: 2,
                        height: line.height,
                        child: highlighted
                            ? ColoredBox(color: highlightColor)
                            : const SizedBox.shrink(),
                      ),
                      SizedBox(width: gutterSpacing),
                    ],
                  ),
                ),
              );
            }
            return Stack(children: children);
          },
        ),
      ),
    );
  }
}
