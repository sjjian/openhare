import 'package:client/models/sessions.dart';
import 'package:client/services/sessions/session_conn.dart';
import 'package:client/services/sessions/session_drawer.dart';
import 'package:client/services/sessions/session_controller.dart';
import 'package:client/services/sessions/session_metadata.dart';
import 'package:client/services/sessions/session_sql_result.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/data_grid.dart';
import 'package:client/widgets/divider.dart';
import 'package:client/widgets/loading.dart';
import 'package:client/widgets/sql_result_view.dart';
import 'package:client/widgets/tab_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class SqlResultTables extends ConsumerWidget {
  const SqlResultTables({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    SessionSQLResultsModel? model = ref.watch(selectedSQLResultTabProvider);
    CommonTabStyle style = CommonTabStyle(
      maxWidth: 100,
      minWidth: 90,
      labelAlign: TextAlign.center,
      color: Theme.of(context).colorScheme.surfaceContainerLow, // sql result tab 的背景色
      selectedColor: Theme.of(context).colorScheme.surfaceContainerHigh, // sql result tab 的选中颜色
      hoverColor: Theme.of(context).colorScheme.surfaceContainer, // sql result tab 的鼠标移入色
    );

    Widget tab = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: CommonTabBar(
            height: 36,
            tabStyle: style,
            onReorder: (oldIndex, newIndex) {
              final sqlResultsServices = ref.read(sQLResultsServicesProvider.notifier);

              sqlResultsServices.reorderSQLResult(model!.sessionId, oldIndex, newIndex);
            },
            tabs: (model != null)
                ? [
                    for (var i = 0; i < model.results.length; i++)
                      CommonTabWrap(
                        label: "${model.results[i].resultId.value}",
                        selected: model.results[i] == model.selected,
                        onTap: () {
                          final result = model.results[i];
                          final sqlResultsServices = ref.read(sQLResultsServicesProvider.notifier);
                          final switching = result.resultId != model.selected?.resultId;

                          sqlResultsServices.selectSQLResult(result.resultId);
                          if (switching &&
                              ref.read(sessionDrawerServicesProvider(model.sessionId)).detailMode ==
                                  DrawerDetailMode.sqlResult) {
                            ref.read(sessionDrawerServicesProvider(model.sessionId).notifier).clearSqlResult();
                            SQLResultController.clearSelectedCells(model.sessionId);
                          }
                        },
                        onDeleted: () {
                          final result = model.results[i];
                          final deletingSelected = model.selected?.resultId == result.resultId;
                          final sqlResultsServices = ref.read(sQLResultsServicesProvider.notifier);
                          sqlResultsServices.deleteSQLResult(result.resultId);
                          if (deletingSelected) {
                            if (ref.read(sessionDrawerServicesProvider(model.sessionId)).detailMode ==
                                DrawerDetailMode.sqlResult) {
                              ref.read(sessionDrawerServicesProvider(model.sessionId).notifier).clearSqlResult();
                            }
                            SQLResultController.clearSelectedCells(model.sessionId);
                          }
                        },
                        avatar: (model.results[i] != model.selected && model.results[i].state == SQLExecuteState.init)
                            ? const Loading.small()
                            : const Icon(
                                size: kIconSizeSmall,
                                Icons.grid_on,
                              ),
                      ),
                  ]
                : [],
          ),
        ),
        const SizedBox(width: kSpacingTiny / 2),
      ],
    );

    return Row(
      children: [
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                alignment: Alignment.centerLeft,
                constraints: const BoxConstraints(maxHeight: 32),
                child: tab,
              ),
              const SizedBox(height: kSpacingTiny),
              const PixelDivider(),
              const Expanded(child: SqlResultTable()),
            ],
          ),
        ),
      ],
    );
  }
}

class SqlResultTable extends ConsumerWidget {
  const SqlResultTable({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(selectedSQLResultProvider);
    if (model == null) {
      return const SqlResultEmptyView();
    }
    if (model.state == SQLExecuteState.done) {
      // 非查询语句没有返回值，此时展示空页面
      if (model.data!.columns.isEmpty) {
        return const SqlResultSuccessView();
      }
      final controller = SQLResultController.sqlResultController(
        model.resultId,
        () => DataGridController(
          columns: buildSqlResultColumns(context, model.data!),
        ),
      );
      return DataGrid(
        key: ValueKey(model.resultId),
        controller: controller.controller,
        horizontalScrollGroup: controller.horizontalScrollGroup,
        verticalScrollGroup: controller.verticalScrollGroup,
        onCellTap: (postion) {
          ref.read(selectedMetadataTreeNodeProvider.notifier).clear();
          ref
              .read(sessionDrawerServicesProvider(model.resultId.sessionId).notifier)
              .showSQLResult(
                result: model.data!.rows[postion.rowIndex].values[postion.columnIndex],
                column: model.data!.rows[postion.rowIndex].columns[postion.columnIndex],
              );
        },
      );
    } else if (model.state == SQLExecuteState.error) {
      return SqlResultErrorView(message: model.error ?? '');
    } else if (model.state == SQLExecuteState.cancel) {
      return const SqlResultCancelView();
    } else {
      final connId = model.connId;
      final canKill = connId != null && model.canKill;
      return SqlResultWaitingView(
        onCancel: canKill
            ? () async {
                await ref.read(sessionConnsServicesProvider.notifier).killQuery(connId);
              }
            : null,
      );
    }
  }
}
