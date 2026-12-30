import 'dart:convert';

import 'package:client/l10n/app_localizations.dart';
import 'package:client/utils/file_type.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/data_type_icon.dart';
import 'package:db_driver/db_driver.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:re_editor/re_editor.dart';
import 'package:re_highlight/languages/json.dart';
import 'package:re_highlight/styles/atom-one-light.dart';

/// 右侧栏元数据树下方详情区中的 SQL 结果值展示。
class SessionDrawerSqlResultDetail extends StatelessWidget {
  final BaseQueryValue result;
  final BaseQueryColumn? column;
  final VoidCallback onClose;

  const SessionDrawerSqlResultDetail({
    super.key,
    required this.result,
    required this.column,
    required this.onClose,
  });

  Future<void> _copyValue() async {
    final text = result.getString();
    if (text == null) return;
    await Clipboard.setData(ClipboardData(text: text));
  }

  Widget _valueContent(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dataType = column?.dataType();
    if (dataType == DataType.blob) {
      final bytes = result.getBytes();
      final fileType = getFileType(bytes);
      if (fileType == FileType.gif || fileType == FileType.png || fileType == FileType.jpeg) {
        return _ImageValuePreview(bytes: Uint8List.fromList(bytes));
      }
      return _ValuePlaceholder(
        icon: Icons.data_object,
        label: l10n.sql_result_detail_binary(bytes.length),
      );
    }

    final raw = result.getString();
    if (raw == null) {
      return _ValuePlaceholder(
        label: l10n.sql_result_detail_null,
        monospace: true,
      );
    }
    if (raw.isEmpty) {
      return _ValuePlaceholder(label: l10n.sql_result_detail_empty);
    }
    if (dataType == DataType.json) {
      try {
        return ValueDisplayField(data: formatJson(raw), language: 'json');
      } on FormatException {
        return ValueDisplayField(data: raw);
      }
    }
    return ValueDisplayField(data: raw);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dataType = column?.dataType();
    final title = column?.name ?? l10n.sql_result_detail_title;
    final typeLabel = dataType?.name;
    final canCopy = result.getString() != null;

    return ColoredBox(
      color: scheme.surfaceContainerLowest, // 与元数据树背景一致
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: bottomBarHeight + kSpacingTiny + kDividerThickness, // 与 SQL Result 标题栏整体高度对齐
            padding: const EdgeInsets.symmetric(horizontal: kSpacingTiny),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: theme.dividerColor),
              ),
            ),
            child: Row(
              children: [
                if (dataType != null)
                  DataTypeIcon(type: dataType, size: kIconSizeSmall)
                else
                  Icon(Icons.grid_on, size: kIconSizeSmall, color: scheme.primary),
                const SizedBox(width: kSpacingTiny),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Tooltip(
                          message: title,
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                      ),
                      if (typeLabel != null) ...[
                        const SizedBox(width: kSpacingTiny),
                        Text(
                          typeLabel,
                          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
                RectangleIconButton.small(
                  tooltip: l10n.sql_result_detail_copy_value,
                  icon: Icons.copy_outlined,
                  onPressed: canCopy ? _copyValue : null,
                ),
                RectangleIconButton.small(
                  tooltip: l10n.sql_result_detail_close,
                  icon: Icons.close,
                  onPressed: onClose,
                ),
              ],
            ),
          ),
          Expanded(child: _valueContent(context)),
        ],
      ),
    );
  }
}

class _ValuePlaceholder extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool monospace;

  const _ValuePlaceholder({
    required this.label,
    this.icon,
    this.monospace = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(kSpacingSmall),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Icon(icon, size: kIconSizeSmall, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: kSpacingTiny),
          ],
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFamily: monospace ? 'monospace' : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ImageValuePreview extends StatelessWidget {
  final Uint8List bytes;

  const _ImageValuePreview({required this.bytes});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;
    return LayoutBuilder(
      builder: (context, constraints) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(kSpacingSmall),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  width: constraints.maxWidth - kSpacingSmall * 2,
                  height: constraints.maxHeight - kSpacingSmall * 2,
                  errorBuilder: (context, error, stackTrace) {
                    return SizedBox(
                      width: constraints.maxWidth - kSpacingSmall * 2,
                      height: constraints.maxHeight - kSpacingSmall * 2,
                      child: _ValuePlaceholder(label: l10n.sql_result_detail_binary(bytes.length)),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class ValueDisplayField extends StatefulWidget {
  final String data;
  final String? language;

  const ValueDisplayField({super.key, required this.data, this.language});

  static Map<String, CodeHighlightThemeMode> languages = {'json': CodeHighlightThemeMode(mode: langJson)};

  @override
  State<ValueDisplayField> createState() => _ValueDisplayFieldState();
}

class _ValueDisplayFieldState extends State<ValueDisplayField> {
  late final CodeLineEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = CodeLineEditingController();
    _controller.text = widget.data;
  }

  @override
  void didUpdateWidget(covariant ValueDisplayField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) {
      _controller.text = widget.data;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final language = widget.language;
    return CodeEditor(
      style: CodeEditorStyle(
        backgroundColor: Colors.transparent,
        codeTheme: language != null
            ? CodeHighlightTheme(
                languages: Map.from({language: ValueDisplayField.languages[language]}),
                theme: atomOneLightTheme,
              )
            : null,
      ),
      padding: const EdgeInsets.all(kSpacingSmall),
      controller: _controller,
      readOnly: true,
      wordWrap: false,
    );
  }
}

String formatJson(String jsonString) {
  final jsonMap = jsonDecode(jsonString);
  const encoder = JsonEncoder.withIndent('  ');
  return encoder.convert(jsonMap);
}
