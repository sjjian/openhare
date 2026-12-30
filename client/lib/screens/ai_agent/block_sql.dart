import 'package:sql_editor/sql_editor.dart';
import 'package:sql_parser/parser.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/const.dart';
import 'package:db_driver/db_driver.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:client/l10n/app_localizations.dart';

final Map<(DialectType, String, TextStyle?), TextSpan> _sqlHighlightCache = {};
const int _sqlHighlightCacheLimit = 64;

TextSpan _cachedSqlHighlightSpan(
  DialectType dialect,
  String text, {
  TextStyle? style,
}) {
  final key = (dialect, text, style);
  final cached = _sqlHighlightCache.remove(key);
  if (cached != null) {
    _sqlHighlightCache[key] = cached;
    return cached;
  }
  final span = getSQLHighlightTextSpan(dialect, text, defalutStyle: style);
  _sqlHighlightCache[key] = span;
  if (_sqlHighlightCache.length > _sqlHighlightCacheLimit) {
    _sqlHighlightCache.remove(_sqlHighlightCache.keys.first);
  }
  return span;
}

class SqlChatField extends StatefulWidget {
  final String codes;
  final DatabaseType dbType;

  /// 是否在顶部留出消息卡片的标准间距，输入框侧栏预览可关闭。
  final bool topSpacing;

  /// 代码内容区 padding；默认给右上角操作按钮留出空间。
  final EdgeInsetsGeometry? contentPadding;

  /// 右上角操作按钮相对容器的内边距。
  final EdgeInsetsGeometry? actionPadding;

  /// 内容区最大高度；设置后内容超高时可纵向滚动。
  final double? maxHeight;

  const SqlChatField({
    super.key,
    required this.dbType,
    required this.codes,
    this.topSpacing = true,
    this.contentPadding,
    this.actionPadding,
    this.maxHeight,
  });

  @override
  State<SqlChatField> createState() => _SqlChatFieldState();
}

class _SqlChatFieldState extends State<SqlChatField> {
  static const _copyFeedbackDuration = Duration(seconds: 2);

  bool _copied = false;

  Widget _buildQuerySection(BuildContext context) {
    final content = Padding(
      padding:
          widget.contentPadding ??
          const EdgeInsets.fromLTRB(
            kSpacingSmall,
            kIconButtonSizeSmall,
            kSpacingSmall,
            kSpacingTiny,
          ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SelectableText.rich(
          _cachedSqlHighlightSpan(
            widget.dbType.dialectType,
            widget.codes,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
          ),
        ),
      ),
    );
    final maxHeight = widget.maxHeight;
    if (maxHeight == null) return content;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(child: content),
    );
  }

  Widget _buildActionButtons(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        RectangleIconButton.small(
          tooltip: AppLocalizations.of(context)!.button_tooltip_copy_sql,
          icon: _copied ? Icons.done : Icons.content_paste,
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: widget.codes));
            if (!mounted) return;
            setState(() => _copied = true);
            await Future.delayed(_copyFeedbackDuration);
            if (mounted) {
              setState(() => _copied = false);
            }
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final actionPadding = (widget.actionPadding ?? const EdgeInsets.all(kSpacingSmall)).resolve(
      Directionality.of(context),
    );
    final container = Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      child: Stack(
        children: [
          if (widget.codes.isNotEmpty) _buildQuerySection(context),
          Positioned(
            top: actionPadding.top,
            right: actionPadding.right,
            child: _buildActionButtons(context),
          ),
        ],
      ),
    );
    if (!widget.topSpacing) return container;
    return Padding(
      padding: const EdgeInsets.only(top: kSpacingSmall),
      child: container,
    );
  }
}
