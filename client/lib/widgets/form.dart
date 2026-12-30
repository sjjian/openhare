import 'package:client/l10n/app_localizations.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/menu.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

abstract final class FormFieldValidators {
  static String? requiredValue(BuildContext context, String? value) {
    if (value == null || value.isEmpty) {
      return AppLocalizations.of(context)!.field_val_msg_value_reqiured;
    }
    return null;
  }
}

/// 紧凑输入框的容器背景样式，用于非 TextField 的只读字段/代码块。
BoxDecoration denseFieldBoxDecoration(BuildContext context) {
  final cs = Theme.of(context).colorScheme;
  return BoxDecoration(
    color: cs.surfaceContainerLow,
    borderRadius: BorderRadius.circular(4),
    border: Border.all(color: cs.outlineVariant),
  );
}

/// 管理 Tracked field 子树内的校验状态与 [GlobalKey] 注册（非 [TextEditingController]）。
class TrackedFormValidationController extends ChangeNotifier {
  final Map<String, GlobalKey<FormFieldState>> _lazyFormFieldKeys = {};
  final Set<String> _invalidFieldNames = {};

  /// 当前校验未通过的 [fieldName] 集合；分组对应关系由业务层自行维护。
  Set<String> get invalidFieldNames => Set.unmodifiable(_invalidFieldNames);

  GlobalKey<FormFieldState> _formFieldKey(String fieldName) {
    return _lazyFormFieldKeys.putIfAbsent(fieldName, () => GlobalKey<FormFieldState>());
  }

  void _reportField(String fieldName, bool valid) {
    if (valid) {
      if (_invalidFieldNames.remove(fieldName)) {
        notifyListeners();
      }
      return;
    }
    if (_invalidFieldNames.add(fieldName)) {
      notifyListeners();
    }
  }

  bool validate() {
    var ok = true;
    _invalidFieldNames.clear();
    for (final entry in _lazyFormFieldKeys.entries) {
      final state = entry.value.currentState;
      if (state == null) {
        continue;
      }
      if (state.validate() != true) {
        ok = false;
        _invalidFieldNames.add(entry.key);
      }
    }
    notifyListeners();
    return ok;
  }

  void clearInvalidFields() {
    if (_invalidFieldNames.isEmpty) {
      return;
    }
    _invalidFieldNames.clear();
    notifyListeners();
  }

  /// 按字段名重新校验（条件显隐/只读切换后清掉陈旧错误）。
  void revalidateFields(Iterable<String> fieldNames) {
    for (final name in fieldNames) {
      final state = _lazyFormFieldKeys[name]?.currentState;
      if (state != null) {
        _reportField(name, state.validate() == true);
      } else {
        _reportField(name, true);
      }
    }
  }
}

/// 字段元数据与校验；由 [TrackedFormFieldWidget] 提供实现。
mixin TrackedFieldMixin {
  TrackedFormValidationController get validationController;

  String get fieldName;
  bool get isRequired;
  FormFieldValidator? get validator;

  FormFieldValidator? resolveValidator(BuildContext context) {
    FormFieldValidator? chain;
    if (isRequired) {
      chain = (value) => FormFieldValidators.requiredValue(context, value);
    }
    final inner = validator;
    if (inner != null) {
      final prev = chain;
      chain = (value) {
        if (prev != null) {
          final e = prev(value);
          if (e != null) {
            return e;
          }
        }
        return inner(value);
      };
    }
    final combined = chain;
    if (combined == null) {
      return null;
    }
    final form = validationController;
    return (value) {
      final err = combined(value);
      form._reportField(fieldName, err == null);
      return err;
    };
  }
}

/// 无状态 field 公共元数据；子类用 `super.fieldName` 等转发，不必重复声明字段。
abstract class TrackedFormFieldWidget extends StatelessWidget with TrackedFieldMixin {
  const TrackedFormFieldWidget({
    super.key,
    required this.validationController,
    required this.fieldName,
    this.validator,
    this.isRequired = false,
  });

  @override
  final TrackedFormValidationController validationController;
  @override
  final String fieldName;
  @override
  final bool isRequired;
  @override
  final FormFieldValidator? validator;
}

