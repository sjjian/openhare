import 'dart:async';

import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/services/ai/ai_config.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/dialog.dart';
import 'package:client/widgets/form.dart';
import 'package:client/widgets/menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef FetchLLMModelsCallback = Future<List<String>> Function({required String baseUrl, required String apiKey});
typedef TestLLMSettingCallback = Future<LLMAgentStatusModel> Function(LLMAgentSettingModel setting);

void showLLMApiSettingDialog(
  BuildContext context,
  String title,
  LLMAgentModel? model,
  Function(LLMAgentSettingModel) onSubmit, {
  FetchLLMModelsCallback? fetchModels,
  TestLLMSettingCallback? testSetting,
}) {
  showDialog(
    context: context,
    builder: (context) {
      return _LLMApiSettingDialog(
        title: title,
        model: model,
        onSubmit: onSubmit,
        fetchModels: fetchModels,
        testSetting: testSetting,
      );
    },
  );
}

class _LLMApiSettingDialog extends ConsumerStatefulWidget {
  const _LLMApiSettingDialog({
    required this.title,
    required this.model,
    required this.onSubmit,
    this.fetchModels,
    this.testSetting,
  });

  final String title;
  final LLMAgentModel? model;
  final Function(LLMAgentSettingModel) onSubmit;
  final FetchLLMModelsCallback? fetchModels;
  final TestLLMSettingCallback? testSetting;

  @override
  ConsumerState<_LLMApiSettingDialog> createState() => _LLMApiSettingDialogState();
}

class _LLMApiSettingDialogState extends ConsumerState<_LLMApiSettingDialog> {
  static const int _defaultContextWindowK = 256;
  static const int _maxContextWindowK = 1000;
  static const Duration _fetchDebounceDelay = Duration(milliseconds: 500);

  static const String _fieldName = 'llmName';
  static const String _fieldProvider = 'llmProvider';
  static const String _fieldBaseUrl = 'llmBaseUrl';
  static const String _fieldApiKey = 'llmApiKey';
  static const String _fieldModel = 'llmModel';
  static const String _fieldContextWindow = 'llmContextWindow';
  static const String _fieldVision = 'llmVision';

  final TrackedFormValidationController _formValidation = TrackedFormValidationController();
  final OverlayMenuController _modelMenuController = OverlayMenuController();

  late final TextEditingController _nameController;
  late final TextEditingController _providerController;
  late final TextEditingController _baseUrlController;
  late final TextEditingController _apiKeyController;
  late final TextEditingController _modelNameController;
  late final TextEditingController _contextWindowController;
  late final TextEditingController _visionController;

  late LLMProviderPreset _selectedPreset;
  late bool _vision;

  List<String> _models = const [];
  bool _fetchingModels = false;
  bool _modelFetchFailed = false;
  Timer? _fetchDebounce;
  int _fetchRequestId = 0;

  bool _testing = false;
  LLMAgentStatusModel? _testResult;
  int _testRequestId = 0;

