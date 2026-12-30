import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/models/sessions.dart';
import 'package:client/models/sql_result_detail.dart';
import 'package:client/services/ai/db_session.dart';
import 'package:client/services/ai/session_controller.dart';
import 'package:client/services/ai/side_panel.dart';
import 'package:client/utils/time_format.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/data_grid.dart';
import 'package:client/widgets/divider.dart';
import 'package:client/widgets/empty.dart';
import 'package:client/widgets/scroll.dart';
import 'package:client/widgets/sql_result_view.dart';
import 'package:db_driver/db_driver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sql_editor/sql_editor.dart';
import 'package:sql_parser/parser.dart';

const double _sectionHeaderHeight = 36;

class AISessionSidePanel extends ConsumerStatefulWidget {
  final AISessionDetailModel detail;

  const AISessionSidePanel({super.key, required this.detail});

  @override
  ConsumerState<AISessionSidePanel> createState() => _AISessionSidePanelState();
}

class _AISessionSidePanelState extends ConsumerState<AISessionSidePanel> {
  AISessionModel get session => widget.detail.session;

  AISessionController get _sessionController => AISessionController.getSessionController(widget.detail.sessionId);

  void _resetQueryControllers() {
    final controller = _sessionController;
    controller.resultGridController?.dispose();
    controller.resultGridController = null;
    controller.sqlPreviewController?.dispose();
    controller.sqlPreviewController = null;
  }

  void _selectDbSession(SessionId dbSessionId) {
    final provider = aISidePanelServicesProvider(widget.detail.sessionId);
    if (ref.read(provider).selectedDbSessionId == dbSessionId) return;
    _resetQueryControllers();
    ref.read(provider.notifier).selectDbSession(dbSessionId);
  }

