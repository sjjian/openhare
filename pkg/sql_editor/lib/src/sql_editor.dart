import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sql_parser/parser.dart';

import 'completion.dart';
import 'context_menu.dart';
import 'controller.dart';
import 'input_formatter.dart';
import 'layout.dart';
import 'line_numbers.dart';
import 'query.dart';
import 'shortcuts.dart';
import 'types.dart';

class SqlEditorTheme {
  const SqlEditorTheme({
    required this.textStyle,
    this.contentPadding = const EdgeInsets.symmetric(horizontal: 4),
    this.gutterSpacing = 4,
    this.gutterTextColor,
    this.gutterHighlightColor = Colors.green,
    this.cursorColor,
    this.selectionColor,
    this.scrollPadding = const EdgeInsets.all(20),
  });

  final TextStyle textStyle;
  final EdgeInsets contentPadding;
  final double gutterSpacing;
  final Color? gutterTextColor;
  final Color gutterHighlightColor;
  final Color? cursorColor;
  final Color? selectionColor;
  final EdgeInsets scrollPadding;
}

class SqlEditor extends StatefulWidget {
  const SqlEditor({
    super.key,
    required this.controller,
    required this.dialect,
    this.scrollController,
    this.horizontalScrollController,
    this.focusNode,
    this.theme,
    this.onSave,
    this.completionProvider,
    this.completionItemBuilder,
    this.contextMenuBuilder,
    this.shortcutOverrides = const {},
    this.showLineNumbers = true,
    this.autofocus = true,
    this.autocompleteSymbols = true,
    this.readOnly = false,
  });

  final SqlEditorController controller;
  final DialectType dialect;
  final ScrollController? scrollController;
  final ScrollController? horizontalScrollController;
  final FocusNode? focusNode;
  final SqlEditorTheme? theme;
  final VoidCallback? onSave;
  final SqlEditorCompletionProvider? completionProvider;
  final SqlEditorCompletionItemBuilder? completionItemBuilder;
  final SqlEditorContextMenuBuilder? contextMenuBuilder;
  final Map<SqlEditorShortcut, SqlEditorShortcutBinding> shortcutOverrides;
  final bool showLineNumbers;
  final bool autofocus;
  final bool autocompleteSymbols;
  final bool readOnly;

  @override
  State<SqlEditor> createState() => _SqlEditorState();
}

class _SqlEditorState extends State<SqlEditor> {
  late FocusNode _focusNode;
  late bool _ownsFocusNode;
  late ScrollController _scrollController;
  late bool _ownsScrollController;
  late ScrollController _horizontalScrollController;
  late bool _ownsHorizontalScrollController;
  SqlEditorCompletionController? _completionController;
  OverlayEntry? _overlayEntry;
  final LayerLink _layerLink = LayerLink();
  final GlobalKey _editorAreaKey = GlobalKey();
  SqlEditorTextLayout? _lastLayout;
  SqlEditorTextLayout? _cachedLayout;
  String? _cachedText;
  TextStyle? _cachedStyle;
  StrutStyle? _cachedStrutStyle;
  TextScaler? _cachedTextScaler;
  TextDirection? _cachedTextDirection;
  Locale? _cachedLocale;
  double _lastGutterWidth = 0;
  EdgeInsets _lastPadding = EdgeInsets.zero;
  double _lastScrollOffset = 0;
  double _lastHorizontalOffset = 0;
  double _lastViewportWidth = 0;
  double _lastViewportHeight = 0;

  @override
  void initState() {
    super.initState();
    _ownsFocusNode = widget.focusNode == null;
    _focusNode = widget.focusNode ?? FocusNode();
    _ownsScrollController = widget.scrollController == null;
    _scrollController = widget.scrollController ?? ScrollController();
    _ownsHorizontalScrollController = widget.horizontalScrollController == null;
    _horizontalScrollController =
        widget.horizontalScrollController ?? ScrollController();
    widget.controller.addListener(_onControllerChanged);
    _scrollController.addListener(_onScrollChanged);
    _horizontalScrollController.addListener(_onHorizontalScrollChanged);
    _createCompletionController();
  }

