import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_tools.dart';
import 'package:dynamic_widget/dynamic_widget.dart';
import 'package:uuid/uuid.dart';

class AIWidgetDisplay {
  const AIWidgetDisplay({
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
    if (utf8.encode(encoded).length > kAIWidgetMaxPayloadBytes) {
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

Map<String, Object?>? _decodeWidgetArgs(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return {for (final entry in decoded.entries) '${entry.key}': entry.value};
    }
  } catch (_) {}
  return null;
}

/// Replays show_widget meta JSON documents in visible message order.
AIWidgetDisplay resolveWidgetDisplay(List<AgentMessage> messages) {
  final callById = <String, LlmToolCall>{};
  for (final message in messages) {
    if (message is AgentAssistantMessage) {
      for (final call in message.toolCalls) {
        if (call.id.isNotEmpty) callById[call.id] = call;
      }
    }
  }
  final owners = <String, int>{};
  final latest = <String, Map<String, Object?>>{};
  final hiddenUpdates = <int>{};
  for (var i = 0; i < messages.length; i++) {
    final message = messages[i];
    if (message is! AgentToolMessage) continue;
    final result = message.toolResult;
    if (result == null || result.kind != showWidgetToolName) continue;
    final ShowWidgetToolOutputModel output;
    Map<String, Object?>? widget;
    try {
      final decoded = jsonDecode(result.data);
      if (decoded is! Map) continue;
      final decodedMap = Map<String, Object?>.from(decoded);
      output = ShowWidgetToolOutputModel.fromJson(decodedMap);
      final legacyWidget = decodedMap['widget'];
      if (legacyWidget is Map) {
        widget = {for (final entry in legacyWidget.entries) '${entry.key}': entry.value};
      }
    } catch (_) {
      continue;
    }
    if (widget == null) {
      final call = message.toolCallId == null ? null : callById[message.toolCallId];
      final args = call == null ? null : _decodeWidgetArgs(call.arguments);
      if (args == null) continue;
      try {
        final normalized = parseAndNormalizeWidgetInput({
          ...args,
          if (output.widgetId != null && output.widgetId!.trim().isNotEmpty) 'widgetId': output.widgetId,
        });
        widget = {
          'widgetId': normalized.widgetId,
          if (normalized.title != null && normalized.title!.isNotEmpty) 'title': normalized.title,
          'root': normalized.root,
        };
      } catch (_) {
        continue;
      }
    }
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
  return AIWidgetDisplay(
    byOwnerMessageIndex: byOwner,
    hiddenUpdateMessageIndices: hiddenUpdates,
  );
}
