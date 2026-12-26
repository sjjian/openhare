import 'dart:math';

import 'package:characters/characters.dart';
import 'package:flutter/services.dart';

class _ClosureSymbol {
  const _ClosureSymbol(this.left, this.right);

  final String left;
  final String right;

  @override
  String toString() => '$left$right';
}

class SqlEditorInputFormatter extends TextInputFormatter {
  const SqlEditorInputFormatter();

  static const List<_ClosureSymbol> _closureSymbols = [
    _ClosureSymbol('{', '}'),
    _ClosureSymbol('[', ']'),
    _ClosureSymbol('(', ')'),
  ];

  static const List<String> _quoteSymbols = ["'", '"', '`'];

  static const List<_ClosureSymbol> _wrapSymbols = [
    _ClosureSymbol('{', '}'),
    _ClosureSymbol('[', ']'),
    _ClosureSymbol('(', ')'),
    _ClosureSymbol("'", "'"),
    _ClosureSymbol('"', '"'),
    _ClosureSymbol('`', '`'),
  ];

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.composing.isValid && !newValue.composing.isCollapsed) {
      return newValue;
    }
    if (oldValue.text == newValue.text) {
      return newValue;
    }
    final String oldText = oldValue.text;
    final String newText = newValue.text;
    int prefix = 0;
    final int maxPrefix = min(oldText.length, newText.length);
    while (prefix < maxPrefix && oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
      prefix++;
    }
    int suffix = 0;
    final int maxSuffix = min(oldText.length - prefix, newText.length - prefix);
    while (suffix < maxSuffix &&
        oldText.codeUnitAt(oldText.length - 1 - suffix) ==
            newText.codeUnitAt(newText.length - 1 - suffix)) {
      suffix++;
    }
    final String inserted = newText.substring(prefix, newText.length - suffix);
    final String replaced = oldText.substring(prefix, oldText.length - suffix);
    if (inserted.length != 1) {
      return newValue;
    }
    if (replaced.isNotEmpty) {
      _ClosureSymbol? symbol;
      for (final _ClosureSymbol item in _wrapSymbols) {
        if (item.left == inserted) {
          symbol = item;
          break;
        }
      }
      if (symbol == null) {
        return newValue;
      }
      final String text = newText.substring(0, prefix) +
          symbol.left +
          replaced +
          symbol.right +
          newText.substring(prefix + inserted.length);
      return TextEditingValue(
        text: text,
        selection: TextSelection(
          baseOffset: prefix + 1,
          extentOffset: prefix + 1 + replaced.length,
        ),
      );
    }
    for (final _ClosureSymbol symbol in _closureSymbols) {
      if (inserted == symbol.left) {
        if (!_shouldAutoClosed(oldText, prefix, symbol)) {
          return newValue;
        }
        final String text = oldText.substring(0, prefix) + symbol.toString() + oldText.substring(prefix);
        return TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: prefix + 1),
        );
      } else if (inserted == symbol.right) {
        if (_shouldSkipClosed(oldText, prefix, symbol)) {
          return TextEditingValue(
            text: oldText,
            selection: TextSelection.collapsed(offset: prefix + 1),
          );
        }
      }
    }
    for (final String symbol in _quoteSymbols) {
      if (inserted != symbol) {
        continue;
      }
      if (!_shouldAutoQuoted(oldText, symbol, prefix)) {
        return newValue;
      }
      final String text = oldText.substring(0, prefix) + symbol * 2 + oldText.substring(prefix);
      return TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: prefix + 1),
      );
    }
    return newValue;
  }

  bool _shouldAutoClosed(String text, int offset, _ClosureSymbol symbol) {
    final Characters characters = text.characters;
    if (characters.isEmpty) {
      return true;
    }
    int leftSymbolCount = 0;
    int rightSymbolCount = 0;
    for (int i = 0; i < characters.length; i++) {
      final String character = characters.elementAt(i);
      if (i <= offset) {
        if (character == symbol.left) {
          leftSymbolCount++;
        } else if (character == symbol.right) {
          leftSymbolCount--;
        }
      } else {
        if (character == symbol.left) {
          rightSymbolCount--;
        } else if (character == symbol.right) {
          rightSymbolCount++;
        }
      }
    }
    return max(0, leftSymbolCount) >= rightSymbolCount;
  }

  bool _shouldSkipClosed(String text, int offset, _ClosureSymbol symbol) {
    if (offset >= text.length) {
      return false;
    }
    return text.substring(offset, offset + 1) == symbol.right;
  }

  bool _shouldAutoQuoted(String text, String symbol, int offset) {
    final Characters characters = text.characters;
    if (characters.isEmpty) {
      return true;
    }
    int leftSymbolCount = 0;
    int rightSymbolCount = 0;
    for (int i = 0; i < characters.length; i++) {
      final String character = characters.elementAt(i);
      if (i < offset) {
        if (character == symbol) {
          leftSymbolCount++;
        }
      } else if (character == symbol) {
        rightSymbolCount++;
      }
    }
    if (leftSymbolCount == 0 && rightSymbolCount == 0) {
      return true;
    }
    if (rightSymbolCount == 0) {
      return leftSymbolCount % 2 == 0;
    }
    if (leftSymbolCount == 0) {
      return rightSymbolCount % 2 == 0;
    }
    return leftSymbolCount % 2 == rightSymbolCount % 2;
  }
}
