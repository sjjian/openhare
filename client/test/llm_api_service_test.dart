import 'dart:convert';
import 'dart:io';

import 'package:client/models/ai_config.dart';
import 'package:client/repositories/ai/ai_config.dart' as repo;
import 'package:client/services/ai/ai_config.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoopRepo implements LLMAgentRepo {
  int writes = 0;

  @override
  LLMAgentsModel getLLMAgents() => const LLMAgentsModel(agents: {});

  @override
  LLMAgentModel? getLastUsedLLMAgent() => null;

  @override
  void updateLastUsedLLMAgent(LLMAgentId id) => writes++;

  @override
  void create(LLMAgentSettingModel setting) => writes++;

  @override
  void delete(LLMAgentId id) => writes++;

  @override
  LLMAgentModel? getLLMAgentById(LLMAgentId id) => null;

  @override
  void updateStatus(LLMAgentId id, LLMAgentStatusModel status) => writes++;

  @override
  void updateSetting(LLMAgentId id, LLMAgentSettingModel setting) => writes++;
}

void main() {
  test('fetchModels and testSetting use form values without writing repository', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <String>[];
    server.listen((request) async {
      requests.add('${request.method} ${request.uri.path}');
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path.endsWith('/models')) {
        request.response.write(
          jsonEncode({
            'data': [
              {'id': 'model-1'},
            ],
          }),
        );
      } else if (request.uri.path.endsWith('/chat/completions')) {
        await utf8.decoder.bind(request).join();
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {'role': 'assistant', 'content': '1'},
                'finish_reason': 'stop',
              },
            ],
          }),
        );
      } else {
        request.response.statusCode = 404;
      }
      await request.response.close();
    });

    final fakeRepo = _NoopRepo();
    final container = ProviderContainer(
      overrides: [repo.lLMAgentRepoProvider.overrideWithValue(fakeRepo)],
    );
    addTearDown(container.dispose);
    final service = container.read(lLMAgentServiceProvider.notifier);
    final baseUrl = 'http://127.0.0.1:${server.port}/v1';

    final models = await service.fetchModels(baseUrl: baseUrl, apiKey: 'sk-test');
    expect(models, ['model-1']);
    final status = await service.testSetting(
      LLMAgentSettingModel(
        name: 'test',
        baseUrl: baseUrl,
        apiKey: 'sk-test',
        modelName: 'model-1',
      ),
    );
    expect(status.state, LLMAgentState.available);
    expect(fakeRepo.writes, 0);
    expect(requests, containsAll(['GET /v1/models', 'POST /v1/chat/completions']));
  });

  test('testSetting reports HTTP errors without persisting', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = 401;
      request.response.write('invalid key');
      await request.response.close();
    });
    final fakeRepo = _NoopRepo();
    final container = ProviderContainer(
      overrides: [repo.lLMAgentRepoProvider.overrideWithValue(fakeRepo)],
    );
    addTearDown(container.dispose);
    final service = container.read(lLMAgentServiceProvider.notifier);
    final status = await service.testSetting(
      LLMAgentSettingModel(
        name: 'test',
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: 'sk-bad',
        modelName: 'model-1',
      ),
    );
    expect(status.state, LLMAgentState.unavailable);
    expect(status.error, contains('401'));
    expect(fakeRepo.writes, 0);
  });
}