  @override
  void didUpdateWidget(covariant SqlEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      if (_ownsFocusNode) {
        _focusNode.dispose();
      }
      _ownsFocusNode = widget.focusNode == null;
      _focusNode = widget.focusNode ?? FocusNode();
    }
    if (oldWidget.scrollController != widget.scrollController) {
      _scrollController.removeListener(_onScrollChanged);
      if (_ownsScrollController) {
        _scrollController.dispose();
      }
      _ownsScrollController = widget.scrollController == null;
      _scrollController = widget.scrollController ?? ScrollController();
      _scrollController.addListener(_onScrollChanged);
    }
    if (oldWidget.horizontalScrollController !=
        widget.horizontalScrollController) {
      _horizontalScrollController.removeListener(_onHorizontalScrollChanged);
      if (_ownsHorizontalScrollController) {
        _horizontalScrollController.dispose();
      }
      _ownsHorizontalScrollController =
          widget.horizontalScrollController == null;
      _horizontalScrollController =
          widget.horizontalScrollController ?? ScrollController();
      _horizontalScrollController.addListener(_onHorizontalScrollChanged);
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
    if (oldWidget.controller != widget.controller ||
        oldWidget.dialect != widget.dialect) {
      _disposeCompletionController();
      _createCompletionController();
    } else if (oldWidget.completionProvider != widget.completionProvider) {
      if (widget.completionProvider == null) {
        _disposeCompletionController();
      } else if (_completionController == null) {
        _createCompletionController();
      } else {
        _completionController!.updateProvider(widget.completionProvider!);
      }
    }
  }

  void _createCompletionController() {
    final SqlEditorCompletionProvider? provider = widget.completionProvider;
    if (provider == null) {
      _completionController = null;
      return;
    }
    _completionController = SqlEditorCompletionController(
      controller: widget.controller,
      provider: provider,
      dialect: widget.dialect,
    );
    _completionController!.addListener(_onCompletionChanged);
  }

  void _disposeCompletionController() {
    _completionController?.removeListener(_onCompletionChanged);
    _completionController?.dispose();
    _completionController = null;
    _removeOverlay();
  }

  void _onControllerChanged() {
    if (!mounted) {
      return;
    }
    setState(() {});
    _syncOverlay();
  }

  void _onScrollChanged() {
    if (!mounted) {
      return;
    }
    _lastScrollOffset = _scrollController.hasClients
        ? _scrollController.offset
        : 0;
    _overlayEntry?.markNeedsBuild();
  }

  void _onHorizontalScrollChanged() {
    if (!mounted) {
      return;
    }
    _lastHorizontalOffset = _horizontalScrollController.hasClients
        ? _horizontalScrollController.offset
        : 0;
    _overlayEntry?.markNeedsBuild();
  }

  void _ensureCaretVisible() {
    if (!mounted) {
      return;
    }
    final SqlEditorTextLayout? layout = _lastLayout;
    if (layout == null) {
      return;
    }
    final String text = layout.text;
    final int cursor = widget.controller.selection.extentOffset.clamp(
      0,
      text.length,
    );
    final Rect caretRect = layout.caretRect(text, cursor);
    const double margin = 24;
    const double caretWidth = 2;
    if (_horizontalScrollController.hasClients) {
      final double contentX = _lastPadding.left + caretRect.left;
      final double current = _horizontalScrollController.offset;
      final double viewportWidth = _lastViewportWidth;
      final double maxScroll =
          _horizontalScrollController.position.maxScrollExtent;
      double target = current;
      if (contentX - margin < current) {
        target = max(0, contentX - margin);
      } else if (contentX + caretWidth + margin > current + viewportWidth) {
        target = contentX + caretWidth + margin - viewportWidth;
      }
      target = target.clamp(0, maxScroll);
      if ((target - current).abs() > 0.5) {
        _horizontalScrollController.jumpTo(target);
      }
    }
    if (_scrollController.hasClients) {
      final double contentY = _lastPadding.top + caretRect.top;
      final double caretHeight = caretRect.height;
      final double current = _scrollController.offset;
      final double viewportHeight = _lastViewportHeight;
      final double maxScroll = _scrollController.position.maxScrollExtent;
      double target = current;
      if (contentY - margin < current) {
        target = max(0, contentY - margin);
      } else if (contentY + caretHeight + margin > current + viewportHeight) {
        target = contentY + caretHeight + margin - viewportHeight;
      }
      target = target.clamp(0, maxScroll);
      if ((target - current).abs() > 0.5) {
        _scrollController.jumpTo(target);
      }
    }
  }

