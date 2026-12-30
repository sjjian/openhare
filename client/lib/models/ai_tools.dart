// ignore_for_file: invalid_annotation_target

import 'package:ai_agent/ai_agent.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'ai_tools.freezed.dart';
part 'ai_tools.g.dart';

/// Tool protocol ids shared by the tool layer and UI projections.
const askToolId = 'ask';
const String runScriptToolName = 'run_script';
const String showWidgetToolName = 'show_widget';
const int kAIWidgetMaxPayloadBytes = 256 * 1024;

@freezed
abstract class AskOptionModel with _$AskOptionModel {
  @JsonSerializable(explicitToJson: true)
  const factory AskOptionModel({
    @Default('') String id,
    @Default('') String label,
  }) = _AskOption;

  factory AskOptionModel.fromJson(Map<String, dynamic> json) => _$AskOptionFromJson(json);
}

@freezed
abstract class AskQuestionModel with _$AskQuestionModel {
  @JsonSerializable(explicitToJson: true)
  const factory AskQuestionModel({
    @Default('') String question,
    @Default([]) List<AskOptionModel> options,
    @Default(false) bool multiple,
    @Default(true) bool allowCustom,
  }) = _AskQuestion;

  factory AskQuestionModel.fromJson(Map<String, dynamic> json) => _$AskQuestionFromJson(json);
}

@freezed
abstract class AskToolOutputModel with _$AskToolOutputModel {
  @JsonSerializable(explicitToJson: true)
  const factory AskToolOutputModel({
    required ToolResultStatus status,
    @JsonKey(includeIfNull: false) String? question,
    @JsonKey(includeIfNull: false) String? id,
    @JsonKey(includeIfNull: false) String? label,
    @JsonKey(includeIfNull: false) bool? multiple,
    @JsonKey(includeIfNull: false) List<String>? ids,
    @JsonKey(includeIfNull: false) List<String>? labels,
    @JsonKey(includeIfNull: false) String? error,
  }) = _AskToolOutput;

  factory AskToolOutputModel.fromJson(Map<String, dynamic> json) => _$AskToolOutputFromJson(json);
}

@freezed
abstract class RunScriptToolOutputModel with _$RunScriptToolOutputModel {
  @JsonSerializable(explicitToJson: true)
  const factory RunScriptToolOutputModel({
    required ToolResultStatus status,
    @JsonKey(includeIfNull: false) Object? value,
    @JsonKey(includeIfNull: false) String? summary,
    @JsonKey(includeIfNull: false) String? error,
    @JsonKey(includeIfNull: false) String? errorCode,
  }) = _RunScriptToolOutput;

  factory RunScriptToolOutputModel.fromJson(Map<String, dynamic> json) => _$RunScriptToolOutputFromJson(json);
}

@freezed
abstract class ShowWidgetToolOutputModel with _$ShowWidgetToolOutputModel {
  @JsonSerializable(explicitToJson: true)
  const factory ShowWidgetToolOutputModel({
    required ToolResultStatus status,
    @JsonKey(includeIfNull: false) String? widgetId,
    @JsonKey(includeIfNull: false) String? title,
    @JsonKey(includeIfNull: false) String? summary,
    @JsonKey(includeIfNull: false) String? error,
    @JsonKey(includeIfNull: false) String? errorCode,
    @JsonKey(includeIfNull: false) String? path,
  }) = _ShowWidgetToolOutput;

  factory ShowWidgetToolOutputModel.fromJson(Map<String, dynamic> json) => _$ShowWidgetToolOutputFromJson(json);
}

@freezed
abstract class RunScriptToolInputModel with _$RunScriptToolInputModel {
  @JsonSerializable(explicitToJson: true)
  const factory RunScriptToolInputModel({
    @Default('') String source,
  }) = _RunScriptToolInput;

  factory RunScriptToolInputModel.fromJson(Map<String, dynamic> json) => _$RunScriptToolInputFromJson(json);
}

@freezed
abstract class ShowWidgetToolInputModel with _$ShowWidgetToolInputModel {
  @JsonSerializable(explicitToJson: true)
  const factory ShowWidgetToolInputModel({
    @JsonKey(includeIfNull: false) String? widgetId,
    @JsonKey(includeIfNull: false) String? title,
    @JsonKey(includeIfNull: false) Map<String, Object?>? root,
  }) = _ShowWidgetToolInput;

  factory ShowWidgetToolInputModel.fromJson(Map<String, dynamic> json) => _$ShowWidgetToolInputFromJson(json);
}

@freezed
abstract class SessionsListToolInputModel with _$SessionsListToolInputModel {
  @JsonSerializable(explicitToJson: true)
  const factory SessionsListToolInputModel({
    Object? instance,
    String? dbType,
    int? limit,
  }) = _SessionsListToolInputModel;

  factory SessionsListToolInputModel.fromJson(Map<String, dynamic> json) => _$SessionsListToolInputModelFromJson(json);
}

