import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/models/tasks.dart';
import 'package:client/repositories/ai/ai_config.dart';
import 'package:client/services/ai/prompt.dart';
import 'package:client/services/settings/settings.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'ai_config.g.dart';

@Riverpod(keepAlive: true)
class LLMAgentService extends _$LLMAgentService {
  @override
  LLMAgentsModel build() {
    final repo = ref.watch(lLMAgentRepoProvider);
    return repo.getLLMAgents();
  }

  void create(LLMAgentSettingModel setting) {
    ref.read(lLMAgentRepoProvider).create(setting);
    ref.invalidateSelf();
  }

  void delete(LLMAgentId id) {
    ref.read(lLMAgentRepoProvider).delete(id);
    ref.invalidateSelf();
  }

  LLMAgentModel? getAgent(LLMAgentId id) => state.agents[id];

  LLMAgentModel? getLastUsedAgent() => state.lastUsedLLMAgent;

  void updateLastUsedLLMAgent(LLMAgentId id) {
    ref.read(lLMAgentRepoProvider).updateLastUsedLLMAgent(id);
    ref.invalidateSelf();
  }

  void updateSetting(LLMAgentId id, LLMAgentSettingModel setting) {
    ref.read(lLMAgentRepoProvider).updateSetting(id, setting);
    ref.invalidateSelf();
  }

  void updateStatus(LLMAgentId id, LLMAgentStatusModel status) {
    ref.read(lLMAgentRepoProvider).updateStatus(id, status);
    ref.invalidateSelf();
  }

  static const Duration _testTimeout = Duration(seconds: 20);
  static const Duration _fetchModelsTimeout = Duration(seconds: 20);

  /// Fetches model ids from an unsaved OpenAI-compatible endpoint.
  /// This does not read or write any LLM agent storage.
  Future<List<String>> fetchModels({
    required String baseUrl,
    required String apiKey,
  }) async {
    final provider = OpenAiCompatibleProvider(
      apiKey: apiKey.trim(),
      baseUrl: baseUrl.trim(),
      model: '',
    );
    try {
      return await provider.fetchModels().timeout(_fetchModelsTimeout);
    } finally {
      provider.dispose();
    }
  }

  /// Tests an unsaved LLM configuration without persisting it.
  Future<LLMAgentStatusModel> testSetting(LLMAgentSettingModel setting) async {
    final provider = createLLMProvider(setting);
    try {
      final result = await provider
          .completeOnce(LlmRequest(messages: [const LlmMessage.user(testTemplate)]))
          .timeout(_testTimeout);
      if (result.text.trim().isEmpty) {
        return const LLMAgentStatusModel(
          state: LLMAgentState.unavailable,
          error: 'api has return 0 tokens',
        );
      }
      return const LLMAgentStatusModel(state: LLMAgentState.available);
    } catch (e) {
      return LLMAgentStatusModel(
        state: LLMAgentState.unavailable,
        error: e.toString(),
      );
    } finally {
      provider.dispose();
    }
  }

  Future<void> ping(LLMAgentId id) async {
    final repo = ref.read(lLMAgentRepoProvider);
    final model = repo.getLLMAgentById(id);
    if (model == null) {
      return;
    }
    try {
      repo.updateStatus(id, const LLMAgentStatusModel(state: LLMAgentState.testing));
      ref.invalidateSelf();
      final status = await testSetting(model.setting);
      repo.updateStatus(id, status);
    } catch (e) {
      repo.updateStatus(
        id,
        LLMAgentStatusModel(
          state: LLMAgentState.unavailable,
          error: e.toString(),
        ),
      );
    } finally {
      ref.invalidateSelf();
    }
  }

  /// 从AI响应中提取JSON字符串（去掉markdown代码块标记）
  ///
  /// 支持以下格式：
  /// - Markdown代码块格式：```json {...} ``` 或 ``` {...} ```
  /// - 纯JSON对象：{...}
  ///
  /// 返回清理后的JSON字符串
  String extractJsonString(String response) {
    String jsonString = response.trim();

    // 如果包含```json或```，提取其中的JSON
    final jsonBlockMatch = RegExp(r'```(?:json)?\s*(\{[\s\S]*?\})\s*```').firstMatch(jsonString);
    if (jsonBlockMatch != null) {
      jsonString = jsonBlockMatch.group(1)!;
    } else {
      // 如果没有代码块，尝试直接查找JSON对象
      final jsonStart = jsonString.indexOf('{');
      final jsonEnd = jsonString.lastIndexOf('}');
      if (jsonStart >= 0 && jsonEnd > jsonStart) {
        jsonString = jsonString.substring(jsonStart, jsonEnd + 1);
      }
    }

    return jsonString;
  }

  /// 生成导出文件的文件名和描述
  ///
  /// 接收LLM Agent ID和导出参数，调用AI生成合适的文件名和描述
  /// 返回包含fileName和desc的结果对象
  Future<ExportFileNameResult> generateExportFileName(
    LLMAgentId id,
    ExportDataParameters parameters,
  ) async {
    final model = ref.read(lLMAgentRepoProvider).getLLMAgentById(id);
    if (model == null) {
      throw Exception('LLM Agent not found');
    }
    // 获取语言设置
    final settings = ref.read(systemSettingServiceProvider);
    final language = settings.language;

    // 生成prompt
    final prompt = getExportDataFileRenamePrompt(parameters, language);

    final provider = createLLMProvider(model.setting);
    // 调用AI
    final chatResult = await provider.completeOnce(
      LlmRequest(messages: [LlmMessage.user(prompt)]),
    );
    provider.dispose();

    // 检查响应是否为空
    if (chatResult.text.isEmpty) {
      throw Exception('AI服务返回空响应');
    }

    // 提取JSON字符串（去掉markdown代码块标记）
    final jsonString = extractJsonString(chatResult.text);

    // 解析JSON并创建对象
    final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
    final result = ExportFileNameResult.fromJson(jsonData);

    if (result.fileName.isEmpty) {
      throw Exception('AI返回的文件名为空');
    }

    return result;
  }
}

/// Builds the OpenAI-compatible provider for one configured LLM agent.
OpenAiCompatibleProvider createLLMProvider(LLMAgentSettingModel setting) {
  final baseUrl = setting.baseUrl.trim().isEmpty ? setting.provider.defaultBaseUrl : setting.baseUrl.trim();
  final modelName = setting.modelName.trim();
  return OpenAiCompatibleProvider(
    apiKey: setting.apiKey.trim(),
    baseUrl: baseUrl,
    model: modelName,
    name: setting.provider.name,
    vision: setting.vision,
    contextWindowTokens: setting.contextWindow > 0 ? setting.contextWindow : LlmUsage.contextWindowTokens,
  );
}