class TrackedTextFormField extends TrackedFormFieldWidget {
  const TrackedTextFormField({
    super.key,
    required super.validationController,
    required super.fieldName,
    super.validator,
    super.isRequired = false,
    required this.label,
    required this.controller,
    this.readOnly = false,
    this.obscureText = false,
    this.suffixIcon,
    this.suffixIconBuilder,
    this.contentPadding,
    this.minHeight = 0,
    this.hideLabel = false,
    this.hintText,
    this.maxLength,
    this.maxLines = 1,
    this.keyboardType,
    this.onChanged,
    this.onTap,
    this.suffixText,
    this.helperText,
    this.helperStyle,
    this.subtitle,
    this.labelWidth = 148,
    this.labelIcon,
    this.labelIconColor,
  });

  final String label;
  final TextEditingController controller;
  final bool readOnly;
  final bool obscureText;
  final Widget? suffixIcon;
  final Widget Function(BuildContext context)? suffixIconBuilder;
  final EdgeInsetsGeometry? contentPadding;
  final double minHeight;
  final bool hideLabel;
  final String? hintText;
  final int? maxLength;
  final int maxLines;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onTap;
  final String? suffixText;
  final String? helperText;
  final TextStyle? helperStyle;
  final String? subtitle;
  final double labelWidth;
  final IconData? labelIcon;
  final Color? labelIconColor;

  Widget? buildSuffix(BuildContext context) => suffixIcon ?? suffixIconBuilder?.call(context);

  /// 紧凑输入框装饰（标签由左侧 [labeledRow] 承担）。
  static InputDecoration denseInputDecoration(
    BuildContext context, {
    EdgeInsetsGeometry? contentPadding,
    String? helperText,
    TextStyle? helperStyle,
    String? hintText,
    Widget? suffixIcon,
    String? suffixText,
  }) {
    final cs = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(4);
    final enabledBorder = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: cs.outlineVariant),
    );
    final focusedBorder = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: cs.primary),
    );
    final errorBorder = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: cs.error),
    );
    return InputDecoration(
      isDense: true,
      isCollapsed: false,
      filled: true,
      fillColor: cs.surfaceContainerLow,
      hintText: hintText,
      contentPadding: contentPadding,
      helperText: helperText,
      helperStyle: helperStyle,
      suffixIcon: suffixIcon,
      suffixText: suffixText,
      border: enabledBorder,
      enabledBorder: enabledBorder,
      focusedBorder: focusedBorder,
      errorBorder: errorBorder,
      focusedErrorBorder: errorBorder,
    );
  }

  static Widget labeledRow({
    required BuildContext context,
    required String label,
    required bool isRequired,
    required Widget child,
    CrossAxisAlignment crossAxisAlignment = CrossAxisAlignment.center,
    String? subtitle,
    double labelWidth = 148,
    IconData? labelIcon,
    Color? labelIconColor,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: crossAxisAlignment,
        children: [
          SizedBox(
            width: labelWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: kSpacingSmall),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                        height: 1.2,
                      ),
                      children: [
                        if (labelIcon != null)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: Icon(labelIcon, size: 14, color: labelIconColor ?? cs.onSurfaceVariant),
                            ),
                          ),
                        TextSpan(text: label),
                        if (isRequired)
                          TextSpan(
                            text: ' *',
                            style: TextStyle(color: cs.error),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (subtitle != null && subtitle.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                          height: 1.2,
                        ),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final field = TextFormField(
      key: validationController._formFieldKey(fieldName),
      enabled: !readOnly,
      readOnly: readOnly,
      obscureText: obscureText,
      maxLength: maxLength,
      maxLines: maxLines,
      keyboardType: keyboardType,
      autovalidateMode: AutovalidateMode.onUnfocus,
      controller: controller,
      validator: resolveValidator(context),
      onChanged: onChanged,
      onTap: onTap,
      style: Theme.of(context).textTheme.bodyMedium,
      decoration: denseInputDecoration(
        context,
        contentPadding: contentPadding,
        hintText: hintText,
        helperText: helperText,
        helperStyle: helperStyle,
        suffixIcon: buildSuffix(context),
        suffixText: suffixText,
      ),
    );
    final multiline = maxLines > 1;
    final row = hideLabel
        ? field
        : labeledRow(
            context: context,
            label: label,
            isRequired: isRequired,
            subtitle: subtitle,
            labelWidth: labelWidth,
            labelIcon: labelIcon,
            labelIconColor: labelIconColor,
            crossAxisAlignment: multiline ? CrossAxisAlignment.start : CrossAxisAlignment.center,
            child: field,
          );
    if (minHeight <= 0) {
      return row;
    }
    return Container(
      constraints: BoxConstraints(minHeight: minHeight),
      alignment: Alignment.centerLeft,
      child: row,
    );
  }
}