  void _selectQuery(SQLResultDetailModel query) {
    final provider = aISidePanelServicesProvider(widget.detail.sessionId);
    final queryId = query.resultId.value;
    if (ref.read(provider).selectedQueryId == queryId) return;
    _resetQueryControllers();
    ref.read(provider.notifier).selectQuery(queryId);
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

  Future<void> _runDbSessionAction(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  String _resultMetaText(BuildContext context, SQLResultDetailModel query) {
    final l10n = AppLocalizations.of(context)!;
    final parts = <String>[];
    final data = query.data;
    switch (query.state) {
      case SQLExecuteState.init:
      case SQLExecuteState.executing:
        break;
      case SQLExecuteState.done:
        if (data != null) {
          if (data.columns.isEmpty) {
            parts.add(l10n.ai_result_rows_affected(data.affectedRows.toInt()));
          } else {
            parts.add(l10n.ai_result_rows_returned(data.rows.length));
          }
        }
      case SQLExecuteState.error:
        parts.add(l10n.ai_execution_failed);
      case SQLExecuteState.cancel:
        parts.add(l10n.ai_execution_cancelled);
    }
    if (query.executeTime != null) {
      parts.add(query.executeTime!.format());
    }
    return parts.join(' · ');
  }

  String _queryMetaText(BuildContext context, SQLResultDetailModel query) {
    final l10n = AppLocalizations.of(context)!;
    return switch (query.state) {
      SQLExecuteState.init || SQLExecuteState.executing => '',
      SQLExecuteState.done => query.executeTime?.format() ?? l10n.ai_execution_success,
      SQLExecuteState.error => l10n.ai_execution_failed,
      SQLExecuteState.cancel => l10n.ai_execution_cancelled,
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

  AIResultGridController _gridBundleFor(BuildContext context, int queryId, BaseQueryResult data) {
    final controller = _sessionController;
    final existing = controller.resultGridController;
    if (existing != null && existing.queryId == queryId) return existing;
    existing?.dispose();
    final bundle = AIResultGridController(
      queryId: queryId,
      controller: DataGridController(columns: buildSqlResultColumns(context, data)),
      horizontalScrollGroup: KeepOffestLinkedScrollControllerGroup(),
      verticalScrollGroup: KeepOffestLinkedScrollControllerGroup(),
    );
    controller.resultGridController = bundle;
    return bundle;
  }

  Widget _sectionHeader(BuildContext context, Widget child) {
    return Container(
      height: _sectionHeaderHeight,
      padding: const EdgeInsets.symmetric(horizontal: kSpacingSmall),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: child,
    );
  }

  Widget _buildDbSessionsSection(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    List<AIDBSessionModel> dbSessions,
    SessionId? selectedDbSessionId,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dbSessionService = ref.read(aIDBSessionsServiceProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeader(
          context,
          Row(
            children: [
              HugeIcon(icon: HugeIcons.strokeRoundedDatabase, size: kIconSizeSmall, color: scheme.primary),
              const SizedBox(width: kSpacingTiny),
              Text(l10n.ai_db_sessions, style: theme.textTheme.titleSmall, overflow: TextOverflow.ellipsis),
              const SizedBox(width: kSpacingTiny),
              Text(
                '(${dbSessions.length})',
                style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kSpacingTiny, vertical: kSpacingSmall),
          child: dbSessions.isEmpty
              ? Text(
                  l10n.ai_no_sessions,
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 210),
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        for (var i = 0; i < dbSessions.length; i++) ...[
                          if (i > 0) const SizedBox(height: 2),
                          _DbSessionTile(
                            session: dbSessions[i],
                            selected: dbSessions[i].id == selectedDbSessionId,
                            stateColor: _stateColor(context, dbSessions[i].state),
                            onTap: () => _selectDbSession(dbSessions[i].id),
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
        ),
      ],
    );
  }

  Widget _buildQueryRow(
    BuildContext context,
    SQLResultDetailModel query, {
    required DialectType dialect,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final summary = (query.query ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    final meta = _queryMetaText(context, query);
    final sqlStyle = theme.textTheme.labelSmall?.copyWith(fontFamily: 'monospace');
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
                  child: Text.rich(
                    getSQLHighlightTextSpan(dialect, summary, defalutStyle: sqlStyle),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sqlStyle,
                  ),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(width: kSpacingTiny),
                  Text(
                    meta,
                    style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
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
    required DialectType dialect,
    required int? selectedQueryId,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeader(
          context,
          Row(
            children: [
              Icon(Icons.play_circle_outline_rounded, size: kIconSizeSmall, color: scheme.primary),
              const SizedBox(width: kSpacingTiny),
              Text(l10n.ai_runtime_queries, style: theme.textTheme.titleSmall, overflow: TextOverflow.ellipsis),
              const SizedBox(width: kSpacingTiny),
              Text(
                '(${queries.length})',
                style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kSpacingTiny, vertical: kSpacingSmall),
          child: queries.isEmpty
              ? const SizedBox.shrink()
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 168),
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        for (final query in queries)
                          _buildQueryRow(
                            context,
                            query,
                            dialect: dialect,
                            selected: query.resultId.value == selectedQueryId,
                            onTap: () => _selectQuery(query),
                          ),
                      ],
                    ),
                  ),
                ),
        ),
      ],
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
        return SqlResultWaitingView(
          onCancel: query.canKill
              ? () => ref
                    .read(aIDBSessionsServiceProvider.notifier)
                    .cancelQuery(widget.detail.sessionId, query.resultId.value)
              : null,
        );
      case SQLExecuteState.error:
        return SqlResultErrorView(message: query.error ?? l10n.ai_error_tool_failed);
      case SQLExecuteState.cancel:
        return const SqlResultCancelView();
      case SQLExecuteState.done:
        if (data == null || data.columns.isEmpty) {
          return const SqlResultSuccessView();
        }
        final bundle = _gridBundleFor(context, query.resultId.value, data);
        return Padding(
          padding: const EdgeInsets.fromLTRB(0, 0, kSpacingSmall, kSpacingSmall),
          child: DataGrid(
            key: ValueKey('ai-result-${query.resultId.value}'),
            controller: bundle.controller,
            horizontalScrollGroup: bundle.horizontalScrollGroup,
            verticalScrollGroup: bundle.verticalScrollGroup,
          ),
        );
    }
  }

  AISqlPreviewController _sqlPreviewFor(AIDBSessionModel dbSession, SQLResultDetailModel query) {
    final controller = _sessionController;
    final queryId = query.resultId.value;
    final existing = controller.sqlPreviewController;
    if (existing != null && existing.queryId == queryId) return existing;
    existing?.dispose();
    final preview = AISqlPreviewController(
      queryId: queryId,
      sql: query.query ?? '',
      dialect: dbSession.dbType.dialectType,
    );
    controller.sqlPreviewController = preview;
    return preview;
  }

  Widget _buildResultSection(
    BuildContext context,
    AppLocalizations l10n,
    AIDBSessionModel? dbSession,
    SQLResultDetailModel? query,
    AISidePanelModel sidePanel,
    AISidePanelServices sidePanelServices,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeader(
          context,
          Row(
            children: [
              Icon(Icons.grid_on, size: kIconSizeSmall, color: scheme.primary),
              const SizedBox(width: kSpacingTiny),
              Text(l10n.ai_sql_result, style: theme.textTheme.titleSmall, overflow: TextOverflow.ellipsis),
              if (query != null) ...[
                const SizedBox(width: kSpacingSmall),
                Expanded(
                  child: Text(
                    _resultMetaText(context, query),
                    style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ] else
                const Spacer(),
              if (query != null && dbSession != null) ...[
                RectangleIconButton.small(
                  tooltip: l10n.ai_sql_view_sql,
                  icon: Icons.code,
                  backgroundColor: sidePanel.showSqlCode ? scheme.primaryContainer : null,
                  onPressed: () => sidePanelServices.setShowSqlCode(true),
                ),
                RectangleIconButton.small(
                  tooltip: l10n.ai_sql_view_result,
                  icon: Icons.grid_on,
                  backgroundColor: !sidePanel.showSqlCode ? scheme.primaryContainer : null,
                  onPressed: () => sidePanelServices.setShowSqlCode(false),
                ),
              ],
            ],
          ),
        ),
        if (query == null || dbSession == null)
          Expanded(child: SqlResultEmptyView(message: l10n.ai_query_empty))
        else if (sidePanel.showSqlCode)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 0, kSpacingSmall, kSpacingSmall),
              child: _ReadOnlySqlView(
                key: ValueKey('ai-result-sql-${query.resultId.value}'),
                controller: _sqlPreviewFor(dbSession, query),
                dbType: dbSession.dbType,
              ),
            ),
          )
        else
          Expanded(child: _buildQueryBody(context, l10n, query.data, query)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(aIDBSessionsServiceProvider);
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final dbSessions = widget.detail.dbSessions.dbSessions;
    final sidePanelProvider = aISidePanelServicesProvider(widget.detail.sessionId);
    final sidePanel = ref.watch(sidePanelProvider);
    final sidePanelServices = ref.read(sidePanelProvider.notifier);
    ref.listen<AISidePanelModel>(sidePanelProvider, (previous, next) {
      if (previous == null) return;
      if (previous.selectedDbSessionId != next.selectedDbSessionId ||
          previous.selectedQueryId != next.selectedQueryId) {
        _resetQueryControllers();
      }
    });

    final selectedDbSessionId = sidePanel.selectedDbSessionId;
    final selectedDbSession = selectedDbSessionId == null
        ? null
        : dbSessions.firstWhere((dbSession) => dbSession.id == selectedDbSessionId);

    final queries = <SQLResultDetailModel>[
      if (selectedDbSession != null)
        for (final query in widget.detail.dbSessions.queries)
          if (query.resultId.sessionId == selectedDbSession.id) query,
    ]..sort((a, b) => b.resultId.value.compareTo(a.resultId.value));

    final selectedQueryId = sidePanel.selectedQueryId;
    SQLResultDetailModel? selectedQuery;
    if (selectedQueryId != null) {
      for (final query in queries) {
        if (query.resultId.value == selectedQueryId) {
          selectedQuery = query;
          break;
        }
      }
    }

    if (dbSessions.isEmpty) {
      return Container(
        color: theme.colorScheme.surfaceContainerLowest,
        child: EmptyPage(
          child: Text(
            l10n.ai_side_panel_empty,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      );
    }

    return Container(
      color: theme.colorScheme.surfaceContainerLowest,
      child: Column(
        children: [
          _buildDbSessionsSection(context, ref, l10n, dbSessions, selectedDbSessionId),
          const PixelDivider(),
          _buildQueriesSection(
            context,
            l10n,
            queries,
            dialect: selectedDbSession?.dbType.dialectType ?? DialectType.mysql,
            selectedQueryId: selectedQueryId,
          ),
          const PixelDivider(),
          Expanded(
            child: _buildResultSection(
              context,
              l10n,
              selectedDbSession,
              selectedQuery,
              sidePanel,
              sidePanelServices,
            ),
          ),
        ],
      ),
    );
  }
}

class _DbSessionTile extends StatelessWidget {
  final AIDBSessionModel session;
  final bool selected;
  final Color stateColor;
  final VoidCallback onTap;
  final VoidCallback onReconnect;
  final VoidCallback onRemove;

  const _DbSessionTile({
    required this.session,
    required this.selected,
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
    final error = (session.error ?? '').trim();
    final statusIndicator = SizedBox(
      width: kIconSizeSmall,
      height: kIconSizeSmall,
      child: Center(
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
    );
    return Material(
      color: selected ? scheme.primaryContainer : scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        hoverColor: scheme.surfaceContainer,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: kSpacingTiny, vertical: 2),
          child: Row(
            children: [
              if (error.isNotEmpty)
                Tooltip(
                  message: error,
                  child: statusIndicator,
                )
              else
                statusIndicator,
              const SizedBox(width: kSpacingTiny),
              Image.asset(
                connectionMetaMap[session.dbType]!.logoAssertPath,
                width: kIconSizeSmall,
                height: kIconSizeSmall,
              ),
              const SizedBox(width: kSpacingTiny),
              Expanded(
                child: Text(
                  session.instanceName.isEmpty ? '#${session.instanceId.value}' : session.instanceName,
                  style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              RectangleIconButton(
                tooltip: l10n.ai_reconnect,
                icon: Icons.link_rounded,
                iconColor: scheme.primary,
                size: kIconButtonSizeTiny,
                iconSize: kIconSizeSmall,
                padding: 2,
                onPressed: connecting ? null : onReconnect,
              ),
              RectangleIconButton(
                tooltip: l10n.ai_remove,
                icon: Icons.close,
                size: kIconButtonSizeTiny,
                iconSize: kIconSizeSmall,
                padding: 2,
                onPressed: onRemove,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 只读 SQL 预览，直接占满所在区域并保留行号与语法高亮。
class _ReadOnlySqlView extends StatelessWidget {
  final AISqlPreviewController controller;
  final DatabaseType dbType;

  const _ReadOnlySqlView({
    super.key,
    required this.controller,
    required this.dbType,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textStyle = const TextStyle(fontSize: 13, height: 1.4).merge(
      GoogleFonts.robotoMono(
        textStyle: theme.textTheme.bodyMedium,
        color: scheme.onSurface,
        letterSpacing: 0,
      ),
    );
    return SqlEditor(
      controller: controller.editorController,
      scrollController: controller.verticalScrollController,
      horizontalScrollController: controller.horizontalScrollController,
      dialect: dbType.dialectType,
      autofocus: false,
      autocompleteSymbols: false,
      readOnly: true,
      theme: SqlEditorTheme(
        textStyle: textStyle,
        contentPadding: const EdgeInsets.all(kSpacingSmall),
        gutterSpacing: kSpacingTiny,
        gutterTextColor: scheme.onSurfaceVariant,
        gutterHighlightColor: Colors.transparent,
      ),
    );
  }
}
