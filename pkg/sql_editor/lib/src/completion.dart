import 'dart:math';

import 'package:flutter/material.dart';
import 'package:sql_parser/parser.dart';

import 'query.dart';
import 'types.dart';

typedef SqlEditorCompletionProvider = SqlEditorCompletionResult? Function(SqlEditorCompletionRequest request);

typedef SqlEditorCompletionItemBuilder = Widget Function(
  BuildContext context,
  SqlEditorCompletionItem item,
  String input,
  TextStyle baseStyle,
);

class SqlEditorCompletionState {
  const SqlEditorCompletionState({
    required this.replaceStart,
    required this.replaceEnd,
    required this.input,
    required this.items,
    required this.selectedIndex,
  });

  final int replaceStart;
  final int replaceEnd;
  final String input;
  final List<SqlEditorCompletionItem> items;
  final int selectedIndex;

  SqlEditorCompletionState copyWith({
    int? selectedIndex,
    List<SqlEditorCompletionItem>? items,
    int? replaceStart,
    int? replaceEnd,
    String? input,
  }) {
    return SqlEditorCompletionState(
      replaceStart: replaceStart ?? this.replaceStart,
      replaceEnd: replaceEnd ?? this.replaceEnd,
      input: input ?? this.input,
      items: items ?? this.items,
      selectedIndex: selectedIndex ?? this.selectedIndex,
    );
  }
}

class SqlEditorCompletionController extends ChangeNotifier {
  SqlEditorCompletionController({
    required TextEditingController controller,
    required this.provider,
    required this.dialect,
    this.onChanged,
  }) : _controller = controller {
    _lastText = controller.text;
    _lastSelection = controller.selection;
    controller.addListener(_onControllerChanged);
  }

  final TextEditingController _controller;
  SqlEditorCompletionProvider provider;
  final DialectType dialect;
  final VoidCallback? onChanged;

  SqlEditorCompletionState? _state;
  String _lastText = '';
  TextSelection _lastSelection = const TextSelection.collapsed(offset: 0);
  bool _suppressNext = false;
  bool _suppressedUntilNextInput = false;

  bool get isActive => _state != null;
  SqlEditorCompletionState? get state => _state;

  void _onControllerChanged() {
    final TextEditingValue value = _controller.value;
    if (_suppressNext) {
      _suppressNext = false;
      _lastText = value.text;
      _lastSelection = value.selection;
      return;
    }
    final String previousText = _lastText;
    final bool textChanged = value.text != _lastText;
    final bool selectionChanged = value.selection != _lastSelection;
    _lastText = value.text;
    _lastSelection = value.selection;
    if ((value.composing.isValid && !value.composing.isCollapsed) || !value.selection.isCollapsed) {
      dismiss();
      return;
    }
    if (!textChanged) {
      if (selectionChanged) {
        dismiss();
      }
      return;
    }
    final String inserted = _insertedText(previousText, value.text);
    if (inserted.isEmpty) {
      dismiss();
      return;
    }
    final bool whitespaceOnly = inserted.trim().isEmpty;
    if (whitespaceOnly) {
      if (_suppressedUntilNextInput) {
        dismiss();
        return;
      }
      _recompute(value);
      return;
    }
    if (_suppressedUntilNextInput) {
      _suppressedUntilNextInput = false;
    }
    _recompute(value);
  }

  /// 计算从旧文本到新文本新增的片段，用于判断本次编辑是空白输入还是普通字符输入。
  String _insertedText(String oldText, String newText) {
    int prefix = 0;
    final int minLength = min(oldText.length, newText.length);
    while (prefix < minLength && oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
      prefix++;
    }
    int suffix = 0;
    final int maxSuffix = min(oldText.length - prefix, newText.length - prefix);
    while (suffix < maxSuffix &&
        oldText.codeUnitAt(oldText.length - 1 - suffix) ==
            newText.codeUnitAt(newText.length - 1 - suffix)) {
      suffix++;
    }
    return newText.substring(prefix, newText.length - suffix);
  }

