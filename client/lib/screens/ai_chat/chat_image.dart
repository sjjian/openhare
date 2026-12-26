import 'dart:typed_data';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/l10n/app_localizations.dart';
import 'package:client/widgets/const.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

String _imageMimeFor(String? extension, String name) {
  final ext = (extension ?? name.split('.').last).toLowerCase();
  return switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    'bmp' => 'image/bmp',
    _ => 'image/png',
  };
}

/// Picks images from disk as UI pending attachments.
Future<List<LlmImage>> pickChatImages(
  BuildContext context, {
  required bool vision,
}) async {
  if (!vision) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.ai_chat_vision_required)),
    );
    return const [];
  }
  final result = await FilePicker.platform.pickFiles(
    type: FileType.image,
    allowMultiple: true,
    withData: true,
  );
  if (result == null) return const [];
  final images = <LlmImage>[];
  for (final file in result.files) {
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) continue;
    images.add(
      LlmImage(
        id: const Uuid().v4(),
        mime: _imageMimeFor(file.extension, file.name),
        bytes: Uint8List.fromList(bytes),
      ),
    );
  }
  return images;
}

class ChatImageThumbnail extends StatelessWidget {
  final LlmImage image;
  final double size;
  final VoidCallback? onRemove;

  const ChatImageThumbnail({
    super.key,
    required this.image,
    this.size = 96,
    this.onRemove,
  });

  void _preview(BuildContext context, Uint8List bytes) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(kSpacingLarge),
        child: GestureDetector(
          onTap: () => Navigator.of(context).pop(),
          child: InteractiveViewer(
            child: Image.memory(bytes, fit: BoxFit.contain),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bytes = image.bytes;
    final hasBytes = bytes != null && bytes.isNotEmpty;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: hasBytes
                  ? InkWell(
                      onTap: () => _preview(context, bytes),
                      child: Image.memory(bytes, fit: BoxFit.cover),
                    )
                  : const Center(child: Icon(Icons.image_not_supported_outlined)),
            ),
          ),
          if (onRemove != null)
            Positioned(
              right: -8,
              top: -8,
              child: Material(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onRemove,
                  child: Tooltip(
                    message: AppLocalizations.of(context)!.ai_chat_remove_image,
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        Icons.close,
                        size: 14,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class MessageImagesRow extends StatelessWidget {
  final List<LlmImage> images;
  final double size;

  const MessageImagesRow({super.key, required this.images, this.size = 120});

  @override
  Widget build(BuildContext context) {
    if (images.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: kSpacingSmall,
      runSpacing: kSpacingSmall,
      children: [
        for (final image in images) ChatImageThumbnail(image: image, size: size),
      ],
    );
  }
}
