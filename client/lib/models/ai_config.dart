// ignore_for_file: invalid_annotation_target

import 'package:client/models/ai_permission.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'ai_config.freezed.dart';
part 'ai_config.g.dart';

abstract class LLMAgentRepo {
  LLMAgentsModel getLLMAgents();
  LLMAgentModel? getLastUsedLLMAgent();
  void updateLastUsedLLMAgent(LLMAgentId id);
  void create(LLMAgentSettingModel setting);
  void delete(LLMAgentId id);
  LLMAgentModel? getLLMAgentById(LLMAgentId id);
  void updateStatus(LLMAgentId id, LLMAgentStatusModel status);
  void updateSetting(LLMAgentId id, LLMAgentSettingModel setting);
}

/// Global persisted local MCP server configuration. Live service state is never stored.
@freezed
abstract class McpConfigModel with _$McpConfigModel {
  const McpConfigModel._();

  @JsonSerializable(explicitToJson: true)
  const factory McpConfigModel({
    @Default(false) bool enabled,
    @Default(8765) int port,
    @Default('') String token,
    @Default(defaultMcpPermissionPolicy) AIPermissionPolicyModel permissions,
  }) = _McpConfigModel;

  factory McpConfigModel.fromJson(Map<String, dynamic> json) => _$McpConfigModelFromJson(json);
}

enum LLMAgentState {
  unknown,
  testing,
  available,
  unavailable,
}

enum LLMProviderPreset {
  custom,
  deepseek,
  openrouter,
  ollama,
  opencode,
}

extension LLMProviderPresetInfo on LLMProviderPreset {
  String get displayName => switch (this) {
    LLMProviderPreset.custom => 'Custom (OpenAI-compatible)',
    LLMProviderPreset.deepseek => 'DeepSeek',
    LLMProviderPreset.openrouter => 'OpenRouter',
    LLMProviderPreset.ollama => 'Ollama',
    LLMProviderPreset.opencode => 'OpenCode Go',
  };

  String get defaultBaseUrl => switch (this) {
    LLMProviderPreset.custom => 'https://api.openai.com/v1',
    LLMProviderPreset.deepseek => 'https://api.deepseek.com/v1',
    LLMProviderPreset.openrouter => 'https://openrouter.ai/api/v1',
    LLMProviderPreset.ollama => 'http://localhost:11434/v1',
    LLMProviderPreset.opencode => 'https://opencode.ai/inference/go/openai/v1',
  };
}

@freezed
abstract class LLMAgentId with _$LLMAgentId {
  const factory LLMAgentId({
    required int value,
  }) = _LLMAgentId;
}

@freezed
abstract class LLMAgentSettingModel with _$LLMAgentSettingModel {
  const factory LLMAgentSettingModel({
    required String name,
    required String baseUrl,
    required String apiKey,
    required String modelName,
    @Default(LLMProviderPreset.custom) LLMProviderPreset provider,
    @Default(false) bool vision,
    @Default(256000) int contextWindow,
  }) = _LLMAgentSettingModel;
}

@freezed
abstract class LLMAgentStatusModel with _$LLMAgentStatusModel {
  const factory LLMAgentStatusModel({
    required LLMAgentState state,
    String? error,
  }) = _LLMAgentStatusModel;
}

@freezed
abstract class LLMAgentModel with _$LLMAgentModel {
  const factory LLMAgentModel({
    required LLMAgentId id,
    required LLMAgentSettingModel setting,
    required LLMAgentStatusModel status,
  }) = _LLMAgentModel;
}

@freezed
abstract class LLMAgentsModel with _$LLMAgentsModel {
  const LLMAgentsModel._();

  const factory LLMAgentsModel({
    required Map<LLMAgentId, LLMAgentModel> agents,
    LLMAgentId? lastUsedAgentId,
  }) = _LLMAgentsModel;

  LLMAgentModel? get lastUsedLLMAgent {
    final id = lastUsedAgentId;
    return id == null ? null : agents[id];
  }
}