  void _recompute(TextEditingValue value) {
    final int cursor = value.selection.extentOffset.clamp(0, value.text.length);
    final String sqlPrefix = sqlPrefixBeforeCursor(
      text: value.text,
      offset: cursor,
      dialect: dialect,
    );
    final (int lineStart, int lineEnd) = sqlLineRangeAtOffset(value.text, cursor);
    final SqlEditorCompletionRequest request = SqlEditorCompletionRequest(
      text: value.text,
      selection: value.selection,
      cursorOffset: cursor,
      sqlPrefix: sqlPrefix,
      lineBefore: value.text.substring(lineStart, cursor),
      lineAfter: value.text.substring(cursor, lineEnd),
      dialect: dialect,
    );
    final SqlEditorCompletionResult? result = provider(request);
    if (result == null || result.items.isEmpty) {
      _setState(null);
      return;
    }
    final int replaceStart = max(0, cursor - result.input.length);
    _setState(
      SqlEditorCompletionState(
        replaceStart: replaceStart,
        replaceEnd: cursor,
        input: result.input,
        items: result.items,
        selectedIndex: 0,
      ),
    );
  }

  void _setState(SqlEditorCompletionState? state) {
    if (_state == null && state == null) {
      return;
    }
    _state = state;
    notifyListeners();
    onChanged?.call();
  }

  void updateProvider(SqlEditorCompletionProvider provider) {
    this.provider = provider;
  }

  void moveSelection(int delta) {
    final SqlEditorCompletionState? current = _state;
    if (current == null || current.items.isEmpty) {
      return;
    }
    int index = current.selectedIndex + delta;
    if (index < 0) {
      index = current.items.length - 1;
    } else if (index >= current.items.length) {
      index = 0;
    }
    _state = current.copyWith(selectedIndex: index);
    notifyListeners();
    onChanged?.call();
  }

  void selectIndex(int index) {
    final SqlEditorCompletionState? current = _state;
    if (current == null || index < 0 || index >= current.items.length) {
      return;
    }
    _state = current.copyWith(selectedIndex: index);
    notifyListeners();
    onChanged?.call();
  }

  bool accept() {
    final SqlEditorCompletionState? current = _state;
    if (current == null || current.items.isEmpty) {
      return false;
    }
    final SqlEditorCompletionItem item = current.items[current.selectedIndex];
    final String text = _controller.text;
    final int start = current.replaceStart.clamp(0, text.length);
    final int end = current.replaceEnd.clamp(start, text.length);
    final String newText = text.replaceRange(start, end, item.word);
    _state = null;
    notifyListeners();
    onChanged?.call();
    _suppressNext = true;
    _controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: start + item.word.length),
      composing: TextRange.empty,
    );
    _lastText = newText;
    _lastSelection = _controller.selection;
    _suppressNext = false;
    return true;
  }

  /// 用户主动取消补全（Esc）：后续空白输入不再弹出，直到下一次输入普通字符。
  void cancel() {
    _suppressedUntilNextInput = true;
    dismiss();
  }

  void dismiss() {
    if (_state == null) {
      return;
    }
    _state = null;
    notifyListeners();
    onChanged?.call();
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    super.dispose();
  }
}

class SqlEditorCompletionView extends StatefulWidget {
  const SqlEditorCompletionView({
    super.key,
    required this.state,
    required this.textStyle,
    required this.onSelected,
    this.itemBuilder,
  });

  static const double kItemHeight = 26;

