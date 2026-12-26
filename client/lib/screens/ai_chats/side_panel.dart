import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_chat.dart';
import 'package:client/models/instances.dart';
import 'package:client/models/sessions.dart';
import 'package:client/models/sql_result_detail.dart';
import 'package:client/screens/ai_chat/block_sql.dart';
import 'package:client/services/ai/db_session.dart';
import 'package:client/services/instances/instances.dart';
import 'package:client/utils/time_format.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/data_grid.dart';
import 'package:client/widgets/dialog.dart';
import 'package:client/widgets/divider.dart';
import 'package:client/widgets/scroll.dart';
import 'package:client/widgets/sql_result_view.dart';
import 'package:client/widgets/tooltip.dart';
import 'package:db_driver/db_driver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class _ResultGridBundle {
  _ResultGridBundle({
    required this.controller,
    required this.horizontalScrollGroup,
    required this.verticalScrollGroup,
  });

  final DataGridController controller;
  final KeepOffestLinkedScrollControllerGroup horizontalScrollGroup;
  final KeepOffestLinkedScrollControllerGroup verticalScrollGroup;

  void dispose() {
    controller.dispose();
  }
}

class AIChatSidePanel extends ConsumerStatefulWidget {
  final AIChatSessionDetailModel detail;

  const AIChatSidePanel({super.key, required this.detail});

  @override
  ConsumerState<AIChatSidePanel> createState() => _AIChatSidePanelState();
}

class _AIChatSidePanelState extends ConsumerState<AIChatSidePanel> {
  SessionId? _selectedDbSessionId;
  final Map<int, int> _selectedQueryByDbSession = {};
  final Map<int, _ResultGridBundle> _gridBundles = {};

  AIChatSessionModel get session => widget.detail.session;