  void _handleBlankAreaTap() {
    _focusNode.requestFocus();
    final int end = widget.controller.text.length;
    if (widget.controller.selection != TextSelection.collapsed(offset: end)) {
      widget.controller.value = widget.controller.value.copyWith(
        selection: TextSelection.collapsed(offset: end),
        composing: TextRange.empty,
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _ensureCaretVisible();
      }
    });
  }

  void _onCompletionChanged() {
    if (!mounted) {
      return;
    }
    setState(() {});
    _syncOverlay();
  }

  void _syncOverlay() {
    final bool active = _completionController?.state != null;
    if (!active) {
      _removeOverlay();
      return;
    }
    if (_overlayEntry == null) {
      final OverlayEntry entry = OverlayEntry(builder: _buildOverlayEntry);
      _overlayEntry = entry;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !identical(_overlayEntry, entry)) {
          return;
        }
        Overlay.of(context, rootOverlay: true).insert(entry);
      });
    } else {
      _overlayEntry?.markNeedsBuild();
    }
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  Widget _buildOverlayEntry(BuildContext overlayContext) {
    final SqlEditorCompletionState? state = _completionController?.state;
    if (state == null || !mounted) {
      return const SizedBox.shrink();
    }
    final SqlEditorTheme theme = _resolveTheme(Theme.of(context));
    final Size popupSize = SqlEditorCompletionView.computePreferredSize(
      state,
      theme.textStyle,
    );
    final SqlEditorTextLayout? layout = _lastLayout;
    Rect caretRect = Rect.zero;
    if (layout != null) {
      final String layoutText = layout.text;
      final int cursor = widget.controller.selection.extentOffset.clamp(
        0,
        layoutText.length,
      );
      caretRect = layout.caretRect(layoutText, cursor);
    }
    double offsetX =
        _lastGutterWidth +
        _lastPadding.left +
        caretRect.left -
        _lastHorizontalOffset;
    final double anchorTop =
        _lastPadding.top + caretRect.top - _lastScrollOffset;
    double offsetY =
        _lastPadding.top + caretRect.bottom - _lastScrollOffset + 2;
    final RenderBox? editorBox =
        _editorAreaKey.currentContext?.findRenderObject() as RenderBox?;
    if (editorBox != null) {
      final Offset globalOrigin = editorBox.localToGlobal(Offset.zero);
      final Size screenSize = MediaQuery.sizeOf(overlayContext);
      if (globalOrigin.dx + offsetX + popupSize.width > screenSize.width) {
        offsetX =
            offsetX -
            (globalOrigin.dx + offsetX + popupSize.width - screenSize.width);
      }
      if (globalOrigin.dy + offsetY + popupSize.height > screenSize.height) {
        offsetY = anchorTop - popupSize.height;
      }
    }
    return CompositedTransformFollower(
      link: _layerLink,
      showWhenUnlinked: false,
      offset: Offset(offsetX, offsetY),
      child: Align(
        alignment: Alignment.topLeft,
        child: Material(
          color: Colors.transparent,
          child: TapRegion(
            onTapOutside: (_) => _completionController?.dismiss(),
            child: ExcludeSemantics(
              child: SqlEditorCompletionView(
                state: state,
                textStyle: theme.textStyle,
                itemBuilder: widget.completionItemBuilder,
                onSelected: (int index) {
                  _completionController?.selectIndex(index);
                  _completionController?.accept();
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  SqlEditorTheme _resolveTheme(ThemeData theme) {
    final SqlEditorTheme? provided = widget.theme;
    return SqlEditorTheme(
      textStyle:
          provided?.textStyle ??
          theme.textTheme.bodyMedium ??
          const TextStyle(),
      contentPadding:
          provided?.contentPadding ?? const EdgeInsets.symmetric(horizontal: 4),
      gutterSpacing: provided?.gutterSpacing ?? 4,
      gutterTextColor:
          provided?.gutterTextColor ?? theme.colorScheme.onSurfaceVariant,
      gutterHighlightColor: provided?.gutterHighlightColor ?? Colors.green,
      cursorColor: provided?.cursorColor ?? theme.colorScheme.primary,
      selectionColor: provided?.selectionColor,
      scrollPadding: provided?.scrollPadding ?? const EdgeInsets.all(20),
    );
  }

  double _computeGutterWidth(String text, TextStyle style, double spacing) {
    final int digits = max(3, text.split('\n').length.toString().length);
    final TextPainter tp = TextPainter(
      text: TextSpan(text: '0' * digits, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final double width = tp.width;
    tp.dispose();
    return width + spacing * 3 + 2;
  }

  bool _isEditableAction(SqlEditorAction action) {
    return action != SqlEditorAction.save && action != SqlEditorAction.noop;
  }

  void _handleAction(SqlEditorActionIntent intent) {
    final SqlEditorAction action = intent.action;
    final SqlEditorController controller = widget.controller;
    if (widget.readOnly) {
      switch (action) {
        case SqlEditorAction.selectAll:
          controller.selectAllText();
        case SqlEditorAction.copy:
          controller.copySelectionOrLine();
        case SqlEditorAction.cancelSelection:
          controller.cancelSelection();
        default:
          break;
      }
      return;
    }
    if (_completionController?.isActive == true) {
      if (action == SqlEditorAction.cursorMoveUp) {
        _completionController!.moveSelection(-1);
        return;
      }
      if (action == SqlEditorAction.cursorMoveDown) {
        _completionController!.moveSelection(1);
        return;
      }
      if (action == SqlEditorAction.newLine ||
          action == SqlEditorAction.indent) {
        _completionController!.accept();
        return;
      } else if (action == SqlEditorAction.cancelSelection) {
        _completionController!.cancel();
        return;
      }
    }
    if ((controller.value.composing.isValid &&
            !controller.value.composing.isCollapsed) &&
        _isEditableAction(action)) {
      return;
    }
    switch (action) {
      case SqlEditorAction.selectAll:
        controller.selectAllText();
      case SqlEditorAction.cut:
        controller.cutSelectionOrLine();
      case SqlEditorAction.copy:
        controller.copySelectionOrLine();
      case SqlEditorAction.paste:
        controller.pasteText();
      case SqlEditorAction.undo:
        controller.undo();
      case SqlEditorAction.redo:
        controller.redo();
      case SqlEditorAction.lineSelect:
        controller.selectCurrentLines();
      case SqlEditorAction.lineDelete:
        controller.deleteSelectedLines();
      case SqlEditorAction.lineDeleteForward:
        controller.deleteLineForward();
      case SqlEditorAction.lineDeleteBackward:
        controller.deleteLineBackward();
      case SqlEditorAction.lineMoveUp:
        controller.moveSelectedLinesUp();
      case SqlEditorAction.lineMoveDown:
        controller.moveSelectedLinesDown();
      case SqlEditorAction.cursorMoveLineStart:
        controller.moveCursorToLineStart();
      case SqlEditorAction.cursorMoveLineEnd:
        controller.moveCursorToLineEnd();
      case SqlEditorAction.cursorMoveDocumentStart:
        controller.moveCursorToDocumentStart();
      case SqlEditorAction.cursorMoveDocumentEnd:
        controller.moveCursorToDocumentEnd();
      case SqlEditorAction.cursorMoveWordForward:
        controller.moveCursorToWordBoundaryForward();
      case SqlEditorAction.cursorMoveWordBackward:
        controller.moveCursorToWordBoundaryBackward();
      case SqlEditorAction.cursorMoveUp:
        controller.moveCursorDirection(SqlMoveDirection.up);
      case SqlEditorAction.cursorMoveDown:
        controller.moveCursorDirection(SqlMoveDirection.down);
      case SqlEditorAction.cursorMoveLeft:
        controller.moveCursorDirection(SqlMoveDirection.left);
      case SqlEditorAction.cursorMoveRight:
        controller.moveCursorDirection(SqlMoveDirection.right);
      case SqlEditorAction.extendSelectionUp:
        controller.extendSelectionDirection(SqlMoveDirection.up);
      case SqlEditorAction.extendSelectionDown:
        controller.extendSelectionDirection(SqlMoveDirection.down);
      case SqlEditorAction.extendSelectionLeft:
        controller.extendSelectionDirection(SqlMoveDirection.left);
      case SqlEditorAction.extendSelectionRight:
        controller.extendSelectionDirection(SqlMoveDirection.right);
      case SqlEditorAction.extendSelectionLineStart:
        controller.extendSelectionToLineStart();
      case SqlEditorAction.extendSelectionLineEnd:
        controller.extendSelectionToLineEnd();
      case SqlEditorAction.extendSelectionDocumentStart:
        controller.extendSelectionToDocumentStart();
      case SqlEditorAction.extendSelectionDocumentEnd:
        controller.extendSelectionToDocumentEnd();
      case SqlEditorAction.extendSelectionWordForward:
        controller.extendSelectionToWordBoundaryForward();
      case SqlEditorAction.extendSelectionWordBackward:
        controller.extendSelectionToWordBoundaryBackward();
      case SqlEditorAction.wordDeleteForward:
        controller.deleteWordForward();
      case SqlEditorAction.wordDeleteBackward:
        controller.deleteWordBackward();
      case SqlEditorAction.indent:
        controller.applyIndent();
      case SqlEditorAction.outdent:
        controller.applyOutdent();
      case SqlEditorAction.newLine:
        controller.applyNewLine();
      case SqlEditorAction.transposeCharacters:
        controller.transposeCharacters();
      case SqlEditorAction.deleteBackward:
        controller.deleteBackward();
      case SqlEditorAction.deleteForward:
        controller.deleteForward();
      case SqlEditorAction.save:
        widget.onSave?.call();
      case SqlEditorAction.cancelSelection:
        controller.cancelSelection();
      case SqlEditorAction.noop:
        break;
    }
  }

  Widget _buildContextMenu(
    BuildContext context,
    EditableTextState editableTextState,
  ) {
    final SqlEditorController controller = widget.controller;
    final SqlEditorContextMenuContext menuContext = SqlEditorContextMenuContext(
      controller: controller,
      hideToolbar: editableTextState.hideToolbar,
      copy: controller.copySelectionOrLine,
      cut: controller.cutSelectionOrLine,
      paste: controller.pasteText,
      selectAll: controller.selectAllText,
      undo: controller.undo,
      redo: controller.redo,
    );
    final Widget menu =
        (widget.contextMenuBuilder ?? defaultSqlEditorContextMenuBuilder)(
          context,
          menuContext,
        );
    return CustomSingleChildLayout(
      delegate: TextSelectionToolbarLayoutDelegate(
        anchorAbove: editableTextState.contextMenuAnchors.primaryAnchor,
        anchorBelow:
            editableTextState.contextMenuAnchors.secondaryAnchor ??
            editableTextState.contextMenuAnchors.primaryAnchor,
      ),
      child: TextFieldTapRegion(child: menu),
    );
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _scrollController.removeListener(_onScrollChanged);
    _horizontalScrollController.removeListener(_onHorizontalScrollChanged);
    _disposeCompletionController();
    _removeOverlay();
    if (_ownsFocusNode) {
      _focusNode.dispose();
    }
    if (_ownsScrollController) {
      _scrollController.dispose();
    }
    if (_ownsHorizontalScrollController) {
      _horizontalScrollController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData materialTheme = Theme.of(context);
    final SqlEditorTheme theme = _resolveTheme(materialTheme);
    final TextStyle textStyle = DefaultTextStyle.of(
      context,
    ).style.merge(theme.textStyle);
    final StrutStyle strutStyle = StrutStyle.fromTextStyle(
      textStyle,
      forceStrutHeight: true,
    );
    final TextDirection textDirection = Directionality.of(context);
    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    final Locale? locale = Localizations.maybeLocaleOf(context);
    final String text = widget.controller.text;
    final double gutterWidth = widget.showLineNumbers
        ? _computeGutterWidth(text, textStyle, theme.gutterSpacing)
        : 0;
    final SqlQueryRange? queryRange = sqlQueryRangeAtSelection(
      text: text,
      selection: widget.controller.selection,
      dialect: widget.dialect,
    );
    final Map<ShortcutActivator, Intent> shortcuts =
        (widget.controller.value.composing.isValid &&
            !widget.controller.value.composing.isCollapsed)
        ? const <ShortcutActivator, Intent>{}
        : buildSqlEditorShortcuts(
            platform: defaultTargetPlatform,
            overrides: widget.shortcutOverrides,
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        final double viewportWidth = max(
          1,
          constraints.maxWidth - gutterWidth - (widget.showLineNumbers ? 1 : 0),
        );
        final bool canReuseLayout =
            _cachedLayout != null &&
            _cachedText == text &&
            _cachedStyle == textStyle &&
            _cachedStrutStyle == strutStyle &&
            _cachedTextScaler == textScaler &&
            _cachedTextDirection == textDirection &&
            _cachedLocale == locale;
        final SqlEditorTextLayout layout;
        if (canReuseLayout) {
          layout = _cachedLayout!;
        } else {
          final SqlEditorLayoutConfig config = SqlEditorLayoutConfig(
            style: textStyle,
            strutStyle: strutStyle,
            textScaler: textScaler,
            textDirection: textDirection,
            locale: locale,
            maxWidth: double.infinity,
            contentPadding: theme.contentPadding,
          );
          layout = SqlEditorTextLayoutCalculator.compute(config, text);
          _cachedLayout = layout;
          _cachedText = text;
          _cachedStyle = textStyle;
          _cachedStrutStyle = strutStyle;
          _cachedTextScaler = textScaler;
          _cachedTextDirection = textDirection;
          _cachedLocale = locale;
        }
        const double caretSlack = 24;
        final double contentWidth = max(
          viewportWidth,
          layout.maxLineWidth + theme.contentPadding.horizontal + caretSlack,
        );
        final double viewportHeight = constraints.maxHeight;
        final double lastLineHeight = layout.lines.isEmpty
            ? layout.baseLineHeight
            : layout.lines.last.height;
        final double maxVerticalExtent = max(
          0.0,
          layout.totalHeight - lastLineHeight,
        );
        final double contentHeight = max(
          viewportHeight,
          max(
            theme.contentPadding.top +
                layout.totalHeight +
                theme.contentPadding.bottom,
            viewportHeight + maxVerticalExtent,
          ),
        );
        _lastLayout = layout;
        _lastGutterWidth = gutterWidth;
        _lastPadding = theme.contentPadding;
        _lastViewportWidth = viewportWidth;
        _lastViewportHeight = viewportHeight;
        _lastScrollOffset = _scrollController.hasClients
            ? _scrollController.offset
            : 0;
        _lastHorizontalOffset = _horizontalScrollController.hasClients
            ? _horizontalScrollController.offset
            : 0;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) {
            return;
          }
          _ensureCaretVisible();
          if (_overlayEntry != null) {
            _overlayEntry!.markNeedsBuild();
          }
        });

        Widget editorField = TextField(
          controller: widget.controller,
          focusNode: _focusNode,
          scrollPhysics: const NeverScrollableScrollPhysics(),
          expands: true,
          maxLines: null,
          minLines: null,
          keyboardType: TextInputType.multiline,
          textAlignVertical: TextAlignVertical.top,
          style: textStyle,
          strutStyle: strutStyle,
          textDirection: textDirection,
          cursorColor: theme.cursorColor,
          decoration: const InputDecoration.collapsed(hintText: null),
          inputFormatters: widget.autocompleteSymbols
              ? const [SqlEditorInputFormatter()]
              : const [],
          contextMenuBuilder: _buildContextMenu,
          scrollPadding: theme.scrollPadding,
          autocorrect: false,
          enableSuggestions: false,
          autofocus: widget.autofocus,
          readOnly: widget.readOnly,
          showCursor: !widget.readOnly,
        );
        if (theme.selectionColor != null) {
          editorField = TextSelectionTheme(
            data: TextSelectionTheme.of(
              context,
            ).copyWith(selectionColor: theme.selectionColor),
            child: editorField,
          );
        }

        final Widget area = Row(
          children: [
            if (widget.showLineNumbers) ...[
              SqlEditorLineNumbers(
                layout: layout,
                scrollController: _scrollController,
                style: textStyle,
                numberColor: theme.gutterTextColor!,
                viewportHeight: constraints.maxHeight,
                topPadding: theme.contentPadding.top,
                gutterSpacing: theme.gutterSpacing,
                highlightStartLine: queryRange?.startLine,
                highlightEndLine: queryRange?.endLine,
                highlightColor: theme.gutterHighlightColor,
              ),
              Container(width: 1, color: materialTheme.dividerColor),
            ],
            Expanded(
              child: Scrollbar(
                controller: _horizontalScrollController,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  controller: _horizontalScrollController,
                  physics: const ClampingScrollPhysics(),
                  child: SizedBox(
                    width: contentWidth,
                    height: viewportHeight,
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      physics: const ClampingScrollPhysics(),
                      child: SizedBox(
                        width: contentWidth,
                        height: contentHeight,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTapDown: (_) => _handleBlankAreaTap(),
                                child: const SizedBox.expand(),
                              ),
                            ),
                            Positioned(
                              left: theme.contentPadding.left,
                              top: theme.contentPadding.top,
                              width: max(
                                1,
                                contentWidth - theme.contentPadding.horizontal,
                              ),
                              height: max(
                                1,
                                widget.readOnly
                                    ? contentHeight -
                                          theme.contentPadding.vertical
                                    : layout.totalHeight,
                              ),
                              child: editorField,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );

        return Shortcuts(
          shortcuts: shortcuts,
          child: Actions(
            actions: {
              SqlEditorActionIntent: CallbackAction<SqlEditorActionIntent>(
                onInvoke: (SqlEditorActionIntent intent) {
                  _handleAction(intent);
                  return null;
                },
              ),
            },
            child: CompositedTransformTarget(
              key: _editorAreaKey,
              link: _layerLink,
              child: area,
            ),
          ),
        );
      },
    );
  }
}
