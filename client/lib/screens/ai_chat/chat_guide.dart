import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/settings.dart';
import 'package:client/services/settings/settings.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/empty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

// 未配置模型的引导页面
class AIChatGuide extends ConsumerWidget {
  const AIChatGuide({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return EmptyPage(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            AppLocalizations.of(context)!.ai_chat_guide_tip,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant), // 没有模型时显示的文字颜色
          ),
          const SizedBox(height: kSpacingSmall),
          LinkButton(
            text: AppLocalizations.of(context)!.ai_chat_guide_tip_add_model,
            onPressed: () {
              // 切换到模型设置tab
              ref.read(settingTabServiceProvider.notifier).setSelectedSettingType(SettingType.llmApi);
              GoRouter.of(context).go('/settings');
            },
          ),
        ],
      ),
    );
  }
}