  @override
  void initState() {
    super.initState();
    final setting = widget.model?.setting;
    _selectedPreset = setting?.provider ?? LLMProviderPreset.custom;
    _vision = setting?.vision ?? false;
    _nameController = TextEditingController(text: setting?.name ?? '');
    _providerController = TextEditingController(text: _selectedPreset.name);
    _visionController = TextEditingController(text: _vision ? 'true' : 'false');
    final initialBaseUrl = setting?.baseUrl.trim() ?? '';
    _baseUrlController = TextEditingController(
      text: initialBaseUrl.isEmpty ? _selectedPreset.defaultBaseUrl : setting!.baseUrl,
    );
    _apiKeyController = TextEditingController(text: setting?.apiKey ?? '');
    _modelNameController = TextEditingController(text: setting?.modelName ?? '');
    _contextWindowController = TextEditingController(
      text: _formatContextWindowK(setting?.contextWindow ?? _defaultContextWindowK * 1000),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scheduleAutoFetch();
    });
  }

  @override
  void dispose() {
    _fetchDebounce?.cancel();
    _nameController.dispose();
    _providerController.dispose();
    _baseUrlController.dispose();
    _apiKeyController.dispose();
    _modelNameController.dispose();
    _contextWindowController.dispose();
    _visionController.dispose();
    _formValidation.dispose();
    super.dispose();
  }

  static String _formatContextWindowK(int tokens) {
    if (tokens <= 0) {
      return _defaultContextWindowK.toString();
    }
    final value = tokens / 1000;
    if (value == value.roundToDouble()) {
      return value.round().toString();
    }
    return value.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  static int? _parseContextWindowTokens(String raw) {
    final text = raw.trim();
    if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(text)) {
      return null;
    }
    final value = double.tryParse(text);
    if (value == null || !value.isFinite || value <= 0 || value > _maxContextWindowK) {
      return null;
    }
    final tokens = (value * 1000).round();
    return tokens > 0 ? tokens : null;
  }

  bool get _canAutoFetch {
    if (_baseUrlController.text.trim().isEmpty) return false;
    if (_apiKeyController.text.trim().isNotEmpty) return true;
    return _selectedPreset == LLMProviderPreset.ollama;
  }

  List<String> get _filteredModels {
    if (_models.isEmpty) return const [];
    final current = _modelNameController.text.trim();
    if (current.isEmpty || _models.contains(current)) {
      return _models;
    }
    final query = current.toLowerCase();
    return _models.where((model) => model.toLowerCase().contains(query)).toList();
  }

  void _scheduleAutoFetch() {
    _fetchDebounce?.cancel();
    _fetchRequestId++;
    if (!_canAutoFetch) return;
    _fetchDebounce = Timer(_fetchDebounceDelay, () {
      if (!mounted) return;
      _fetchModels();
    });
  }

  void _resetModelOptions() {
    _fetchDebounce?.cancel();
    _fetchRequestId++;
    _modelMenuController.hide();
    if (_models.isNotEmpty || _fetchingModels || _modelFetchFailed) {
      setState(() {
        _models = const [];
        _fetchingModels = false;
        _modelFetchFailed = false;
      });
    }
  }

  Future<List<String>> _fetchModelsFromService({required String baseUrl, required String apiKey}) {
    final callback = widget.fetchModels;
    if (callback != null) {
      return callback(baseUrl: baseUrl, apiKey: apiKey);
    }
    return ref.read(lLMAgentServiceProvider.notifier).fetchModels(baseUrl: baseUrl, apiKey: apiKey);
  }

  Future<void> _fetchModels() async {
    if (!_canAutoFetch) return;
    final baseUrl = _baseUrlController.text.trim();
    if (baseUrl.isEmpty) return;
    final apiKey = _apiKeyController.text.trim();
    _fetchDebounce?.cancel();
    final requestId = ++_fetchRequestId;
    setState(() {
      _fetchingModels = true;
      _modelFetchFailed = false;
    });
    try {
      final models = await _fetchModelsFromService(baseUrl: baseUrl, apiKey: apiKey);
      if (!mounted || requestId != _fetchRequestId) return;
      setState(() {
        _models = models;
        _fetchingModels = false;
        _modelFetchFailed = false;
      });
    } catch (_) {
      if (!mounted || requestId != _fetchRequestId) return;
      setState(() {
        _models = const [];
        _fetchingModels = false;
        _modelFetchFailed = true;
      });
    }
  }

  void _clearTestResult() {
    _testRequestId++;
    if (!_testing && _testResult == null) return;
    setState(() {
      _testing = false;
      _testResult = null;
    });
  }

  void _onConnectionChanged() {
    _clearTestResult();
    _resetModelOptions();
    _scheduleAutoFetch();
  }

  void _onProviderChanged(LLMProviderPreset value) {
    if (value == _selectedPreset) return;
    final previous = _selectedPreset;
    final currentBaseUrl = _baseUrlController.text.trim();
    _clearTestResult();
    _fetchDebounce?.cancel();
    _fetchRequestId++;
    _modelMenuController.hide();
    setState(() {
      _selectedPreset = value;
      if (currentBaseUrl.isEmpty || currentBaseUrl == previous.defaultBaseUrl) {
        _baseUrlController.text = value.defaultBaseUrl;
      }
      _modelNameController.clear();
      _models = const [];
      _fetchingModels = false;
      _modelFetchFailed = false;
    });
    _scheduleAutoFetch();
  }

  void _onModelChanged() {
    _clearTestResult();
    _modelFetchFailed = false;
    final filtered = _filteredModels;
    setState(() {});
    _formValidation.revalidateFields([_fieldModel]);
    if (filtered.isNotEmpty) {
      _modelMenuController.show();
    } else {
      _modelMenuController.hide();
    }
  }

  void _selectModel(String model) {
    _modelNameController.text = model;
    _modelNameController.selection = TextSelection.collapsed(offset: model.length);
    _clearTestResult();
    _modelFetchFailed = false;
    setState(() {});
    _formValidation.revalidateFields([_fieldModel]);
  }

  LLMAgentSettingModel? _buildSetting() {
    if (!_formValidation.validate()) {
      return null;
    }
    final contextTokens = _parseContextWindowTokens(_contextWindowController.text);
    if (contextTokens == null) {
      return null;
    }
    return LLMAgentSettingModel(
      name: _nameController.text.trim(),
      baseUrl: _baseUrlController.text.trim(),
      apiKey: _apiKeyController.text.trim(),
      modelName: _modelNameController.text.trim(),
      provider: _selectedPreset,
      vision: _vision,
      contextWindow: contextTokens,
    );
  }

  Future<void> _runTest() async {
    final setting = _buildSetting();
    if (setting == null) return;
    final requestId = ++_testRequestId;
    setState(() {
      _testing = true;
      _testResult = null;
    });
    LLMAgentStatusModel result;
    try {
      final callback = widget.testSetting;
      if (callback != null) {
        result = await callback(setting);
      } else {
        result = await ref.read(lLMAgentServiceProvider.notifier).testSetting(setting);
      }
    } catch (error) {
      result = LLMAgentStatusModel(
        state: LLMAgentState.unavailable,
        error: error.toString(),
      );
    }
    if (!mounted || requestId != _testRequestId) return;
    setState(() {
      _testing = false;
      _testResult = result;
    });
  }

  void _submit() {
    final setting = _buildSetting();
    if (setting == null) return;
    widget.onSubmit(setting);
    Navigator.of(context).pop();
  }

  Widget? _buildModelSuffix(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (_fetchingModels) {
      return const SizedBox(
        width: kIconButtonSizeSmall,
        height: kIconButtonSizeSmall,
        child: Center(
          child: SizedBox(
            width: kIconSizeMedium,
            height: kIconSizeMedium,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_filteredModels.isEmpty) {
      return null;
    }
    return Semantics(
      label: l10n.llm_select_model,
      button: true,
      child: IconButton(
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(
          width: kIconButtonSizeSmall,
          height: kIconButtonSizeSmall,
        ),
        visualDensity: VisualDensity.compact,
        onPressed: _modelMenuController.toggle,
        icon: const Icon(Icons.expand_more, size: kIconSizeMedium),
      ),
    );
  }

  Widget _buildModelField(BuildContext context, AppLocalizations l10n) {
    final scheme = Theme.of(context).colorScheme;
    final filtered = _filteredModels;
    final currentModel = _modelNameController.text.trim();
    final showFetchError = _modelFetchFailed && currentModel.isEmpty;
    final field = OverlayMenu(
      controller: _modelMenuController,
      openOnTap: false,
      closeOnSelectItem: true,
      matchTargetWidth: true,
      maxHeight: kOverlayMenuMaxHeight,
      spacing: kSpacingTiny,
      header: const OverlayMenuHeader(height: kSpacingSmall, child: SizedBox.shrink()),
      footer: const OverlayMenuFooter(height: kSpacingSmall, child: SizedBox.shrink()),
      itemCount: filtered.length,
      itemExtent: kOverlayMenuItemHeight,
      itemBuilder: (context, index) {
        final model = filtered[index];
        return OverlayMenuItem(
          height: kOverlayMenuItemHeight,
          onTabSelected: () => _selectModel(model),
          child: OverlaySelectOptionTile(
            label: model,
            selected: model == currentModel,
          ),
        );
      },
      child: TrackedTextFormField(
        validationController: _formValidation,
        fieldName: _fieldModel,
        label: l10n.llm_model,
        isRequired: true,
        hideLabel: true,
        controller: _modelNameController,
        helperText: showFetchError ? l10n.llm_model_fetch_failed : null,
        helperStyle: showFetchError ? TextStyle(color: scheme.error) : null,
        suffixIcon: _buildModelSuffix(context),
        onChanged: (_) => _onModelChanged(),
        onTap: () {
          if (_filteredModels.isNotEmpty) {
            _modelMenuController.show();
          }
        },
      ),
    );
    return TrackedTextFormField.labeledRow(
      context: context,
      label: l10n.llm_model,
      isRequired: true,
      child: field,
    );
  }

  Widget _buildTestButton(BuildContext context, AppLocalizations l10n) {
    if (_testing) {
      return TextButton.icon(
        onPressed: null,
        icon: const SizedBox(
          width: kIconSizeSmall,
          height: kIconSizeSmall,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        label: Text(l10n.llm_testing_connection),
      );
    }
    final result = _testResult;
    if (result == null) {
      return TextButton.icon(
        onPressed: _runTest,
        icon: const Icon(Icons.network_check, size: kIconSizeMedium),
        label: Text(l10n.llm_test_connection),
      );
    }
    final success = result.state == LLMAgentState.available;
    final color = success ? Colors.green.shade700 : Theme.of(context).colorScheme.error;
    return TextButton.icon(
      onPressed: _runTest,
      style: TextButton.styleFrom(foregroundColor: color),
      icon: Icon(
        success ? Icons.check_circle_outline : Icons.error_outline,
        size: kIconSizeMedium,
        color: color,
      ),
      label: Text(
        success ? l10n.test_success : l10n.test_failed,
        style: TextStyle(color: color),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    return CustomDialog(
      title: widget.title,
      subtitle: l10n.llm_api_only_openai_compatible,
      titleIcon: Icon(Icons.extension, color: scheme.primary),
      maxWidth: 640,
      maxHeight: 500,
      footerLeading: Align(
        alignment: Alignment.centerLeft,
        child: _buildTestButton(context, l10n),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: Text(l10n.cancel),
        ),
        const SizedBox(width: kSpacingSmall),
        TextButton(
          onPressed: _testing ? null : _submit,
          child: Text(l10n.submit),
        ),
      ],
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TrackedTextFormField(
              validationController: _formValidation,
              fieldName: _fieldName,
              label: l10n.llm_name,
              isRequired: true,
              controller: _nameController,
            ),
            TrackedEnumFormField(
              validationController: _formValidation,
              fieldName: _fieldProvider,
              label: l10n.llm_provider,
              controller: _providerController,
              enumValues: [for (final preset in LLMProviderPreset.values) preset.name],
              labels: {for (final preset in LLMProviderPreset.values) preset.name: preset.displayName},
              defaultValue: _selectedPreset.name,
              onChanged: (raw) {
                final next = LLMProviderPreset.values.asNameMap()[raw];
                if (next != null) _onProviderChanged(next);
              },
            ),
            TrackedTextFormField(
              validationController: _formValidation,
              fieldName: _fieldBaseUrl,
              label: l10n.llm_base_url,
              isRequired: true,
              controller: _baseUrlController,
              onChanged: (_) => _onConnectionChanged(),
            ),
            TrackedTextFormField(
              validationController: _formValidation,
              fieldName: _fieldApiKey,
              label: l10n.llm_api_key,
              controller: _apiKeyController,
              onChanged: (_) => _onConnectionChanged(),
            ),
            _buildModelField(context, l10n),
            TrackedTextFormField(
              validationController: _formValidation,
              fieldName: _fieldContextWindow,
              label: l10n.llm_context_window,
              controller: _contextWindowController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              contentPadding: const EdgeInsets.fromLTRB(
                kSpacingSmall,
                kSpacingSmall,
                kSpacingTiny,
                kSpacingSmall,
              ),
              suffixText: l10n.llm_context_window_helper,
              validator: (value) {
                if (_parseContextWindowTokens(value ?? '') == null) {
                  return l10n.llm_context_window_invalid;
                }
                return null;
              },
              onChanged: (_) => _clearTestResult(),
            ),
            TrackedSwitchFormField(
              validationController: _formValidation,
              fieldName: _fieldVision,
              label: l10n.llm_vision_support,
              controller: _visionController,
              onChanged: (value) {
                _vision = value;
                _clearTestResult();
              },
            ),
          ],
        ),
      ),
    );
  }
}