class TrackedPasswordFormField extends TrackedTextFormField {
  const TrackedPasswordFormField({
    super.key,
    required super.validationController,
    required super.fieldName,
    super.validator,
    required super.label,
    super.isRequired,
    required super.controller,
    super.suffixIcon,
    super.suffixIconBuilder,
    super.contentPadding,
    super.minHeight,
    super.readOnly,
  }) : super(obscureText: true);
}

class TrackedDescFormField extends TrackedTextFormField {
  const TrackedDescFormField({
    super.key,
    required super.validationController,
    required super.fieldName,
    super.validator,
    required super.label,
    super.isRequired,
    required super.controller,
    super.readOnly,
  }) : super(
         maxLength: 100,
         maxLines: 2,
         minHeight: 100,
         contentPadding: const EdgeInsets.all(kSpacingSmall),
       );
}

class TrackedFilePathFormField extends TrackedTextFormField {
  const TrackedFilePathFormField({
    super.key,
    required super.validationController,
    required super.fieldName,
    super.validator,
    super.isRequired,
    required super.label,
    required super.controller,
    required this.pickTooltip,
    this.allowedExtensions = const ['db', 'sqlite', 'sqlite3', 'duckdb'],
    super.readOnly,
  });

  final String pickTooltip;
  final List<String> allowedExtensions;

  Future<void> _pickFile(BuildContext context) async {
    final currentPath = controller.text.trim();
    final result = await FilePicker.platform.pickFiles(
      initialDirectory: currentPath.isNotEmpty ? p.dirname(currentPath) : null,
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
    );
    if (!context.mounted) {
      return;
    }
    final files = result?.files;
    final filePath = (files != null && files.isNotEmpty) ? files.first.path : null;
    if (filePath != null && filePath.isNotEmpty) {
      controller.text = filePath;
      validationController._formFieldKey(fieldName).currentState?.validate();
    }
  }

  @override
  Widget? buildSuffix(BuildContext context) {
    if (readOnly) {
      return null;
    }
    return RectangleIconButton(
      size: kIconButtonSizeSmall,
      iconSize: kIconSizeSmall,
      padding: 6,
      icon: Icons.folder_open,
      tooltip: pickTooltip,
      iconColor: Theme.of(context).colorScheme.primary,
      onPressed: () => _pickFile(context),
    );
  }
}

class TrackedEnumFormField extends TrackedFormFieldWidget {
  const TrackedEnumFormField({
    super.key,
    required super.validationController,
    required super.fieldName,
    super.validator,
    super.isRequired = false,
    required this.label,
    required this.controller,
    required this.enumValues,
    this.labels,
    this.defaultValue,
    this.helperText,
    this.readOnly = false,
    this.hideLabel = false,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final List<String> enumValues;
  final Map<String, String>? labels;
  final String? defaultValue;
  final String? helperText;
  final bool readOnly;
  final bool hideLabel;
  final ValueChanged<String>? onChanged;

  static String _labelFor(Map<String, String>? labels, String value) => labels?[value] ?? value;

  static String _effectiveValue(List<String> opts, String current, String? defaultValue) {
    if (opts.isEmpty) {
      return current;
    }
    if (opts.contains(current)) {
      return current;
    }
    if (defaultValue != null && opts.contains(defaultValue)) {
      return defaultValue;
    }
    return opts.first;
  }

  static InputDecoration _fieldDecoration(
    BuildContext context,
    FormFieldState<String> fieldState, {
    String? helperText,
  }) {
    final base = TrackedTextFormField.denseInputDecoration(context, helperText: helperText);
    if (!fieldState.hasError) {
      return base;
    }
    return base.copyWith(errorText: fieldState.errorText);
  }

  @override
  Widget build(BuildContext context) {
    final opts = enumValues;
    final effective = _effectiveValue(opts, controller.text, defaultValue);
    if (controller.text != effective) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) {
          return;
        }
        if (controller.text != effective) {
          controller.text = effective;
        }
      });
    }
    final form = validationController;
    final theme = Theme.of(context);

    const itemHeight = 40.0;
    final menuMaxHeight = opts.length * itemHeight + kSpacingSmall * 2;
    final cappedMenuHeight = menuMaxHeight > 280 ? 280.0 : menuMaxHeight;

    final field = FormField<String>(
      key: form._formFieldKey(fieldName),
      initialValue: effective,
      autovalidateMode: AutovalidateMode.onUnfocus,
      validator: resolveValidator(context),
      builder: (fieldState) {
        final display = _effectiveValue(opts, controller.text, defaultValue);
        if (fieldState.value != display) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted) {
              return;
            }
            fieldState.didChange(display);
          });
        }

        if (readOnly) {
          return InputDecorator(
            decoration: _fieldDecoration(context, fieldState, helperText: helperText).copyWith(enabled: false),
            isEmpty: false,
            child: Text(
              _labelFor(labels, display),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          );
        }

        return OverlaySelectField<String>(
          value: display,
          options: [
            for (final e in opts) SelectFieldOption(value: e, label: _labelFor(labels, e)),
          ],
          onChanged: (e) {
            controller.text = e;
            fieldState.didChange(e);
            onChanged?.call(e);
          },
          decoration: _fieldDecoration(context, fieldState, helperText: helperText),
          maxHeight: cappedMenuHeight,
        );
      },
    );

    if (hideLabel) {
      return field;
    }
    return TrackedTextFormField.labeledRow(
      context: context,
      label: label,
      isRequired: isRequired,
      child: field,
    );
  }
}

