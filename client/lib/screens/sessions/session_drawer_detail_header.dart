import 'package:client/widgets/button.dart';
import 'package:client/widgets/const.dart';
import 'package:flutter/material.dart';

/// 右侧栏详情区标题栏，元数据详情与 SQL 结果详情共用，避免切换时布局抖动。
class SessionDrawerDetailHeader extends StatelessWidget {
  final Widget leading;
  final String title;
  final Widget? subtitle;
  final List<Widget> actions;
  final String closeTooltip;
  final VoidCallback onClose;

  const SessionDrawerDetailHeader({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.actions = const [],
    required this.closeTooltip,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: bottomBarHeight + kSpacingTiny + kDividerThickness, // 与 SQL Result 标题栏整体高度对齐
      padding: const EdgeInsets.symmetric(horizontal: kSpacingSmall),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.dividerColor),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: kIconSizeSmall,
            height: kIconSizeSmall,
            child: Center(child: leading),
          ),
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
                if (subtitle != null) ...[
                  const SizedBox(width: kSpacingTiny),
                  subtitle!,
                ],
              ],
            ),
          ),
          ...actions,
          RectangleIconButton.small(
            tooltip: closeTooltip,
            icon: Icons.close,
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}
