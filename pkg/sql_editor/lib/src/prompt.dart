import 'package:flutter/material.dart';
import 'package:sql_complete/sql_complete.dart';

import 'highlight.dart';

class FuzzyMatchCodePrompt {
  const FuzzyMatchCodePrompt({
    required this.word,
    this.matchPositions,
  });

  final String word;
  final List<int>? matchPositions;

  bool match(String input) => FuzzyMatch.match(input, word);

  TextSpan getTextSpan(
    BuildContext context,
    String input, {
    TextStyle? style,
  }) {
    List<int>? positions = matchPositions;
    if (positions == null) {
      final FuzzyMatchResult matchResult = FuzzyMatch.matchWithResult(input, word);
      if (matchResult.matched) {
        positions = matchResult.matchPositions;
      }
    }
    final TextStyle baseStyle =
        style ?? Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    if (positions == null || positions.isEmpty) {
      return TextSpan(text: word, style: baseStyle);
    }
    final Set<int> matchPositionSet = positions.toSet();
    final List<TextSpan> spans = [];
    for (int i = 0; i < word.length; i++) {
      final bool isMatch = matchPositionSet.contains(i);
      spans.add(
        TextSpan(
          text: word[i],
          style: isMatch ? baseStyle.copyWith(color: SQLHighlightColor.keyword) : baseStyle,
        ),
      );
    }
    return TextSpan(children: spans);
  }
}

class KeywordPrompt extends FuzzyMatchCodePrompt {
  const KeywordPrompt({required super.word, super.matchPositions});
}

class DBObjectPrompt extends FuzzyMatchCodePrompt {
  const DBObjectPrompt({
    required super.word,
    this.type,
    this.props,
    super.matchPositions,
  });

  final Object? type;
  final Object? props;
}
