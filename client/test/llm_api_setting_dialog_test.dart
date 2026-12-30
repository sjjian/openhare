import 'dart:async';

import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/screens/settings/llm_api_setting_dialog.dart';
import 'package:client/services/ai/ai_config.dart';
import 'package:client/widgets/dialog.dart';
import 'package:client/widgets/form.dart';
import 'package:client/widgets/menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host({
  required void Function(LLMAgentSettingModel) onSubmit,
  FetchLLMModelsCallback? fetchModels,
  TestLLMSettingCallback? testSetting,
  LLMAgentModel? model,
}) {
  return ProviderScope(
    child: MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) {
            return Center(
              child: TextButton(
                onPressed: () {
                  showLLMApiSettingDialog(
                    context,
                    '创建',
                    model,
                    onSubmit,
                    fetchModels: fetchModels,
                    testSetting: testSetting,
                  );
                },
                child: const Text('open'),
              ),
            );
          },
        ),
      ),
    ),
  );
}

Finder _fieldByLabel(String label) {
  final field = find.byWidgetPredicate(
    (widget) => widget is TrackedTextFormField && widget.label == label,
  );
  return find.descendant(of: field, matching: find.byType(TextField)).first;
}

Finder get _providerSelect => find.byWidgetPredicate((widget) => widget is OverlaySelectField);

