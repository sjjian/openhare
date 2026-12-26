import 'package:ai_agent/ai_agent.dart';
import 'package:client/screens/ai_chat/chat_image.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/mention_text.dart';
import 'package:flutter/material.dart';

class UserMessage extends StatelessWidget {
  final AgentUserMessage message;

  const UserMessage({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final images = message.images;
    return Padding(
      padding: const EdgeInsets.only(bottom: kSpacingSmall, top: kSpacingSmall),
      child: Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Container(
            padding: const EdgeInsets.all(kSpacingSmall),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.secondaryContainer, // 用户消息卡片背景颜色
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(context).colorScheme.outline, // 用户消息卡片边框颜色
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (message.text.isNotEmpty)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 300),
                    child: SingleChildScrollView(
                      child: MentionTextField(
                        controller: MentionTextEditingController(text: message.text),
                        style: Theme.of(context).textTheme.bodyMedium,
                        readOnly: true,
                      ),
                    ),
                  ),
                if (images.isNotEmpty) ...[
                  if (message.text.isNotEmpty) const SizedBox(height: kSpacingSmall),
                  MessageImagesRow(images: images, size: 100),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
