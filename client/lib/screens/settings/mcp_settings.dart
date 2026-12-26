import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_chat_permission.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/repositories/ai/permission.dart';
import 'package:client/screens/ai_chat/permission_ui.dart';
import 'package:client/services/ai/mcp.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/divider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

class MCPSettingPage extends ConsumerStatefulWidget {
  const MCPSettingPage({super.key});

  @override
  ConsumerState<MCPSettingPage> createState() => _MCPSettingPageState();
}

class _MCPSettingPageState extends ConsumerState<MCPSettingPage> {
  late McpConfigModel _config;
  late final TextEditingController _portController;
  bool _initialized = false;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final service = ref.read(mcpServiceProvider.notifier);
    _config = service.config;
    if (_config.token.trim().isEmpty) {
      _config = _config.copyWith(token: const Uuid().v4());
    }
    _portController = TextEditingController(text: _config.port.toString());
  }

  @override
  void dispose() {
    _portController.dispose();
    super.dispose();
  }

  Future<void> _apply({McpConfigModel? next}) async {
    if (_busy) return;
    final port = int.tryParse(_portController.text.trim()) ?? _config.port;
    final normalizedPort = port.clamp(1, 65535);
    final target = (next ?? _config).copyWith(port: normalizedPort);
    setState(() {
      _busy = true;
      _config = target;
    });
    try {
      await ref.read(mcpServiceProvider.notifier).updateConfig(target);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  bool _isAllowed(McpConfigModel config, AIChatPermissionAction action) {
    return resolveAIChatPermission(
          policy: config.permissions,
          type: AIChatPermissionTypes.toolCall,
          action: action,
          mode: AIChatPermissionMode.headless,
        ) ==
        AIChatPermissionDecision.allow;
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(mcpServiceProvider);
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final service = ref.read(mcpServiceProvider.notifier);
    final running = service.isRunning;
    final error = service.error;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.mcp_title, style: theme.textTheme.titleMedium),
          const SizedBox(height: kSpacingSmall),
          const PixelDivider(),
          const SizedBox(height: kSpacingMedium),
          Text(
            l10n.mcp_description,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: kSpacingMedium),
          Row(
            children: [
              Expanded(
                child: Text(l10n.mcp_enabled, style: theme.textTheme.bodyMedium),
              ),
              Switch(
                value: _config.enabled,
                onChanged: _busy ? null : (value) => _apply(next: _config.copyWith(enabled: value)),
              ),
            ],
          ),
          const SizedBox(height: kSpacingSmall),
          Row(
            children: [
              SizedBox(
                width: 140,
                child: Text(l10n.mcp_status, style: theme.textTheme.bodyMedium),
              ),
              Text(
                running ? l10n.mcp_status_running : l10n.mcp_status_stopped,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: running ? Colors.green.shade600 : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: kSpacingSmall),
          Row(
            children: [
              SizedBox(
                width: 140,
                child: Text(l10n.mcp_url, style: theme.textTheme.bodyMedium),
              ),
              Expanded(
                child: SelectableText(
                  'http://127.0.0.1:${_config.port.clamp(1, 65535)}/mcp',
                  style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
                ),
              ),
            ],
          ),
          const SizedBox(height: kSpacingSmall),
          Row(
            children: [
              SizedBox(
                width: 140,
                child: Text(l10n.mcp_port, style: theme.textTheme.bodyMedium),
              ),
              SizedBox(
                width: 120,
                child: TextField(
                  controller: _portController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: kSpacingSmall),
          Row(
            children: [
              SizedBox(
                width: 140,
                child: Text(l10n.mcp_token, style: theme.textTheme.bodyMedium),
              ),
              Expanded(
                child: SelectableText(
                  _config.token,
                  style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
                ),
              ),
              RectangleIconButton.small(
                tooltip: l10n.mcp_copy_token,
                icon: Icons.copy,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: _config.token));
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.mcp_copy_token)),
                  );
                },
              ),
              RectangleIconButton.small(
                tooltip: l10n.mcp_reset_token,
                icon: Icons.refresh,
                onPressed: _busy
                    ? null
                    : () {
                        setState(() {
                          _config = _config.copyWith(token: const Uuid().v4());
                        });
                      },
              ),
            ],
          ),
          const SizedBox(height: kSpacingMedium),
          Text(l10n.mcp_capabilities, style: theme.textTheme.titleSmall),
          const SizedBox(height: kSpacingTiny),
          Wrap(
            spacing: kSpacingMedium,
            children: [
              for (final action in AIChatPermissionAction.values)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Checkbox(
                      value: _isAllowed(_config, action),
                      onChanged: _busy
                          ? null
                          : (checked) {
                              final next = withPermissionRule(
                                _config.permissions,
                                AIChatPermissionRuleModel(
                                  permissionTypeId: AIChatPermissionTypes.toolCall.id,
                                  action: action,
                                  decision: checked == true
                                      ? AIChatPermissionDecision.allow
                                      : AIChatPermissionDecision.deny,
                                ),
                              );
                              setState(() => _config = _config.copyWith(permissions: next));
                            },
                    ),
                    Text(aiChatPermissionActionLabel(l10n, action), style: theme.textTheme.bodySmall),
                  ],
                ),
            ],
          ),
          if (error != null && error.trim().isNotEmpty) ...[
            const SizedBox(height: kSpacingSmall),
            Text(
              error,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
            ),
          ],
          const SizedBox(height: kSpacingMedium),
          FilledButton(
            onPressed: _busy ? null : () => _apply(),
            child: Text(l10n.mcp_apply),
          ),
        ],
      ),
    );
  }
}