  static Size computePreferredSize(SqlEditorCompletionState state, TextStyle style) {
    String maxWord = '';
    for (final SqlEditorCompletionItem item in state.items) {
      if (item.word.length > maxWord.length) {
        maxWord = item.word;
      }
    }
    final TextPainter tp = TextPainter(
      text: TextSpan(text: maxWord, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final double textWidth = tp.width;
    tp.dispose();
    final double maxWidth = 16 * 2 + textWidth + 12 + 20;
    return Size(
      min(max(maxWidth, 400.0), 600.0),
      min(SqlEditorCompletionView.kItemHeight * state.items.length, 250) + 2,
    );
  }

  final SqlEditorCompletionState state;
  final TextStyle textStyle;
  final ValueChanged<int> onSelected;
  final SqlEditorCompletionItemBuilder? itemBuilder;

  @override
  State<SqlEditorCompletionView> createState() => _SqlEditorCompletionViewState();
}

class _SqlEditorCompletionViewState extends State<SqlEditorCompletionView> {
  final ScrollController _scrollController = ScrollController();
  final List<GlobalKey> _keys = [];

  @override
  void initState() {
    super.initState();
    _syncKeys();
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoScroll());
  }

  @override
  void didUpdateWidget(covariant SqlEditorCompletionView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncKeys();
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoScroll());
  }

  void _syncKeys() {
    final int count = widget.state.items.length;
    if (_keys.length > count) {
      _keys.removeRange(count, _keys.length);
    }
    while (_keys.length < count) {
      _keys.add(GlobalKey());
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Size get _preferredSize => SqlEditorCompletionView.computePreferredSize(widget.state, widget.textStyle);

  @override
  Widget build(BuildContext context) {
    final Size size = _preferredSize;
    final Color backgroundColor = Theme.of(context).colorScheme.surfaceContainerLowest;
    final Color selectedBackgroundColor = Theme.of(context).colorScheme.surfaceContainer;
    return Container(
      constraints: BoxConstraints(
        minWidth: size.width,
        maxWidth: size.width,
        maxHeight: size.height,
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: SingleChildScrollView(
        controller: _scrollController,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (int i = 0; i < widget.state.items.length; i++)
              Container(
                key: _keys[i],
                child: _buildItem(context, i, selectedBackgroundColor),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildItem(BuildContext context, int index, Color selectedBackgroundColor) {
    final SqlEditorCompletionItem item = widget.state.items[index];
    final BorderRadius radius = BorderRadius.only(
      topLeft: index == 0 ? const Radius.circular(5) : Radius.zero,
      topRight: index == 0 ? const Radius.circular(5) : Radius.zero,
      bottomLeft: index == widget.state.items.length - 1 ? const Radius.circular(5) : Radius.zero,
      bottomRight: index == widget.state.items.length - 1 ? const Radius.circular(5) : Radius.zero,
    );
    final Widget child = widget.itemBuilder != null
        ? widget.itemBuilder!(context, item, widget.state.input, widget.textStyle)
        : _defaultItem(context, item, widget.state.input);
    return InkWell(
      borderRadius: radius,
      onTap: () => widget.onSelected(index),
      child: Container(
        width: double.infinity,
        height: SqlEditorCompletionView.kItemHeight,
        padding: const EdgeInsets.only(left: 5, right: 5),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: index == widget.state.selectedIndex ? selectedBackgroundColor : null,
          borderRadius: radius,
        ),
        child: child,
      ),
    );
  }

  Widget _defaultItem(BuildContext context, SqlEditorCompletionItem item, String input) {
    return Row(
      children: [
        const Icon(Icons.table_rows, size: 16),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            item.word,
            style: widget.textStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  void _autoScroll() {
    if (!mounted || !_scrollController.hasClients) {
      return;
    }
    final int index = widget.state.selectedIndex;
    if (index < 0 || index >= _keys.length) {
      return;
    }
    final RenderObject? obj = _keys[index].currentContext?.findRenderObject();
    final RenderObject? container = context.findRenderObject();
    if (obj is! RenderBox || container is! RenderBox) {
      return;
    }
    final double top = obj.localToGlobal(Offset.zero, ancestor: container).dy;
    if (_scrollController.position.maxScrollExtent == 0) {
      return;
    }
    final double pre = top + _scrollController.offset;
    final double cur = pre + obj.size.height;
    if (pre < _scrollController.offset) {
      _scrollController.jumpTo(max(0, pre - 1));
    } else if (cur > _scrollController.offset + _scrollController.position.viewportDimension) {
      _scrollController.jumpTo(cur - _scrollController.position.viewportDimension);
    }
  }
}