const double kOverlayMenuItemHeight = 40;
const double kOverlayMenuMaxHeight = 280;

class SelectFieldOption<T> {
  const SelectFieldOption({required this.value, required this.label});

  final T value;
  final String label;
}

/// 下拉菜单项的统一内容样式，供 `OverlaySelectField` 和自定义下拉共用。
class OverlaySelectOptionTile extends StatelessWidget {
  const OverlaySelectOptionTile({
    super.key,
    required this.label,
    required this.selected,
  });

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    // 与 InputDecorator 的 OutlineInputBorder 内容区左右内边距一致，
    // 菜单面板自身有边框，所以菜单项内边距略小于内容区。
    const horizontalPadding = kSpacingSmall + kSpacingTiny;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                color: selected ? cs.primary : null,
              ),
            ),
          ),
          if (selected) Icon(Icons.check, size: kIconSizeMedium, color: cs.primary),
        ],
      ),
    );
  }
}

/// 通用下拉选择字段：基于 [OverlayMenu] 的交互，供表单和弹窗共用。
class OverlaySelectField<T> extends StatelessWidget {
  const OverlaySelectField({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    required this.decoration,
    this.maxHeight = kOverlayMenuMaxHeight,
    this.maxWidth = 400,
    this.itemHeight = kOverlayMenuItemHeight,
    this.menuSpacing = kSpacingTiny,
    this.alignmentInset = EdgeInsets.zero,
  });

  final T value;
  final List<SelectFieldOption<T>> options;
  final ValueChanged<T>? onChanged;
  final InputDecoration decoration;
  final double maxHeight;
  final double maxWidth;
  final double itemHeight;
  final double menuSpacing;
  final EdgeInsetsGeometry alignmentInset;

