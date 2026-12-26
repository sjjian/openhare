import 'dart:math' as math;

import 'package:client/widgets/const.dart';
import 'package:flutter/material.dart';

/// 通用浮窗容器：对齐输入框宽度，位于输入框上方。
///
/// 只负责视觉外壳与高度约束，内容由调用方提供（例如 @ 补全、ask 提问）。
class FloatingPanel extends StatelessWidget {
  final Widget child;
  final double maxHeight;

  const FloatingPanel({
    super.key,
    required this.child,
    this.maxHeight = 420,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: 0.12),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: child,
        ),
      ),
    );
  }
}

/// 将 [FloatingPanel] 锚定在 [anchorKey] 上方并与其左右对齐。
///
/// 通过 [CompositedTransformFollower] 跟随输入框位置变化，宽度始终等于锚点宽度。
class FloatingPanelOverlay extends StatelessWidget {
  final LayerLink link;
  final GlobalKey anchorKey;
  final Widget child;
  final double gap;
  final double maxPanelHeight;

  /// 点击浮窗外部时触发，通常用于关闭 @ 补全等可取消的浮窗。
  /// 为 null 表示外部点击不关闭浮窗（例如等待用户回答的 ask 浮窗）。
  final VoidCallback? onDismiss;

  const FloatingPanelOverlay({
    super.key,
    required this.link,
    required this.anchorKey,
    required this.child,
    this.gap = kSpacingTiny,
    this.maxPanelHeight = 420,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final anchorContext = anchorKey.currentContext;
    final box = anchorContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return const SizedBox.shrink();

    final anchorTopLeft = box.localToGlobal(Offset.zero);
    final width = box.size.width;
    final availableAbove = anchorTopLeft.dy - gap - 8;
    final maxHeight = math.min(maxPanelHeight, math.max(120.0, availableAbove));

    final panel = CompositedTransformFollower(
      link: link,
      showWhenUnlinked: false,
      targetAnchor: Alignment.topLeft,
      followerAnchor: Alignment.bottomLeft,
      offset: Offset(0, -gap),
      child: SizedBox(
        width: width,
        child: FloatingPanel(
          maxHeight: maxHeight,
          child: child,
        ),
      ),
    );

    return Stack(
      children: [
        Positioned.fill(
          child: onDismiss == null
              ? const IgnorePointer(child: SizedBox.expand())
              : GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: onDismiss,
                ),
        ),
        Positioned(
          left: 0,
          top: 0,
          child: panel,
        ),
      ],
    );
  }
}
