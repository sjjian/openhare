import 'package:client/l10n/app_localizations.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/data_grid.dart';
import 'package:client/widgets/empty.dart';
import 'package:client/widgets/loading.dart';
import 'package:db_driver/db_driver.dart';
import 'package:flutter/material.dart';

/// 根据查询结果列与行构造 [DataGrid] 的列定义。
List<DataGridColumn> buildSqlResultColumns(BuildContext context, BaseQueryResult data) {
  final result = <DataGridColumn>[];
  for (var i = 0; i < data.columns.length; i++) {
    final column = data.columns[i];
    result.add(
      DataGridColumn.autoSize(
        context: context,
        name: column.name,
        dataType: column.dataType(),
        cells: <DataGridCell>[
          for (final row in data.rows)
            DataGridCell(
              data: i < row.values.length ? row.values[i].getSummary() ?? '' : '',
            ),
        ],
      ),
    );
  }
  return result;
}

/// 独立展示一个查询结果表格，自己管理 [DataGridController] 生命周期。
class SqlResultGridView extends StatefulWidget {
  final BaseQueryResult data;
  final void Function(Position position)? onCellTap;

  const SqlResultGridView({
    super.key,
    required this.data,
    this.onCellTap,
  });

  @override
  State<SqlResultGridView> createState() => _SqlResultGridViewState();
}

class _SqlResultGridViewState extends State<SqlResultGridView> {
  DataGridController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    _controller = DataGridController(columns: buildSqlResultColumns(context, widget.data));
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    return DataGrid(
      controller: controller,
      onCellTap: widget.onCellTap,
    );
  }
}

class SqlResultEmptyView extends StatelessWidget {
  final String? message;

  const SqlResultEmptyView({super.key, this.message});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return EmptyPage(
      child: Text(
        message ?? l10n.display_msg_no_data,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant), // 没有数据时显示的文字颜色
      ),
    );
  }
}

class SqlResultSuccessView extends StatelessWidget {
  final String? message;

  const SqlResultSuccessView({super.key, this.message});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.check_circle,
            size: 48,
            color: Theme.of(context).colorScheme.primaryContainer, // SQL执行成功图标颜色
          ),
          const SizedBox(height: kSpacingSmall),
          Text(message ?? l10n.display_msg_execution_success),
        ],
      ),
    );
  }
}

class SqlResultErrorView extends StatelessWidget {
  final String message;

  const SqlResultErrorView({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(kSpacingLarge, kSpacingSmall, kSpacingLarge, kSpacingSmall),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.error,
              size: 48,
              color: theme.colorScheme.errorContainer, // SQL执行错误时图标颜色
            ),
            const SizedBox(height: kSpacingMedium),
            SelectableText(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class SqlResultCancelView extends StatelessWidget {
  const SqlResultCancelView({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(kSpacingLarge, kSpacingSmall, kSpacingLarge, kSpacingSmall),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.error,
              size: 48,
              color: const Color.fromARGB(255, 241, 192, 84), // todo: 颜色统一放, 目前和 explain 按钮使用同样颜色
            ),
            const SizedBox(height: kSpacingMedium),
            Text(
              l10n.display_msg_execution_cancelled,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class SqlResultWaitingView extends StatelessWidget {
  final VoidCallback? onCancel;

  const SqlResultWaitingView({super.key, this.onCancel});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Loading.large(),
          if (onCancel != null) ...[
            const SizedBox(height: kSpacingMedium),
            FilledButton(
              onPressed: onCancel,
              child: Text(l10n.cancel),
            ),
          ],
        ],
      ),
    );
  }
}
