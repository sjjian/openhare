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
              _McpPermissionForm(
                policy: _config.permissions,
                onChanged: _busy ? (_) {} : (policy) => _apply(_config.copyWith(permissions: policy)),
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

/// MCP 权限表单：复用创建数据库弹窗的表单行与开关/输入框组件。
class _McpPermissionForm extends StatefulWidget {
  const _McpPermissionForm({
    required this.policy,
    required this.onChanged,
  });

  final AIPermissionPolicyModel policy;
  final ValueChanged<AIPermissionPolicyModel> onChanged;

  @override
  State<_McpPermissionForm> createState() => _McpPermissionFormState();
}

class _McpPermissionFormState extends State<_McpPermissionForm> {
  final TrackedFormValidationController _validationController = TrackedFormValidationController();
  final Map<AIPermissionCapability, TextEditingController> _capabilityControllers = {};
  late final TextEditingController _maxSessionsController;

  @override
  void initState() {
    super.initState();
    for (final capability in AIPermissionCapability.values) {
      _capabilityControllers[capability] = TextEditingController(text: _enabledText(capability) ? 'true' : 'false');
    }
    _maxSessionsController = TextEditingController(text: '${widget.policy.maxOpenSessions}');
  }

  @override
  void didUpdateWidget(covariant _McpPermissionForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    for (final capability in AIPermissionCapability.values) {
      final enabled = _enabledText(capability);
      final controller = _capabilityControllers[capability]!;
      final next = enabled ? 'true' : 'false';
      if (controller.text != next) controller.text = next;
    }
    if (int.tryParse(_maxSessionsController.text) != widget.policy.maxOpenSessions) {
      _maxSessionsController.text = '${widget.policy.maxOpenSessions}';
    }
  }

  @override
  void dispose() {
    for (final controller in _capabilityControllers.values) {
      controller.dispose();
    }
    _maxSessionsController.dispose();
    _validationController.dispose();
    super.dispose();
  }

  bool _enabledText(AIPermissionCapability capability) {
    return resolveAIPermission(
          policy: widget.policy,
          capability: capability,
          mode: AIPermissionMode.headless,
        ) ==
        AIPermissionDecision.allow;
  }

  void _setCapability(AIPermissionCapability capability, bool allowed) {
    widget.onChanged(
      withAIPermissionRule(
        widget.policy,
        AIPermissionRuleModel(
          capability: capability,
          decision: allowed ? AIPermissionDecision.allow : AIPermissionDecision.deny,
        ),
      ),
    );
  }

  void _setMaxSessions(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits != raw) {
      _maxSessionsController.text = digits;
      _maxSessionsController.selection = TextSelection.collapsed(offset: digits.length);
    }
    final parsed = int.tryParse(digits);
    if (parsed == null) return;
    final clamped = parsed.clamp(0, maxAIPermissionMaxOpenSessions);
    if (clamped != parsed) {
      _maxSessionsController.text = '$clamped';
      _maxSessionsController.selection = TextSelection.collapsed(offset: '$clamped'.length);
    }
    if (clamped == widget.policy.maxOpenSessions) return;
    widget.onChanged(withAIPermissionMaxOpenSessions(widget.policy, clamped));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final domain in AIPermissionDomain.values) ...[
          for (final capability in aiPermissionCapabilitiesOf(domain))
            TrackedSwitchFormField(
              validationController: _validationController,
              fieldName: 'mcp_permission_${capability.name}',
              label: aiPermissionCapabilityLabel(l10n, capability),
              subtitle: aiPermissionCapabilityDescription(l10n, capability),
              labelWidth: 360,
              labelIcon: aiPermissionDomainIcon(domain),
              labelIconColor: aiPermissionDomainColor(context, domain),
              controller: _capabilityControllers[capability]!,
              onChanged: (value) => _setCapability(capability, value),
            ),
        ],
        TrackedTextFormField(
          validationController: _validationController,
          fieldName: 'mcp_permission_max_sessions',
          label: l10n.ai_permission_max_sessions,
          subtitle: l10n.ai_permission_max_sessions_hint,
          labelWidth: 360,
          labelIcon: aiPermissionDomainIcon(AIPermissionDomain.platform),
          labelIconColor: aiPermissionDomainColor(context, AIPermissionDomain.platform),
          controller: _maxSessionsController,
          keyboardType: TextInputType.number,
          onChanged: _setMaxSessions,
        ),
      ],
    );
  }
}
