import 'package:client/models/ai_chat.dart';
import 'package:client/services/ai/sessions.dart';
import 'package:client/services/ai/widget.dart';
import 'package:client/widgets/const.dart';
import 'package:dynamic_widget/dynamic_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Renders one AI generated meta-UI widget directly inside the chat message
/// flow. Interactive buttons send an action back to the model.
class AIChatWidgetCard extends ConsumerWidget {
  final AIChatSessionId sessionId;
  final Map<String, Object?> meta;
  final bool busy;

  const AIChatWidgetCard({
    super.key,
    required this.sessionId,
    required this.meta,
    required this.busy,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final widgetId = widgetIdOfMeta(meta);
    return Padding(
      padding: const EdgeInsets.only(bottom: kSpacingMedium),
      child: DynamicWidgetView(
        key: ValueKey('ai-widget-$widgetId'),
        meta: meta,
        enabled: !busy && widgetId.isNotEmpty,
        onAction: (action) {
          if (busy || widgetId.isEmpty) return;
          ref
              .read(aIChatSessionServiceProvider.notifier)
              .sendWidgetAction(
                sessionId,
                widgetId,
                action,
              );
        },
      ),
    );
  }
}
