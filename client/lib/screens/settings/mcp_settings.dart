import 'dart:convert';

import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_config.dart';
import 'package:client/screens/ai_agent/permission_ui.dart';
import 'package:client/services/ai/mcp.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/code_highlight.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/divider.dart';
import 'package:client/widgets/form.dart';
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
  final FocusNode _portFocusNode = FocusNode();
  bool _initialized = false;
  bool _busy = false;
  McpConfigModel? _pendingConfig;

  @override
  void initState() {
    super.initState();
    _portFocusNode.addListener(_handlePortFocusChanged);
  }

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
    _portFocusNode.removeListener(_handlePortFocusChanged);
    _portFocusNode.dispose();
    _portController.dispose();
    super.dispose();
  }

  void _handlePortFocusChanged() {
    if (!_portFocusNode.hasFocus) {
      _applyPortIfChanged();
    }
  }

  void _applyPortIfChanged() {
    if (!_initialized) return;
    final parsed = int.tryParse(_portController.text.trim());
    if (parsed == null) {
      if (_portController.text != _config.port.toString()) {
        _portController.text = _config.port.toString();
      }
      return;
    }
    final normalized = parsed.clamp(1, 65535);
    if (_portController.text != normalized.toString()) {
      _portController.text = normalized.toString();
    }
    if (normalized != _config.port) {
      _apply(_config.copyWith(port: normalized));
    }
  }

  Future<void> _apply(McpConfigModel target) async {
    setState(() {
      _config = target;
      _pendingConfig = target;
    });
    if (_busy) return;
    setState(() => _busy = true);
    try {
      while (_pendingConfig != null) {
        final next = _pendingConfig!;
        _pendingConfig = null;
        await ref.read(mcpServiceProvider.notifier).updateConfig(next);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  bool _isAllowed(McpConfigModel config, AIPermissionAction action) {
    return resolveAIPermission(
          policy: config.permissions,
          type: AIPermissionTypes.toolCall,
          action: action,
          mode: AIPermissionMode.headless,
        ) ==
        AIPermissionDecision.allow;
  }

  String _buildMcpConfigJson() {
    final port = _config.port.clamp(1, 65535);
    return const JsonEncoder.withIndent('  ').convert({
      'mcpServers': {
        mcpServerName: {
          'type': 'http',
          'url': 'http://127.0.0.1:$port/mcp',
          'headers': {'Authorization': 'Bearer ${_config.token}'},
        },
      },
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(mcpServiceProvider);
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final service = ref.read(mcpServiceProvider.notifier);
    final running = service.isRunning;
    final error = service.error;
    final configJson = _buildMcpConfigJson();

    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kSettingsContentMaxWidth),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 140,
                    child: Text(l10n.mcp_enabled, style: theme.textTheme.bodyMedium),
                  ),
                  _McpStatusBadge(
                    running: running,
                    label: running ? l10n.mcp_status_running : l10n.mcp_status_stopped,
                  ),
                  const Spacer(),
                  Switch(
                    value: _config.enabled,
                    onChanged: _busy ? null : (value) => _apply(_config.copyWith(enabled: value)),
                  ),
                ],
              ),
              const SizedBox(height: kSpacingSmall),
              _McpFieldRow(
                label: l10n.mcp_port,
                child: TextField(
                  controller: _portController,
                  focusNode: _portFocusNode,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: theme.textTheme.bodyMedium,
                  onSubmitted: (_) => _applyPortIfChanged(),
                  onTapOutside: (_) => _portFocusNode.unfocus(),
                  decoration: TrackedTextFormField.denseInputDecoration(
                    context,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
              ),
              const SizedBox(height: kSpacingSmall),
              _McpFieldRow(
                label: l10n.mcp_config,
                crossAxisAlignment: CrossAxisAlignment.start,
                labelPadding: const EdgeInsets.only(top: 8),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  decoration: denseFieldBoxDecoration(context),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      JsonCodeText(
                        configJson,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          height: 1.5,
                        ),
                      ),
                      Positioned(
                        top: -4,
                        right: -4,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            RectangleIconButton.small(
                              tooltip: l10n.mcp_reset_token,
                              icon: Icons.refresh,
                              onPressed: _busy ? null : () => _apply(_config.copyWith(token: const Uuid().v4())),
                            ),
                            RectangleIconButton.small(
                              tooltip: l10n.mcp_copy_config,
                              icon: Icons.copy,
                              onPressed: () async {
                                await Clipboard.setData(ClipboardData(text: configJson));
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(l10n.mcp_config_copied)),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: kSpacingLarge),
              Text(l10n.mcp_capabilities, style: theme.textTheme.titleMedium),
              const SizedBox(height: kSpacingSmall),
              const PixelDivider(),
              const SizedBox(height: kSpacingMedium),
              Column(
                children: [
                  for (final action in AIPermissionAction.values)
                    Padding(
                      padding: EdgeInsets.only(
                        top: action == AIPermissionAction.values.first ? 0 : kSpacingSmall,
                      ),
                      child: _McpPermissionRow(
                        label: aiPermissionActionLabel(l10n, action),
                        description: aiPermissionActionDescription(l10n, action),
                        scopes: aiPermissionActionScopes(action),
                        selected: _isAllowed(_config, action),
                        onChanged: _busy
                            ? null
                            : (checked) {
                                final next = withAIPermissionRule(
                                  _config.permissions,
                                  AIPermissionRuleModel(
                                    permissionTypeId: AIPermissionTypes.toolCall.id,
                                    action: action,
                                    decision: checked ? AIPermissionDecision.allow : AIPermissionDecision.deny,
                                  ),
                                );
                                _apply(_config.copyWith(permissions: next));
                              },
                      ),
                    ),
                ],
              ),
              if (error != null && error.trim().isNotEmpty) ...[
                const SizedBox(height: kSpacingMedium),
                Text(
                  error,
                  style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.error),
                ),
              ],
              const SizedBox(height: kSpacingMedium),
            ],
          ),
        ),
      ),
    );
  }
}

