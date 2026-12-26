import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_chat_tools.dart';
import 'package:client/services/ai/tools.dart';
import 'package:dynamic_widget/dynamic_widget.dart';
import 'package:uuid/uuid.dart';

class AIChatWidgetDisplay {
  const AIChatWidgetDisplay({
    this.byOwnerMessageIndex = const {},
    this.hiddenUpdateMessageIndices = const {},
  });

  /// Owner message index -> latest meta JSON for that widget id.
  final Map<int, Map<String, Object?>> byOwnerMessageIndex;

  /// Later show_widget tool messages that only update an earlier widget.
  final Set<int> hiddenUpdateMessageIndices;
}

String widgetIdOfMeta(Map<String, Object?> meta) => '${meta['widgetId'] ?? ''}'.trim();

/// Validates a show_widget tool argument object and returns the normalized input model.
ShowWidgetToolInputModel parseAndNormalizeWidgetInput(Map<String, Object?> args) {
  try {
    final encoded = jsonEncode(args);
    if (utf8.encode(encoded).length > kAIChatWidgetMaxPayloadBytes) {
      throw const DynamicWidgetValidationException(
        'Widget payload is too large (max 256KB).',
      );
    }
  } catch (error) {
    if (error is DynamicWidgetValidationException) rethrow;
    throw DynamicWidgetValidationException(
      'Widget payload must be JSON-serializable: $error',
    );
  }

  final rawId = args['widgetId'];
  String widgetId;
  if (rawId == null || (rawId is String && rawId.trim().isEmpty)) {
    widgetId = 'widget-${const Uuid().v4()}';
  } else if (rawId is String) {
    widgetId = rawId.trim();
  } else {
    throw const DynamicWidgetValidationException(
      '"widgetId" must be a string.',
      path: 'widgetId',
    );
  }
  if (widgetId.length > 120) {
    throw const DynamicWidgetValidationException(
      '"widgetId" is too long (max 120 characters).',
      path: 'widgetId',
    );
  }

  final rawTitle = args['title'];
  if (rawTitle != null && rawTitle is! String) {
    throw const DynamicWidgetValidationException(
      'Widget title must be a string.',
      path: 'title',
    );
  }
  final rawRoot = args['root'];
  final root = asStringKeyMap(rawRoot);
  if (root == null) {
    throw const DynamicWidgetValidationException(
      '"root" is required and must be an object.',
      path: 'root',
    );
  }

  final title = rawTitle is String && rawTitle.trim().isNotEmpty ? rawTitle.trim() : null;
  final meta = <String, Object?>{
    'widgetId': widgetId,
    if (title != null) 'title': title,
    'root': root,
  };
  DynamicWidgetValidator.validateMeta(meta, registry: defaultDynamicWidgetRegistry);
  return ShowWidgetToolInputModel(widgetId: widgetId, title: title, root: root);
}

/// Replays show_widget meta JSON documents in visible message order.
AIChatWidgetDisplay resolveWidgetDisplay(List<AgentMessage> messages) {
  final owners = <String, int>{};
  final latest = <String, Map<String, Object?>>{};
  final hiddenUpdates = <int>{};
  for (var i = 0; i < messages.length; i++) {
    final message = messages[i];
    if (message is! AgentToolMessage) continue;
    final result = message.toolResult;
    if (result == null || result.kind != showWidgetToolName) continue;
    final ShowWidgetToolOutputModel output;
    try {
      final decoded = jsonDecode(result.data);
      if (decoded is! Map) continue;
      output = ShowWidgetToolOutputModel.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      continue;
    }
    final widget = output.widget;
    if (widget == null) continue;
    final id = widgetIdOfMeta(widget);
    if (id.isEmpty) continue;
    if (!owners.containsKey(id)) {
      owners[id] = i;
    } else {
      hiddenUpdates.add(i);
    }
    latest[id] = widget;
  }
  final byOwner = <int, Map<String, Object?>>{};
  for (final entry in owners.entries) {
    final meta = latest[entry.key];
    if (meta != null) byOwner[entry.value] = meta;
  }
  return AIChatWidgetDisplay(
    byOwnerMessageIndex: byOwner,
    hiddenUpdateMessageIndices: hiddenUpdates,
  );
}
