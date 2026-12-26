import 'dart:convert';

import 'package:freezed_annotation/freezed_annotation.dart';

import 'provider.dart';

part 'tools.freezed.dart';
part 'tools.g.dart';

/// How dangerous a tool call is.
enum ToolRisk { readOnly, write, destructive }

/// Outcome status of one tool execution as seen by the host/UI.
enum ToolResultStatus { ok, failed, cancelled }

/// Strongly typed, product-agnostic tool result envelope.
///
/// [kind] identifies the tool result type (for example the tool name or an
/// app-defined result kind), [status] is the normalized outcome and [data]
/// carries a tool-defined JSON string for the model, host to store and UI to
/// render without a shared payload schema.
@freezed
@JsonSerializable(explicitToJson: true)
class ToolResult with _$ToolResult {
  const ToolResult({
    required this.kind,
    required this.status,
    this.data = '{}',
  });

  const ToolResult.ok(this.kind, {this.data = '{}'}) : status = ToolResultStatus.ok;
  const ToolResult.failed(this.kind, {this.data = '{}'}) : status = ToolResultStatus.failed;
  const ToolResult.cancelled(this.kind, {this.data = '{}'}) : status = ToolResultStatus.cancelled;

  @override
  final String kind;

  @override
  final ToolResultStatus status;

  /// Tool-defined result payload encoded as a JSON string.
  @override
  final String data;

  @JsonKey(includeFromJson: false, includeToJson: false)
  bool get isOk => status == ToolResultStatus.ok;

  @JsonKey(includeFromJson: false, includeToJson: false)
  bool get isError => status == ToolResultStatus.failed;

  @JsonKey(includeFromJson: false, includeToJson: false)
  bool get isCancelled => status == ToolResultStatus.cancelled;

  factory ToolResult.fromJson(Map<String, dynamic> json) => _$ToolResultFromJson(json);

  Map<String, Object?> toJson() => _$ToolResultToJson(this);
}

/// The outcome of one tool execution.
///
/// [result] is both what the model receives (its JSON [ToolResult.data]) and
/// what the host persists/renders.
@immutable
class AgentToolResult {
  const AgentToolResult({required this.result});

  factory AgentToolResult.ok(ToolResult result) => AgentToolResult(result: result);

  factory AgentToolResult.failed(String message, {String kind = 'tool'}) {
    return AgentToolResult(
      result: ToolResult.failed(
        kind,
        data: jsonEncode({'status': 'failed', 'error': message, 'message': message}),
      ),
    );
  }

  final ToolResult result;
}

/// Receives the raw JSON string of tool-call arguments.
typedef AgentToolExecute = Future<AgentToolResult> Function(String argumentsJson);

/// A callable capability exposed to the model.
@immutable
class AgentTool {
  const AgentTool({
    required this.definition,
    required this.execute,
    this.risk = ToolRisk.readOnly,
    this.riskResolver,
    this.validator,
  });

  final LlmTool definition;
  final AgentToolExecute execute;
  final ToolRisk risk;

  /// Overrides [risk] when risk depends on raw arguments JSON.
  final ToolRisk Function(String argumentsJson)? riskResolver;

  /// Optional raw-arguments sanity check used before asking for a non-stream retry.
  final bool Function(String argumentsJson)? validator;

  String get name => definition.name;

  ToolRisk riskFor(String argumentsJson) => riskResolver?.call(argumentsJson) ?? risk;
}