class _McpStatusBadge extends StatelessWidget {
  const _McpStatusBadge({
    required this.running,
    required this.label,
  });

  final bool running;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = running ? Colors.green.shade600 : colorScheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _McpFieldRow extends StatelessWidget {
  const _McpFieldRow({
    required this.label,
    required this.child,
    this.crossAxisAlignment = CrossAxisAlignment.center,
    this.labelPadding,
  });

  final String label;
  final Widget child;
  final CrossAxisAlignment crossAxisAlignment;
  final EdgeInsetsGeometry? labelPadding;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: crossAxisAlignment,
      children: [
        Padding(
          padding: labelPadding ?? EdgeInsets.zero,
          child: SizedBox(
            width: 140,
            child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

class _McpPermissionRow extends StatelessWidget {
  const _McpPermissionRow({
    required this.label,
    required this.description,
    required this.scopes,
    required this.selected,
    required this.onChanged,
  });

  final String label;
  final String description;
  final List<AIPermissionActionScope> scopes;
  final bool selected;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final enabled = onChanged != null;
    final l10n = AppLocalizations.of(context)!;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: CheckboxListTile(
        value: selected,
        onChanged: enabled ? (checked) => onChanged!(checked ?? false) : null,
        controlAffinity: ListTileControlAffinity.trailing,
        contentPadding: EdgeInsets.zero,
        dense: true,
        visualDensity: VisualDensity.compact,
        title: Row(
          children: [
            Text(label, style: theme.textTheme.bodyMedium),
            for (final scope in scopes) ...[
              const SizedBox(width: 6),
              _McpPermissionScopeTag(
                label: aiPermissionActionScopeLabel(l10n, scope),
                isSql: scope == AIPermissionActionScope.sql,
              ),
            ],
          ],
        ),
        subtitle: Text(
          description,
          style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _McpPermissionScopeTag extends StatelessWidget {
  const _McpPermissionScopeTag({
    required this.label,
    required this.isSql,
  });

  final String label;
  final bool isSql;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final color = isSql ? colorScheme.primary : colorScheme.onSurfaceVariant;
    final background = isSql ? colorScheme.primary.withValues(alpha: 0.12) : colorScheme.surfaceContainerHighest;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
