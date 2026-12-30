import 'package:client/widgets/const.dart';
import 'package:flutter/material.dart';

/// 输入框上方浮窗（ask、审批、上下文压缩、权限、@ 补全）共用的头部。
class AIPanelHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool danger;
  final Widget? trailing;

  const AIPanelHeader({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.danger = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: danger ? scheme.errorContainer : scheme.primaryContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Padding(
            padding: const EdgeInsets.all(kSpacingSmall),
            child: Icon(
              icon,
              size: kIconSizeMedium,
              color: danger ? scheme.onErrorContainer : scheme.onPrimaryContainer,
            ),
          ),
        ),
        const SizedBox(width: kSpacingSmall),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
              if (subtitle != null && subtitle!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: kSpacingSmall),
          trailing!,
        ],
      ],
    );
  }
}