  SelectFieldOption<T>? get _selected {
    for (final option in options) {
      if (option.value == value) {
        return option;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final selected = _selected;
    final enabled = onChanged != null && options.isNotEmpty;
    final menuContentHeight = options.length * itemHeight + kSpacingSmall * 2;
    final cappedMenuHeight = menuContentHeight > maxHeight ? maxHeight : menuContentHeight;

    final content = Row(
      children: [
        Expanded(
          child: Text(
            selected?.label ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium,
          ),
        ),
        Icon(Icons.expand_more, size: kIconSizeMedium, color: cs.onSurfaceVariant),
      ],
    );

    final field = InputDecorator(
      decoration: enabled ? decoration : decoration.copyWith(enabled: false),
      isEmpty: false,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: content,
      ),
    );
    if (!enabled) {
      return field;
    }
    return OverlayMenu(
      alignmentInset: alignmentInset,
      matchTargetWidth: true,
      maxWidth: maxWidth,
      maxHeight: cappedMenuHeight,
      spacing: menuSpacing,
      header: const OverlayMenuHeader(height: kSpacingSmall, child: SizedBox.shrink()),
      footer: const OverlayMenuFooter(height: kSpacingSmall, child: SizedBox.shrink()),
      tabs: [
        for (final option in options)
          OverlayMenuItem(
            height: itemHeight,
            onTabSelected: () => onChanged!(option.value),
            child: OverlaySelectOptionTile(
              label: option.label,
              selected: option.value == value,
            ),
          ),
      ],
      child: field,
    );
  }
}

class TrackedHostPortFields extends StatelessWidget {
  const TrackedHostPortFields({
    super.key,
    required this.validationController,
    required this.hostFieldName,
    required this.hostController,
    this.hostValidator,
    required this.hostLabel,
    this.hostRequired = false,
    required this.portFieldName,
    required this.portController,
    this.portValidator,
    required this.portLabel,
    this.portRequired = false,
    this.readOnly = false,
  });

  final TrackedFormValidationController validationController;
  final String hostFieldName;
  final TextEditingController hostController;
  final FormFieldValidator? hostValidator;
  final String hostLabel;
  final bool hostRequired;
  final String portFieldName;
  final TextEditingController portController;
  final FormFieldValidator? portValidator;
  final String portLabel;
  final bool portRequired;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final hostField = TrackedTextFormField(
      validationController: validationController,
      fieldName: hostFieldName,
      validator: hostValidator,
      label: hostLabel,
      isRequired: hostRequired,
      controller: hostController,
      readOnly: readOnly,
      hideLabel: true,
      hintText: hostLabel,
    );
    return TrackedTextFormField.labeledRow(
      context: context,
      label: hostLabel,
      isRequired: hostRequired || portRequired,
      crossAxisAlignment: CrossAxisAlignment.start,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: hostField),
          const SizedBox(width: kSpacingTiny),
          SizedBox(
            width: 96,
            child: TrackedTextFormField(
              validationController: validationController,
              fieldName: portFieldName,
              validator: portValidator,
              label: portLabel,
              isRequired: portRequired,
              controller: portController,
              readOnly: readOnly,
              hideLabel: true,
              hintText: portLabel,
            ),
          ),
        ],
      ),
    );
  }
}

class TrackedSwitchFormField extends TrackedFormFieldWidget {
  const TrackedSwitchFormField({
    super.key,
    required super.validationController,
    required super.fieldName,
    super.validator,
    super.isRequired = false,
    required this.label,
    this.subtitle,
    this.labelWidth = 148,
    this.labelIcon,
    this.labelIconColor,
    required this.controller,
    this.revalidateFieldNamesOnChange,
    this.onChanged,
  });

  final String label;
  final String? subtitle;
  final double labelWidth;
  final IconData? labelIcon;
  final Color? labelIconColor;
  final TextEditingController controller;
  final List<String>? revalidateFieldNamesOnChange;
  final ValueChanged<bool>? onChanged;

  static bool _parseEnabled(String value) => value.trim().toLowerCase() == "true";

  void _setValue(
    BuildContext context,
    FormFieldState<String> state,
    TrackedFormValidationController form,
    bool value,
  ) {
    controller.text = value ? "true" : "false";
    state.didChange(controller.text);
    form._reportField(fieldName, true);
    onChanged?.call(value);
    if (value) {
      return;
    }
    final names = revalidateFieldNamesOnChange;
    if (names == null || names.isEmpty) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) {
        return;
      }
      form.revalidateFields(names);
    });
  }

  @override
  Widget build(BuildContext context) {
    final form = validationController;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final enabled = _parseEnabled(controller.text);
        return FormField<String>(
          key: form._formFieldKey(fieldName),
          initialValue: controller.text,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          validator: resolveValidator(context),
          builder: (state) {
            return TrackedTextFormField.labeledRow(
              context: context,
              label: label,
              isRequired: isRequired,
              subtitle: subtitle,
              labelWidth: labelWidth,
              labelIcon: labelIcon,
              labelIconColor: labelIconColor,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 36,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Switch(
                        value: enabled,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onChanged: (value) => _setValue(context, state, form, value),
                      ),
                    ),
                  ),
                  if (state.hasError && state.errorText != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        state.errorText!,
                        style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