@freezed
abstract class SessionsGetToolInputModel with _$SessionsGetToolInputModel {
  @JsonSerializable(explicitToJson: true)
  const factory SessionsGetToolInputModel({
    required String sessionId,
  }) = _SessionsGetToolInputModel;

  factory SessionsGetToolInputModel.fromJson(Map<String, dynamic> json) => _$SessionsGetToolInputModelFromJson(json);
}

@freezed
abstract class SessionsOpenToolInputModel with _$SessionsOpenToolInputModel {
  @JsonSerializable(explicitToJson: true)
  const factory SessionsOpenToolInputModel({
    Object? instance,
    String? schema,
  }) = _SessionsOpenToolInputModel;

  factory SessionsOpenToolInputModel.fromJson(Map<String, dynamic> json) => _$SessionsOpenToolInputModelFromJson(json);
}

@freezed
abstract class SessionsCloseToolInputModel with _$SessionsCloseToolInputModel {
  @JsonSerializable(explicitToJson: true)
  const factory SessionsCloseToolInputModel({
    required String sessionId,
  }) = _SessionsCloseToolInputModel;

  factory SessionsCloseToolInputModel.fromJson(Map<String, dynamic> json) =>
      _$SessionsCloseToolInputModelFromJson(json);
}

@freezed
abstract class SessionsSetSchemaToolInputModel with _$SessionsSetSchemaToolInputModel {
  @JsonSerializable(explicitToJson: true)
  const factory SessionsSetSchemaToolInputModel({
    required String sessionId,
    required String schema,
  }) = _SessionsSetSchemaToolInputModel;

  factory SessionsSetSchemaToolInputModel.fromJson(Map<String, dynamic> json) =>
      _$SessionsSetSchemaToolInputModelFromJson(json);
}

@freezed
abstract class QueriesRunToolInputModel with _$QueriesRunToolInputModel {
  @JsonSerializable(explicitToJson: true)
  const factory QueriesRunToolInputModel({
    required String sessionId,
    required String sql,
  }) = _QueriesRunToolInputModel;

  factory QueriesRunToolInputModel.fromJson(Map<String, dynamic> json) => _$QueriesRunToolInputModelFromJson(json);
}

@freezed
abstract class QueriesListToolInputModel with _$QueriesListToolInputModel {
  @JsonSerializable(explicitToJson: true)
  const factory QueriesListToolInputModel({
    String? sessionId,
    String? state,
    int? limit,
  }) = _QueriesListToolInputModel;

  factory QueriesListToolInputModel.fromJson(Map<String, dynamic> json) => _$QueriesListToolInputModelFromJson(json);
}

@freezed
abstract class InstancesListToolInputModel with _$InstancesListToolInputModel {
  @JsonSerializable(explicitToJson: true)
  const factory InstancesListToolInputModel({
    String? query,
    String? dbType,
    int? limit,
  }) = _InstancesListToolInputModel;

  factory InstancesListToolInputModel.fromJson(Map<String, dynamic> json) =>
      _$InstancesListToolInputModelFromJson(json);
}

@freezed
abstract class InstancesGetToolInputModel with _$InstancesGetToolInputModel {
  @JsonSerializable(explicitToJson: true)
  const factory InstancesGetToolInputModel({
    Object? id,
  }) = _InstancesGetToolInputModel;

  factory InstancesGetToolInputModel.fromJson(Map<String, dynamic> json) => _$InstancesGetToolInputModelFromJson(json);
}

@freezed
abstract class InstancesCreateToolInputModel with _$InstancesCreateToolInputModel {
  @JsonSerializable(explicitToJson: true)
  const factory InstancesCreateToolInputModel({
    required String name,
    required String dbType,
    String? host,
    int? port,
    String? file,
    String? user,
    String? password,
    String? desc,
    Map<String, Object?>? custom,
    Object? initQueries,
  }) = _InstancesCreateToolInputModel;

  factory InstancesCreateToolInputModel.fromJson(Map<String, dynamic> json) =>
      _$InstancesCreateToolInputModelFromJson(json);
}

@freezed
abstract class InstancesUpdateToolInputModel with _$InstancesUpdateToolInputModel {
  @JsonSerializable(explicitToJson: true)
  const factory InstancesUpdateToolInputModel({
    Object? id,
    required Map<String, Object?> patch,
  }) = _InstancesUpdateToolInputModel;

  factory InstancesUpdateToolInputModel.fromJson(Map<String, dynamic> json) =>
      _$InstancesUpdateToolInputModelFromJson(json);
}

@freezed
abstract class InstancesDeleteToolInputModel with _$InstancesDeleteToolInputModel {
  @JsonSerializable(explicitToJson: true)
  const factory InstancesDeleteToolInputModel({
    Object? id,
  }) = _InstancesDeleteToolInputModel;

  factory InstancesDeleteToolInputModel.fromJson(Map<String, dynamic> json) =>
      _$InstancesDeleteToolInputModelFromJson(json);
}