  @override
  void didUpdateWidget(covariant AIChatSidePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.detail.sessionId != widget.detail.sessionId) {
      _resetForSession();
      return;
    }
    _followLatestQueries(oldWidget.detail, widget.detail);
    _pruneGridBundles(widget.detail);
  }

  @override
  void dispose() {
    _disposeGridBundles();
    super.dispose();
  }

  void _disposeGridBundles() {
    for (final bundle in _gridBundles.values) {
      bundle.dispose();
    }
    _gridBundles.clear();
  }

  void _resetForSession() {
    _selectedDbSessionId = null;
    _selectedQueryByDbSession.clear();
    _disposeGridBundles();
  }

  void _pruneGridBundles(AIChatSessionDetailModel detail) {
    final liveQueryIds = <int>{for (final query in detail.queries) query.resultId.value};
    final removed = <int>[];
    _gridBundles.forEach((queryId, bundle) {
      if (!liveQueryIds.contains(queryId)) {
        bundle.dispose();
        removed.add(queryId);
      }
    });
    for (final queryId in removed) {
      _gridBundles.remove(queryId);
    }
    final liveDbSessionIds = <int>{for (final dbSession in detail.dbSessions) dbSession.id.value};
    _selectedQueryByDbSession.removeWhere((dbSessionId, _) => !liveDbSessionIds.contains(dbSessionId));
  }

  Map<int, int> _latestQueryIds(List<SQLResultDetailModel> queries) {
    final latest = <int, int>{};
    for (final query in queries) {
      final dbSessionId = query.resultId.sessionId.value;
      final queryId = query.resultId.value;
      final current = latest[dbSessionId];
      if (current == null || queryId > current) {
        latest[dbSessionId] = queryId;
      }
    }
    return latest;
  }

  /// 只有用户当前仍跟随最新查询时，新查询执行完成后才自动切换结果。
  void _followLatestQueries(AIChatSessionDetailModel oldDetail, AIChatSessionDetailModel newDetail) {
    final oldLatest = _latestQueryIds(oldDetail.queries);
    final newLatest = _latestQueryIds(newDetail.queries);
    for (final entry in newLatest.entries) {
      final previous = oldLatest[entry.key];
      if (previous == null || entry.value <= previous) continue;
      final current = _selectedQueryByDbSession[entry.key] ?? previous;
      if (current == previous) {
        _selectedQueryByDbSession[entry.key] = entry.value;
      }
    }
  }

  String _stateLabel(BuildContext context, SQLConnectState state) {
    final l10n = AppLocalizations.of(context)!;
    return switch (state) {
      SQLConnectState.connected => l10n.ai_chat_state_connected,
      SQLConnectState.executing => l10n.ai_chat_state_executing,
      SQLConnectState.connecting => l10n.ai_chat_state_connecting,
      SQLConnectState.unHealth => l10n.ai_chat_state_unhealthy,
      SQLConnectState.failed => l10n.ai_chat_state_failed,
      SQLConnectState.disconnected => l10n.ai_chat_state_disconnected,
    };
  }

  Color _stateColor(BuildContext context, SQLConnectState state) {
    final scheme = Theme.of(context).colorScheme;
    return switch (state) {
      SQLConnectState.connected || SQLConnectState.executing => Colors.green.shade600,
      SQLConnectState.connecting => scheme.primary,
      SQLConnectState.failed || SQLConnectState.unHealth => scheme.error,
      SQLConnectState.disconnected => scheme.onSurfaceVariant,
    };
  }

  Future<void> _addSession(BuildContext context, WidgetRef ref) async {
    final result = await showDialog<({InstanceId instanceId, DatabaseRef? schema})>(
      context: context,
      builder: (context) => const _AddDbSessionDialog(),
    );
    if (result == null) return;
    try {
      final opened = await ref
          .read(aIChatDbSessionServiceProvider.notifier)
          .openSession(session.id, instanceId: result.instanceId, schema: result.schema);
      if (!mounted) return;
      setState(() => _selectedDbSessionId = opened.id);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    }
  }

  Future<void> _runDbSessionAction(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _showQueryResult(
    BuildContext context,
    AIChatDbSessionModel dbSession,
    SQLResultDetailModel query,
  ) async {
    final data = query.data;
    if (query.state != SQLExecuteState.done || data == null) return;
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) {
        final theme = Theme.of(context);
        final l10n = AppLocalizations.of(context)!;
        return CustomDialog(
          title: l10n.ai_chat_sql_result,
          subtitle: '${dbSession.instanceName} · #${query.resultId.value}',
          titleIcon: Icon(Icons.table_chart_outlined, size: kIconSizeMedium, color: theme.colorScheme.primary),
          maxWidth: 1100,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.close),
            ),
          ],
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SqlChatField(
                name: '',
                codes: query.query ?? '',
                dbType: dbSession.dbType,
                onRun: null,
                topSpacing: false,
                maxHeight: 120,
                contentPadding: const EdgeInsets.fromLTRB(
                  kSpacingSmall,
                  kSpacingSmall,
                  kIconButtonSizeSmall + kSpacingSmall,
                  kSpacingSmall,
                ),
                actionPadding: const EdgeInsets.all(2),
              ),
              const SizedBox(height: kSpacingSmall),
              Text(
                _resultMetaText(context, query),
                style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: kSpacingSmall),
              Expanded(
                child: data.columns.isEmpty ? const SqlResultSuccessView() : SqlResultGridView(data: data),
              ),
            ],
          ),
        );
      },
    );
  }

  String _resultMetaText(BuildContext context, SQLResultDetailModel query) {
    final l10n = AppLocalizations.of(context)!;
    final parts = <String>[];
    final data = query.data;
    switch (query.state) {
      case SQLExecuteState.init:
      case SQLExecuteState.executing:
        parts.add(l10n.ai_chat_state_executing);
      case SQLExecuteState.done:
        if (data != null) {
          if (data.columns.isEmpty) {
            parts.add(l10n.ai_chat_result_rows_affected(data.affectedRows.toInt()));
          } else {
            parts.add(l10n.ai_chat_result_rows_returned(data.rows.length));
          }
        }
      case SQLExecuteState.error:
        parts.add(l10n.ai_chat_execution_failed);
      case SQLExecuteState.cancel:
        parts.add(l10n.ai_chat_execution_cancelled);
    }
    if (query.executeTime != null) {
      parts.add(query.executeTime!.format());
    }
    return parts.join(' · ');
  }

  String _queryMetaText(BuildContext context, SQLResultDetailModel query) {
    final l10n = AppLocalizations.of(context)!;
    return switch (query.state) {
      SQLExecuteState.init || SQLExecuteState.executing => l10n.ai_chat_state_executing,
      SQLExecuteState.done => query.executeTime?.format() ?? l10n.ai_chat_execution_success,
      SQLExecuteState.error => l10n.ai_chat_execution_failed,
      SQLExecuteState.cancel => l10n.ai_chat_execution_cancelled,
    };
  }

  Widget _queryStateIcon(BuildContext context, SQLResultDetailModel query) {
    final scheme = Theme.of(context).colorScheme;
    if (query.state == SQLExecuteState.executing) {
      return SizedBox(
        width: kIconSizeSmall,
        height: kIconSizeSmall,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: CircularProgressIndicator(strokeWidth: 1.5, color: scheme.primary),
        ),
      );
    }
    return switch (query.state) {
      SQLExecuteState.done => Icon(Icons.check_circle_outline, size: kIconSizeSmall, color: Colors.green.shade600),
      SQLExecuteState.error => Icon(Icons.error_outline, size: kIconSizeSmall, color: scheme.error),
      SQLExecuteState.cancel => Icon(Icons.cancel_outlined, size: kIconSizeSmall, color: scheme.onSurfaceVariant),
      SQLExecuteState.init || SQLExecuteState.executing => Icon(
        Icons.hourglass_bottom,
        size: kIconSizeSmall,
        color: scheme.onSurfaceVariant,
      ),
    };
  }

  _ResultGridBundle _gridBundleFor(BuildContext context, int queryId, BaseQueryResult data) {
    final existing = _gridBundles[queryId];
    if (existing != null) return existing;
    final bundle = _ResultGridBundle(
      controller: DataGridController(columns: buildSqlResultColumns(context, data)),
      horizontalScrollGroup: KeepOffestLinkedScrollControllerGroup(),
      verticalScrollGroup: KeepOffestLinkedScrollControllerGroup(),
    );
    _gridBundles[queryId] = bundle;
    return bundle;
  }

  Widget _buildDbSessionsSection(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    List<AIChatDbSessionModel> dbSessions,
    SessionId? selectedDbSessionId,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dbSessionService = ref.read(aIChatDbSessionServiceProvider.notifier);
    return Padding(
      padding: const EdgeInsets.all(kSpacingSmall),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.storage_outlined, size: kIconSizeSmall, color: scheme.primary),
              const SizedBox(width: kSpacingTiny),
              Text(l10n.ai_chat_db_sessions, style: theme.textTheme.titleSmall, overflow: TextOverflow.ellipsis),
              const SizedBox(width: kSpacingTiny),
              Text(
                '(${dbSessions.length})',
                style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const Spacer(),
              RectangleIconButton.small(
                tooltip: l10n.ai_chat_add_db_session,
                icon: Icons.add,
                onPressed: () => _addSession(context, ref),
              ),
            ],
          ),
          const SizedBox(height: kSpacingSmall),
          if (dbSessions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: kSpacingSmall),
              child: Text(
                l10n.ai_chat_no_sessions,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 210),
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (var i = 0; i < dbSessions.length; i++) ...[
                      if (i > 0) const SizedBox(height: kSpacingTiny),
                      _DbSessionTile(
                        session: dbSessions[i],
                        selected: dbSessions[i].id == selectedDbSessionId,
                        stateLabel: _stateLabel(context, dbSessions[i].state),
                        stateColor: _stateColor(context, dbSessions[i].state),
                        onTap: () => setState(() => _selectedDbSessionId = dbSessions[i].id),
                        onReconnect: () => _runDbSessionAction(
                          context,
                          () => dbSessionService.reconnectSession(session.id, dbSessions[i].id),
                        ),
                        onRemove: () => _runDbSessionAction(
                          context,
                          () => dbSessionService.closeSession(session.id, dbSessions[i].id),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildQueryRow(
    BuildContext context,
    AppLocalizations l10n,
    SQLResultDetailModel query, {
    required bool selected,
    required bool latest,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final summary = (query.query ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? scheme.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          hoverColor: scheme.surfaceContainer,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: kSpacingTiny, vertical: 6),
            child: Row(
              children: [
                _queryStateIcon(context, query),
                const SizedBox(width: kSpacingTiny),
                Expanded(
                  child: TooltipText(
                    text: summary,
                    style: theme.textTheme.labelSmall?.copyWith(fontFamily: 'monospace'),
                  ),
                ),
                if (latest && !selected) ...[
                  const SizedBox(width: kSpacingTiny),
                  Text(
                    l10n.ai_chat_latest_query,
                    style: theme.textTheme.labelSmall?.copyWith(color: scheme.primary),
                  ),
                ],
                const SizedBox(width: kSpacingTiny),
                Text(
                  _queryMetaText(context, query),
                  style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQueriesSection(
    BuildContext context,
    AppLocalizations l10n,
    List<SQLResultDetailModel> queries, {
    required int? selectedQueryId,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final successCount = queries.where((query) => query.state == SQLExecuteState.done).length;
    final failedCount = queries.where((query) => query.state == SQLExecuteState.error).length;
    final latestQueryId = queries.isEmpty ? null : queries.first.resultId.value;
    return Padding(
      padding: const EdgeInsets.fromLTRB(kSpacingSmall, kSpacingSmall, kSpacingSmall, kSpacingSmall),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.query_stats, size: kIconSizeSmall, color: scheme.primary),
              const SizedBox(width: kSpacingTiny),
              Text(l10n.ai_chat_runtime_queries, style: theme.textTheme.titleSmall, overflow: TextOverflow.ellipsis),
              const SizedBox(width: kSpacingTiny),
              Text(
                '(${queries.length})',
                style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const Spacer(),
              if (queries.isNotEmpty)
                Text(
                  '${l10n.ai_chat_execution_success} $successCount · ${l10n.ai_chat_execution_failed} $failedCount',
                  style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
            ],
          ),
          if (queries.isNotEmpty) ...[
            const SizedBox(height: kSpacingSmall),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 168),
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final query in queries)
                      _buildQueryRow(
                        context,
                        l10n,
                        query,
                        selected: query.resultId.value == selectedQueryId,
                        latest: query.resultId.value == latestQueryId,
                        onTap: () => setState(() {
                          _selectedQueryByDbSession[query.resultId.sessionId.value] = query.resultId.value;
                        }),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQueryBody(
    BuildContext context,
    AppLocalizations l10n,
    BaseQueryResult? data,
    SQLResultDetailModel query,
  ) {
    switch (query.state) {
      case SQLExecuteState.init:
      case SQLExecuteState.executing:
        return const SqlResultWaitingView();
      case SQLExecuteState.error:
        return SqlResultErrorView(message: query.error ?? l10n.ai_chat_error_tool_failed);
      case SQLExecuteState.cancel:
        return const SqlResultCancelView();
      case SQLExecuteState.done:
        if (data == null || data.columns.isEmpty) {
          return const SqlResultSuccessView();
        }
        final bundle = _gridBundleFor(context, query.resultId.value, data);
        return Padding(
          padding: const EdgeInsets.fromLTRB(kSpacingSmall, 0, kSpacingSmall, kSpacingSmall),
          child: DataGrid(
            key: ValueKey('ai-chat-result-${query.resultId.value}'),
            controller: bundle.controller,
            horizontalScrollGroup: bundle.horizontalScrollGroup,
            verticalScrollGroup: bundle.verticalScrollGroup,
          ),
        );
    }
  }

  Widget _buildResultSection(
    BuildContext context,
    AppLocalizations l10n,
    AIChatDbSessionModel? dbSession,
    SQLResultDetailModel? query,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(kSpacingSmall, kSpacingSmall, kSpacingSmall, kSpacingTiny),
          child: Row(
            children: [
              Icon(Icons.table_chart_outlined, size: kIconSizeSmall, color: scheme.primary),
              const SizedBox(width: kSpacingTiny),
              Text(l10n.ai_chat_sql_result, style: theme.textTheme.titleSmall, overflow: TextOverflow.ellipsis),
              const Spacer(),
              if (query != null && dbSession != null)
                RectangleIconButton.small(
                  tooltip: l10n.ai_chat_expand_result,
                  icon: Icons.open_in_full,
                  onPressed: () => _showQueryResult(context, dbSession, query),
                ),
            ],
          ),
        ),
        if (query == null || dbSession == null)
          Expanded(child: SqlResultEmptyView(message: l10n.ai_chat_query_empty))
        else
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: kSpacingSmall),
                  child: SqlChatField(
                    name: '',
                    codes: query.query ?? '',
                    dbType: dbSession.dbType,
                    onRun: null,
                    topSpacing: false,
                    maxHeight: 84,
                    contentPadding: const EdgeInsets.fromLTRB(
                      kSpacingSmall,
                      kSpacingSmall,
                      kIconButtonSizeSmall + kSpacingSmall,
                      kSpacingSmall,
                    ),
                    actionPadding: const EdgeInsets.all(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(kSpacingSmall, kSpacingSmall, kSpacingSmall, kSpacingTiny),
                  child: Text(
                    _resultMetaText(context, query),
                    style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Expanded(child: _buildQueryBody(context, l10n, query.data, query)),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(aIChatDbSessionServiceProvider);
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final dbSessions = widget.detail.dbSessions;

    SessionId? selectedDbSessionId = _selectedDbSessionId;
    if (selectedDbSessionId == null || !dbSessions.any((dbSession) => dbSession.id == selectedDbSessionId)) {
      selectedDbSessionId = dbSessions.isEmpty ? null : dbSessions.first.id;
      _selectedDbSessionId = selectedDbSessionId;
    }
    final selectedDbSession = selectedDbSessionId == null
        ? null
        : dbSessions.firstWhere((dbSession) => dbSession.id == selectedDbSessionId);

    final queries = <SQLResultDetailModel>[
      if (selectedDbSession != null)
        for (final query in widget.detail.queries)
          if (query.resultId.sessionId == selectedDbSession.id) query,
    ]..sort((a, b) => b.resultId.value.compareTo(a.resultId.value));

    int? selectedQueryId;
    if (selectedDbSession != null && queries.isNotEmpty) {
      final latestQueryId = queries.first.resultId.value;
      final current = _selectedQueryByDbSession[selectedDbSession.id.value];
      selectedQueryId = current != null && queries.any((query) => query.resultId.value == current)
          ? current
          : latestQueryId;
      _selectedQueryByDbSession[selectedDbSession.id.value] = selectedQueryId;
    } else if (selectedDbSession != null) {
      _selectedQueryByDbSession.remove(selectedDbSession.id.value);
    }

    SQLResultDetailModel? selectedQuery;
    if (selectedQueryId != null) {
      for (final query in queries) {
        if (query.resultId.value == selectedQueryId) {
          selectedQuery = query;
          break;
        }
      }
    }

    return Container(
      color: theme.colorScheme.surfaceContainerLowest,
      child: dbSessions.isEmpty
          ? Column(
              children: [
                _buildDbSessionsSection(context, ref, l10n, dbSessions, selectedDbSessionId),
              ],
            )
          : Column(
              children: [
                _buildDbSessionsSection(context, ref, l10n, dbSessions, selectedDbSessionId),
                const PixelDivider(),
                _buildQueriesSection(context, l10n, queries, selectedQueryId: selectedQueryId),
                const PixelDivider(),
                Expanded(
                  child: _buildResultSection(context, l10n, selectedDbSession, selectedQuery),
                ),
              ],
            ),
    );
  }
}

class _DbSessionTile extends StatelessWidget {
  final AIChatDbSessionModel session;
  final bool selected;
  final String stateLabel;
  final Color stateColor;
  final VoidCallback onTap;
  final VoidCallback onReconnect;
  final VoidCallback onRemove;

  const _DbSessionTile({
    required this.session,
    required this.selected,
    required this.stateLabel,
    required this.stateColor,
    required this.onTap,
    required this.onReconnect,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context)!;
    final connecting = session.state == SQLConnectState.connecting;
    return Material(
      color: selected ? scheme.primaryContainer : scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: selected ? scheme.primary : scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: scheme.surfaceContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kSpacingSmall, kSpacingSmall, kSpacingTiny, kSpacingSmall),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: connecting
                    ? SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2, color: stateColor),
                      )
                    : Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(color: stateColor, shape: BoxShape.circle),
                      ),
              ),
              const SizedBox(width: kSpacingSmall),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.instanceName.isEmpty ? '#${session.instanceId.value}' : session.instanceName,
                      style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        session.dbType.name,
                        session.schema?.toString() ?? l10n.ai_chat_default_schema,
                        stateLabel,
                      ].join(' · '),
                      style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if ((session.error ?? '').trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          session.error!,
                          style: theme.textTheme.labelSmall?.copyWith(color: scheme.error),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RectangleIconButton.tiny(
                    tooltip: l10n.ai_chat_reconnect,
                    icon: Icons.refresh,
                    onPressed: connecting ? null : onReconnect,
                  ),
                  RectangleIconButton.tiny(
                    tooltip: l10n.ai_chat_remove,
                    icon: Icons.close,
                    onPressed: onRemove,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddDbSessionDialog extends ConsumerStatefulWidget {
  const _AddDbSessionDialog();

  @override
  ConsumerState<_AddDbSessionDialog> createState() => _AddDbSessionDialogState();
}

class _AddDbSessionDialogState extends ConsumerState<_AddDbSessionDialog> {
  List<InstanceModel> _instances = const [];
  InstanceId? _selectedInstanceId;
  String _selectedSchema = '';
  List<DatabaseRef> _schemas = const [];
  bool _loadingSchemas = false;
  String? _schemaError;

  @override
  void initState() {
    super.initState();
    _instances = ref.read(instancesServicesProvider.notifier).instances('', pageNumber: 1, pageSize: 200).instances;
    if (_instances.isNotEmpty) {
      _selectedInstanceId = _instances.first.id;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadSchemas(_instances.first.id));
    }
  }

  Future<void> _loadSchemas(InstanceId instanceId) async {
    setState(() {
      _loadingSchemas = true;
      _schemas = const [];
      _selectedSchema = '';
      _schemaError = null;
    });
    try {
      final metadata = await ref.read(instancesServicesProvider.notifier).getMetadata(instanceId);
      if (!mounted || _selectedInstanceId != instanceId) return;
      setState(() {
        _schemas = metadata.schemas;
        _loadingSchemas = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingSchemas = false;
        _schemaError = '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return AlertDialog(
      backgroundColor: theme.colorScheme.surfaceContainerLowest,
      title: Text(l10n.ai_chat_add_db_session, style: theme.textTheme.titleLarge),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_instances.isEmpty)
              Text(l10n.ai_chat_no_instances, style: theme.textTheme.bodyMedium)
            else ...[
              DropdownButtonFormField<InstanceId>(
                initialValue: _selectedInstanceId,
                decoration: InputDecoration(
                  labelText: l10n.ai_chat_instance,
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final instance in _instances)
                    DropdownMenuItem(
                      value: instance.id,
                      child: Text(
                        '${instance.name} (${instance.dbType.name})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _selectedInstanceId = value);
                  _loadSchemas(value);
                },
              ),
              const SizedBox(height: kSpacingMedium),
              DropdownButtonFormField<String>(
                key: ValueKey('schema-${_selectedInstanceId?.value}-${_schemas.length}-${_loadingSchemas ? 1 : 0}'),
                initialValue: _selectedSchema,
                decoration: InputDecoration(
                  labelText: l10n.ai_chat_schema,
                  border: const OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem(value: '', child: Text(l10n.ai_chat_default_schema)),
                  for (final schema in _schemas)
                    DropdownMenuItem(value: schema.toString(), child: Text(schema.toString())),
                ],
                onChanged: _loadingSchemas ? null : (value) => setState(() => _selectedSchema = value ?? ''),
              ),
              if (_loadingSchemas) ...[
                const SizedBox(height: kSpacingSmall),
                const LinearProgressIndicator(minHeight: 2),
              ],
              if (_schemaError != null) ...[
                const SizedBox(height: kSpacingSmall),
                Text(
                  l10n.ai_chat_schema_load_failed,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
                ),
              ],
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _instances.isEmpty || _selectedInstanceId == null
              ? null
              : () {
                  final schemaText = _selectedSchema.trim();
                  Navigator.of(context).pop((
                    instanceId: _selectedInstanceId!,
                    schema: schemaText.isEmpty ? null : DatabaseRef.fromString(schemaText),
                  ));
                },
          child: Text(l10n.confirm),
        ),
      ],
    );
  }
}
