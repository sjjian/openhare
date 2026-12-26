import 'package:meta/meta.dart';

import 'provider.dart';
import 'tools.dart';

/// One tool call waiting for a decision, with the tool it resolved to.
@immutable
class PendingToolCall {
  const PendingToolCall({required this.call, required this.tool});

  final LlmToolCall call;
  final AgentTool tool;

  String get arguments => call.arguments;
}

/// A set of tool calls waiting for the user to approve them.
@immutable
class PendingChangeSet {
  const PendingChangeSet({required this.items});

  final List<PendingToolCall> items;

  List<LlmToolCall> get calls => [for (final item in items) item.call];

  bool get isEmpty => items.isEmpty;

  bool get isNotEmpty => items.isNotEmpty;

  String get title => items.length == 1 ? 'Allow ${items.first.call.name}?' : 'Allow ${items.length} actions?';

  /// Generic summary. Host UIs normally render their own risk-aware cards.
  List<String> get groupedTitles => [
    for (final item in items)
      '${item.call.name} ${item.arguments.length > 120 ? '${item.arguments.substring(0, 120)}…' : item.arguments}'
          .trim(),
  ];
}

/// Decides whether a tool call may run unattended.
///
/// By default read-only tools run and everything else waits for a card.
class ApprovalPolicy {
  const ApprovalPolicy({this.decider, this.autoApprove = false});

  /// Custom decision hook. When omitted, [AgentTool.riskFor] is used.
  final bool Function(AgentTool tool, String argumentsJson)? decider;

  /// When true, even risky tools run without asking.
  final bool autoApprove;

  bool requiresApproval(AgentTool tool, [String argumentsJson = '{}']) {
    if (autoApprove) return false;
    final custom = decider;
    if (custom != null) return custom(tool, argumentsJson);
    return tool.riskFor(argumentsJson) != ToolRisk.readOnly;
  }

  /// Groups [calls] that need a decision. Empty when everything may run.
  PendingChangeSet? pendingOf(List<LlmToolCall> calls, Map<String, AgentTool> tools) {
    final pending = <PendingToolCall>[];
    for (final call in calls) {
      final tool = tools[call.name];
      if (tool == null) continue;
      if (!requiresApproval(tool, call.arguments)) continue;
      pending.add(PendingToolCall(call: call, tool: tool));
    }
    if (pending.isEmpty) return null;
    return PendingChangeSet(items: pending);
  }
}

/// Asks the host whether a pending change set may proceed.
typedef ApprovalAsker = Future<bool> Function(PendingChangeSet pending);