Future<void> _openDialog(WidgetTester tester, Widget host) async {
  await tester.pumpWidget(host);
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  test('OpenCode preset uses the Go endpoint and session header', () {
    const setting = LLMAgentSettingModel(
      name: 'go',
      baseUrl: 'https://opencode.ai/inference/go/openai/v1',
      apiKey: 'sk-test',
      modelName: 'deepseek-v4.1-flash',
      provider: LLMProviderPreset.opencode,
    );
    expect(LLMProviderPreset.opencode.displayName, 'OpenCode Go');
    expect(LLMProviderPreset.opencode.defaultBaseUrl, 'https://opencode.ai/inference/go/openai/v1');
    final provider = createLLMProvider(setting);
    expect(provider.baseUrl, 'https://opencode.ai/inference/go/openai/v1');
    expect(provider.headers['x-opencode-session'], startsWith('ses_'));
    provider.dispose();
  });

  testWidgets('create dialog uses overlay provider select and defaults to 256K with empty model', (
    tester,
  ) async {
    LLMAgentSettingModel? submitted;
    await _openDialog(
      tester,
      _host(
        onSubmit: (setting) => submitted = setting,
        fetchModels: ({required baseUrl, required apiKey}) async => const [],
      ),
    );

    expect(find.byWidgetPredicate((widget) => widget is DropdownButtonFormField), findsNothing);
    expect(_providerSelect, findsOneWidget);
    final dialog = tester.widget<CustomDialogWidget>(find.byType(CustomDialogWidget));
    expect(dialog.maxHeight, 500);
    expect(tester.widget<TextField>(_fieldByLabel('模型')).controller!.text, isEmpty);
    expect(tester.widget<TextField>(_fieldByLabel('上下文长度')).controller!.text, '256');
    expect(
      tester.widget<TextField>(_fieldByLabel('Base URL')).controller!.text,
      'https://api.openai.com/v1',
    );

    await tester.tap(_providerSelect);
    await tester.pumpAndSettle();
    expect(find.text('DeepSeek'), findsOneWidget);
    final arrowCenter = tester.getCenter(find.byIcon(Icons.expand_more));
    final checkCenter = tester.getCenter(find.byIcon(Icons.check));
    expect(arrowCenter.dx, closeTo(checkCenter.dx, 0.5));
    final providerTextFontSizes = tester
        .widgetList<Text>(find.text('Custom (OpenAI-compatible)'))
        .map((text) => text.style?.fontSize)
        .toSet();
    expect(providerTextFontSizes.length, 1);
    await tester.tap(find.text('DeepSeek'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(_fieldByLabel('Base URL')).controller!.text,
      'https://api.deepseek.com/v1',
    );
    expect(tester.widget<TextField>(_fieldByLabel('模型')).controller!.text, isEmpty);

    await tester.enterText(_fieldByLabel('名称'), 'test');
    await tester.enterText(_fieldByLabel('模型'), 'deepseek-chat');
    await tester.tap(find.text('提交'));
    await tester.pumpAndSettle();
    expect(submitted, isNotNull);
    expect(submitted!.provider, LLMProviderPreset.deepseek);
    expect(submitted!.modelName, 'deepseek-chat');
    expect(submitted!.contextWindow, 256000);
  });

  testWidgets('name is required', (tester) async {
    LLMAgentSettingModel? submitted;
    await _openDialog(tester, _host(onSubmit: (setting) => submitted = setting));
    await tester.enterText(_fieldByLabel('模型'), 'm');
    await tester.tap(find.text('提交'));
    await tester.pumpAndSettle();
    expect(submitted, isNull);
    expect(find.text('值不能为空'), findsOneWidget);
  });

  testWidgets('fetches models after api key entry and lets the user select one', (tester) async {
    final calls = <({String baseUrl, String apiKey})>[];
    await _openDialog(
      tester,
      _host(
        onSubmit: (_) {},
        fetchModels: ({required baseUrl, required apiKey}) async {
          calls.add((baseUrl: baseUrl, apiKey: apiKey));
          return ['deepseek-chat', 'deepseek-reasoner'];
        },
      ),
    );

    await tester.enterText(_fieldByLabel('API Key'), 'sk-test');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(calls, hasLength(1));
    expect(calls.single.baseUrl, 'https://api.openai.com/v1');
    expect(calls.single.apiKey, 'sk-test');
    expect(find.byIcon(Icons.refresh), findsNothing);
    expect(tester.widget<TextField>(_fieldByLabel('模型')).controller!.text, isEmpty);

    final modelFieldSize = tester.getSize(_fieldByLabel('模型'));
    await tester.tap(_fieldByLabel('模型'));
    await tester.pumpAndSettle();
    expect(find.text('deepseek-chat'), findsOneWidget);
    expect(find.text('deepseek-reasoner'), findsOneWidget);
    final menuLayer = tester.widget<OverlayMenuLayer>(find.byType(OverlayMenuLayer));
    expect(menuLayer.matchTargetWidth, isTrue);
    expect(menuLayer.targetSize.width, closeTo(modelFieldSize.width, 0.5));
    await tester.tap(find.text('deepseek-chat'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_fieldByLabel('模型')).controller!.text, 'deepseek-chat');

    await tester.enterText(_fieldByLabel('API Key'), 'sk-test-2');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(calls, hasLength(2));
    expect(calls.last.apiKey, 'sk-test-2');
  });

  testWidgets('provider change clears model and automatically refetches models', (tester) async {
    final calls = <({String baseUrl, String apiKey})>[];
    await _openDialog(
      tester,
      _host(
        onSubmit: (_) {},
        fetchModels: ({required baseUrl, required apiKey}) async {
          calls.add((baseUrl: baseUrl, apiKey: apiKey));
          return ['deepseek-chat'];
        },
      ),
    );

    await tester.enterText(_fieldByLabel('API Key'), 'sk-test');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(calls, hasLength(1));

    await tester.tap(_providerSelect);
    await tester.pumpAndSettle();
    await tester.tap(find.text('DeepSeek'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_fieldByLabel('模型')).controller!.text, isEmpty);
    expect(find.text('deepseek-chat'), findsNothing);

    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(calls, hasLength(2));
    expect(calls.last.baseUrl, 'https://api.deepseek.com/v1');
    expect(calls.last.apiKey, 'sk-test');
  });

  testWidgets('selecting a model clears a previous required error', (tester) async {
    await _openDialog(
      tester,
      _host(
        onSubmit: (_) {},
        fetchModels: ({required baseUrl, required apiKey}) async => ['model-a'],
      ),
    );

    await tester.enterText(_fieldByLabel('名称'), 'test');
    await tester.enterText(_fieldByLabel('API Key'), 'sk-test');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    await tester.tap(find.text('提交'));
    await tester.pumpAndSettle();
    expect(find.text('值不能为空'), findsOneWidget);

    await tester.tap(_fieldByLabel('模型'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('model-a'));
    await tester.pumpAndSettle();
    expect(find.text('值不能为空'), findsNothing);
    expect(tester.widget<TextField>(_fieldByLabel('模型')).controller!.text, 'model-a');
  });

  testWidgets('model loading spinner keeps a square size inside the suffix', (tester) async {
    final completer = Completer<List<String>>();
    await _openDialog(
      tester,
      _host(
        onSubmit: (_) {},
        fetchModels: ({required baseUrl, required apiKey}) => completer.future,
      ),
    );

    await tester.enterText(_fieldByLabel('API Key'), 'sk-test');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();

    final spinner = find.byType(CircularProgressIndicator);
    expect(spinner, findsOneWidget);
    expect(tester.getSize(spinner), const Size(20, 20));
    expect(tester.getCenter(spinner).dx, greaterThan(tester.getCenter(_fieldByLabel('模型')).dx));

    completer.complete(const []);
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('model fetch failure leaves model editable without a default value', (tester) async {
    LLMAgentSettingModel? submitted;
    await _openDialog(
      tester,
      _host(
        onSubmit: (setting) => submitted = setting,
        fetchModels: ({required baseUrl, required apiKey}) async {
          throw Exception('network down');
        },
      ),
    );

    await tester.enterText(_fieldByLabel('API Key'), 'sk-test');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(_fieldByLabel('模型')).controller!.text, isEmpty);
    expect(find.text('获取模型列表失败，请手动输入模型 ID'), findsOneWidget);

    await tester.enterText(_fieldByLabel('名称'), 'test');
    await tester.enterText(_fieldByLabel('模型'), 'manual-model');
    await tester.pump();
    expect(find.text('获取模型列表失败，请手动输入模型 ID'), findsNothing);
    await tester.tap(find.text('提交'));
    await tester.pumpAndSettle();
    expect(submitted, isNotNull);
    expect(submitted!.modelName, 'manual-model');
  });

  testWidgets('large model list is built lazily', (tester) async {
    final models = List.generate(200, (index) => 'model-${index.toString().padLeft(3, '0')}');
    await _openDialog(
      tester,
      _host(
        onSubmit: (_) {},
        fetchModels: ({required baseUrl, required apiKey}) async => models,
      ),
    );

    await tester.enterText(_fieldByLabel('API Key'), 'sk-test');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    await tester.tap(_fieldByLabel('模型'));
    await tester.pumpAndSettle();

    expect(find.text('model-000'), findsOneWidget);
    expect(find.text('model-199'), findsNothing);
    expect(tester.widgetList<OverlayMenuItem>(find.byType(OverlayMenuItem)).length, lessThan(30));
  });

  testWidgets('context window converts K to tokens and rejects values above 1000', (tester) async {
    LLMAgentSettingModel? submitted;
    await _openDialog(tester, _host(onSubmit: (setting) => submitted = setting));

    await tester.enterText(_fieldByLabel('名称'), 'test');
    await tester.enterText(_fieldByLabel('模型'), 'm');
    await tester.enterText(_fieldByLabel('上下文长度'), '1001');
    await tester.tap(find.text('提交'));
    await tester.pumpAndSettle();
    expect(submitted, isNull);
    expect(find.text('请输入 1-1000 之间的数字'), findsOneWidget);

    await tester.enterText(_fieldByLabel('上下文长度'), '128');
    await tester.tap(find.text('提交'));
    await tester.pumpAndSettle();
    expect(submitted, isNotNull);
    expect(submitted!.contextWindow, 128000);
  });

  testWidgets('existing fractional K value is preserved when not edited', (tester) async {
    LLMAgentSettingModel? submitted;
    final existing = LLMAgentModel(
      id: const LLMAgentId(value: 1),
      setting: const LLMAgentSettingModel(
        name: 'local',
        baseUrl: 'http://localhost:11434/v1',
        apiKey: '',
        modelName: 'llama3.1',
        provider: LLMProviderPreset.ollama,
        contextWindow: 131072,
      ),
      status: const LLMAgentStatusModel(state: LLMAgentState.unknown),
    );
    await _openDialog(
      tester,
      _host(
        model: existing,
        onSubmit: (setting) => submitted = setting,
        fetchModels: ({required baseUrl, required apiKey}) async => ['llama3.1'],
      ),
    );

    expect(tester.widget<TextField>(_fieldByLabel('上下文长度')).controller!.text, '131.072');
    await tester.tap(find.text('提交'));
    await tester.pumpAndSettle();
    expect(submitted, isNotNull);
    expect(submitted!.contextWindow, 131072);
  });

  testWidgets('test connection runs on unsaved form values and clears stale result on edits', (
    tester,
  ) async {
    LLMAgentSettingModel? submitted;
    final tested = <LLMAgentSettingModel>[];
    var nextStatus = const LLMAgentStatusModel(state: LLMAgentState.available);
    await _openDialog(
      tester,
      _host(
        onSubmit: (setting) => submitted = setting,
        fetchModels: ({required baseUrl, required apiKey}) async => const [],
        testSetting: (setting) async {
          tested.add(setting);
          return nextStatus;
        },
      ),
    );

    await tester.enterText(_fieldByLabel('名称'), 'test');
    await tester.enterText(_fieldByLabel('API Key'), 'sk-test');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.enterText(_fieldByLabel('模型'), 'test-model');
    await tester.enterText(_fieldByLabel('上下文长度'), '128');

    await tester.tap(find.text('测试连接'));
    await tester.pumpAndSettle();
    expect(tested, hasLength(1));
    expect(tested.single.modelName, 'test-model');
    expect(tested.single.apiKey, 'sk-test');
    expect(tested.single.contextWindow, 128000);
    expect(find.text('测试成功'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    expect(submitted, isNull);

    nextStatus = const LLMAgentStatusModel(
      state: LLMAgentState.unavailable,
      error: 'bad key',
    );
    await tester.enterText(_fieldByLabel('API Key'), 'sk-bad');
    await tester.pump();
    expect(find.text('测试成功'), findsNothing);
    expect(find.text('测试连接'), findsOneWidget);

    await tester.tap(find.text('测试连接'));
    await tester.pumpAndSettle();
    expect(find.text('测试失败'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
  });

  testWidgets('test connection shows loading state while pending', (tester) async {
    final completer = Completer<LLMAgentStatusModel>();
    await _openDialog(
      tester,
      _host(
        onSubmit: (_) {},
        testSetting: (setting) => completer.future,
      ),
    );

    await tester.enterText(_fieldByLabel('名称'), 'test');
    await tester.enterText(_fieldByLabel('模型'), 'm');
    await tester.tap(find.text('测试连接'));
    await tester.pump();
    expect(find.text('测试中...'), findsOneWidget);
    final submitButton = tester.widget<TextButton>(
      find.ancestor(of: find.text('提交'), matching: find.byType(TextButton)),
    );
    expect(submitButton.onPressed, isNull);

    completer.complete(const LLMAgentStatusModel(state: LLMAgentState.available));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('测试成功'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
  });
}
