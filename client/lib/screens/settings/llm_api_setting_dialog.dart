import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/dialog.dart';
import 'package:flutter/material.dart';

// todo: 表单输入框抽取公共库
InputDecoration _buildDialogInputDecoration(BuildContext context, {required String labelText}) {
  final defaultBorder = OutlineInputBorder(
    borderSide: BorderSide(
      color: Theme.of(context).colorScheme.outline,
    ),
  );
  final errorBorderStyle = OutlineInputBorder(
    borderSide: BorderSide(
      color: Theme.of(context).colorScheme.error,
    ),
  );

  return InputDecoration(
    labelText: labelText,
    border: defaultBorder,
    enabledBorder: defaultBorder,
    disabledBorder: defaultBorder,
    focusedBorder: defaultBorder,
    errorBorder: errorBorderStyle,
    focusedErrorBorder: errorBorderStyle,
  );
}

void showLLMApiSettingDialog(
  BuildContext context,
  String title,
  LLMAgentModel? model,
  Function(LLMAgentSettingModel) onSubmit,
) {
  final nameController = TextEditingController(text: model?.setting.name);
  final baseUrlController = TextEditingController(text: model?.setting.baseUrl);
  final apiKeyController = TextEditingController(text: model?.setting.apiKey);
  final modelNameController = TextEditingController(text: model?.setting.modelName);
  final contextWindowController = TextEditingController(
    text: '${model?.setting.contextWindow ?? 128000}',
  );
  var selectedPreset = model?.setting.provider ?? LLMProviderPreset.custom;
  var vision = model?.setting.vision ?? false;
  if (baseUrlController.text.trim().isEmpty) {
    baseUrlController.text = selectedPreset.defaultBaseUrl;
  }
  if (modelNameController.text.trim().isEmpty) {
    modelNameController.text = selectedPreset.defaultModel;
  }

  showDialog(
    context: context,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return CustomDialog(
            title: title,
            subtitle: AppLocalizations.of(context)!.llm_api_only_openai_compatible,
            titleIcon: Icon(Icons.extension, color: Theme.of(context).colorScheme.primary),
            maxWidth: 640,
            maxHeight: 640,
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(context).pop();
                },
                child: Text(AppLocalizations.of(context)!.cancel),
              ),
              const SizedBox(width: kSpacingSmall),
              TextButton(
                onPressed: () {
                  final contextWindow = int.tryParse(contextWindowController.text.trim()) ?? 128000;
                  onSubmit(
                    LLMAgentSettingModel(
                      name: nameController.text.trim().isEmpty
                          ? selectedPreset.displayName
                          : nameController.text.trim(),
                      baseUrl: baseUrlController.text.trim(),
                      apiKey: apiKeyController.text.trim(),
                      modelName: modelNameController.text.trim(),
                      provider: selectedPreset,
                      vision: vision,
                      contextWindow: contextWindow > 0 ? contextWindow : 128000,
                    ),
                  );
                  Navigator.of(context).pop();
                },
                child: Text(AppLocalizations.of(context)!.submit),
              ),
            ],
            content: SingleChildScrollView(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameController,
                    decoration: _buildDialogInputDecoration(
                      context,
                      labelText: 'Name',
                    ),
                  ),
                  const SizedBox(height: kSpacingMedium),
                  DropdownButtonFormField<LLMProviderPreset>(
                    initialValue: selectedPreset,
                    decoration: _buildDialogInputDecoration(
                      context,
                      labelText: 'Provider',
                    ),
                    items: [
                      for (final preset in LLMProviderPreset.values)
                        DropdownMenuItem(
                          value: preset,
                          child: Text(preset.displayName),
                        ),
                    ],
                    onChanged: (value) {
                      if (value == null || value == selectedPreset) return;
                      final previous = selectedPreset;
                      setState(() {
                        selectedPreset = value;
                        if (baseUrlController.text.trim().isEmpty ||
                            baseUrlController.text.trim() == previous.defaultBaseUrl) {
                          baseUrlController.text = selectedPreset.defaultBaseUrl;
                        }
                        if (modelNameController.text.trim().isEmpty ||
                            modelNameController.text.trim() == previous.defaultModel) {
                          modelNameController.text = selectedPreset.defaultModel;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: kSpacingMedium),
                  TextField(
                    controller: baseUrlController,
                    decoration: _buildDialogInputDecoration(
                      context,
                      labelText: 'Base URL',
                    ),
                  ),
                  const SizedBox(height: kSpacingMedium),
                  TextField(
                    controller: apiKeyController,
                    decoration: _buildDialogInputDecoration(
                      context,
                      labelText: 'API Key',
                    ),
                  ),
                  const SizedBox(height: kSpacingMedium),
                  TextField(
                    controller: modelNameController,
                    decoration: _buildDialogInputDecoration(
                      context,
                      labelText: 'Model',
                    ),
                  ),
                  if (selectedPreset.suggestedModels.isNotEmpty) ...[
                    const SizedBox(height: kSpacingSmall),
                    Wrap(
                      spacing: kSpacingTiny,
                      runSpacing: kSpacingTiny,
                      children: [
                        for (final suggestion in selectedPreset.suggestedModels)
                          ActionChip(
                            label: Text(suggestion),
                            onPressed: () {
                              modelNameController.text = suggestion;
                              setState(() {});
                            },
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: kSpacingMedium),
                  TextField(
                    controller: contextWindowController,
                    keyboardType: TextInputType.number,
                    decoration: _buildDialogInputDecoration(
                      context,
                      labelText: 'Context window (tokens)',
                    ),
                  ),
                  const SizedBox(height: kSpacingSmall),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Supports image input (vision)',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                      Switch(
                        value: vision,
                        onChanged: (value) => setState(() => vision = value),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
