// ignore_for_file: invalid_annotation_target

import 'package:ai_agent/ai_agent.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'ai_chat_tools.freezed.dart';
part 'ai_chat_tools.g.dart';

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
abstract class RunScriptToolInputModel with _$RunScriptToolInputModel {
  @JsonSerializable(explicitToJson: true)
  const factory RunScriptToolInputModel({
    @Default('') String source,
  }) = _RunScriptToolInput;

  factory RunScriptToolInputModel.fromJson(Map<String, dynamic> json) => _$RunScriptToolInputFromJson(json);
}

@freezed
abstract class RunScriptToolOutputModel with _$RunScriptToolOutputModel {
  @JsonSerializable(explicitToJson: true)
  const factory RunScriptToolOutputModel({
    required ToolResultStatus status,
    @Default('') String source,
    @JsonKey(includeIfNull: false) Object? value,
    @JsonKey(includeIfNull: false) String? summary,
    @JsonKey(includeIfNull: false) String? error,
    @JsonKey(includeIfNull: false) String? errorCode,
  }) = _RunScriptToolOutput;

  factory RunScriptToolOutputModel.fromJson(Map<String, dynamic> json) => _$RunScriptToolOutputFromJson(json);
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
abstract class ShowWidgetToolOutputModel with _$ShowWidgetToolOutputModel {
  @JsonSerializable(explicitToJson: true)
  const factory ShowWidgetToolOutputModel({
    required ToolResultStatus status,
    @JsonKey(includeIfNull: false) String? widgetId,
    @JsonKey(includeIfNull: false) String? title,
    @JsonKey(includeIfNull: false) Map<String, Object?>? widget,
    @JsonKey(includeIfNull: false) String? summary,
    @JsonKey(includeIfNull: false) String? error,
    @JsonKey(includeIfNull: false) String? errorCode,
    @JsonKey(includeIfNull: false) String? path,
  }) = _ShowWidgetToolOutput;

  factory ShowWidgetToolOutputModel.fromJson(Map<String, dynamic> json) => _$ShowWidgetToolOutputFromJson(json);
}
