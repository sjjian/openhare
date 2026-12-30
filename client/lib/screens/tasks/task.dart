import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/tasks.dart';
import 'package:client/services/tasks/export_data.dart';
import 'package:client/utils/time_format.dart';
import 'package:client/utils/open_file.dart';
import 'package:client/widgets/button.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/dialog.dart';
import 'package:client/widgets/empty.dart';
import 'package:client/widgets/paginated_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> showTaskListDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return const _TaskListDialogContent();
    },
  );
}

class _TaskListDialogContent extends ConsumerStatefulWidget {
  const _TaskListDialogContent();

  @override
  ConsumerState<_TaskListDialogContent> createState() => _TaskListDialogContentState();
}

class _TaskListDialogContentState extends ConsumerState<_TaskListDialogContent> {
  final _searchTextController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final key = ref.read(exportDataTaskPaginationListProvider).key;
    if (key != null && key.isNotEmpty) {
      _searchTextController.text = key;
    }
  }

  @override
  void dispose() {
    _searchTextController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ExportDataTaskPaginationListModel>(exportDataTaskPaginationListProvider, (_, next) {
      final key = next.key ?? '';
      if (_searchTextController.text != key) {
        _searchTextController.text = key;
      }
    });
    final l10n = AppLocalizations.of(context)!;
    final model = ref.watch(exportDataTaskPaginationListProvider);
    final notifier = ref.read(exportDataTaskPaginationListProvider.notifier);

    return CustomDialog(
      titleIcon: const Icon(Icons.fact_check_outlined),
      title: l10n.export_task,
      trailing: SizedBox(
        width: 200,
        child: SearchBarTheme(
          data: SearchBarThemeData(
            elevation: const WidgetStatePropertyAll(0),
            constraints: const BoxConstraints(minHeight: kIconButtonSizeSmall, maxWidth: 200),
            backgroundColor: WidgetStatePropertyAll(Theme.of(context).colorScheme.surfaceContainerLow),
            side: WidgetStatePropertyAll(BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
          ),
          child: SearchBar(
            controller: _searchTextController,
            onChanged: (value) {
              notifier.changePage(key: value);
            },
            onSubmitted: (value) {
              notifier.changePage(key: value);
            },
            trailing: const [Icon(Icons.search)],
          ),
        ),
      ),
      maxWidth: 1000,
      maxHeight: 640,
      actions: [
        TablePaginatedBar(
          count: model.count,
          filteredCount: model.filteredCount,
          pageSize: model.pageSize,
          pageNumber: model.pageNumber,
          onChange: (pageNumber) {
            notifier.changePage(
              key: _searchTextController.text,
              pageNumber: pageNumber,
            );
          },
        ),
      ],
      content: const TaskTable(),
    );
  }
}

class TaskTable extends ConsumerStatefulWidget {
  const TaskTable({super.key});

  @override
  ConsumerState<TaskTable> createState() => _TaskTableState();
}

class _TaskTableState extends ConsumerState<TaskTable> {
  final Map<int, String> _fileErrors = {};
  final _verticalScrollController = ScrollController();

  String _statusLabel(BuildContext context, TaskStatus status) {
    final l10n = AppLocalizations.of(context)!;
    switch (status) {
      case TaskStatus.pending:
        return l10n.task_status_pending;
      case TaskStatus.running:
        return l10n.task_status_running;
      case TaskStatus.completed:
        return l10n.task_status_completed;
      case TaskStatus.failed:
        return l10n.task_status_failed;
      case TaskStatus.cancelled:
        return l10n.task_status_cancelled;
    }
  }

  Color _statusColor(BuildContext context, TaskStatus status) {
    switch (status) {
      case TaskStatus.pending:
        return Theme.of(context).colorScheme.onSurface; // 导出任务状态为 pending 时，文字颜色
      case TaskStatus.running:
        return Theme.of(context).colorScheme.primary; // 导出任务状态为 running 时，文字颜色
      case TaskStatus.completed:
        return Colors.green.shade200; // todo: 颜色统一放
      case TaskStatus.failed:
        return Theme.of(context).colorScheme.error;
      case TaskStatus.cancelled:
        return Theme.of(context).colorScheme.onSurface; // 导出任务状态为 cancelled 时，文字颜色
    }
  }

  @override
  void dispose() {
    _verticalScrollController.dispose();
    super.dispose();
  }

  Future<void> _openFile(String path, int taskId) async {
    final l10n = AppLocalizations.of(context)!;
    setState(() => _fileErrors.remove(taskId));

    try {
      final success = await openFile(path);
      if (!mounted) return;
      if (!success) {
        setState(() => _fileErrors[taskId] = l10n.error_file_not_found(path));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _fileErrors[taskId] = l10n.error_open_file_failed(e.toString()));
    }
  }

  Future<void> _openFileInFolder(String path, int taskId) async {
    final l10n = AppLocalizations.of(context)!;
    setState(() => _fileErrors.remove(taskId));

    try {
      final success = await openFileInFolder(path);
      if (!mounted) return;
      if (!success) {
        setState(() => _fileErrors[taskId] = l10n.error_file_not_found(path));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _fileErrors[taskId] = l10n.error_open_folder_failed(e.toString()));
    }
  }

  Widget _buildStatusChip(BuildContext context, ExportDataTaskListItemModel task) {
    final status = task.status;
    final color = _statusColor(context, status);
    final isRunning = status == TaskStatus.running;
    final statusText = _statusLabel(context, status);

    final statusWidget = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant), // 状态 chip 边框颜色
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 8,
            height: 8,
            child: isRunning
                ? CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(color),
                  )
                : Container(
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              statusText,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
              ),
            ),
          ),
        ],
      ),
    );

    // 当状态为 running 且有 progressMessage 时，显示 progressMessage 的 tooltip
    if (status == TaskStatus.running) {
      return Tooltip(
        message: task.progressMessage ?? "-",
        child: statusWidget,
      );
    }

    // 当状态为 failed 且有 errorMessage 时，显示 errorMessage 的 tooltip
    if (status == TaskStatus.failed) {
      return Tooltip(
        message: task.errorMessage ?? "-",
        child: statusWidget,
      );
    }

    return statusWidget;
  }

  Widget _buildText(String? text, {bool isPlaceholder = false}) {
    final displayText = text ?? '-';
    return Tooltip(
      message: displayText,
      child: Text(
        displayText,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _buildFileName(
    BuildContext context, {
    required String? fileName,
    String? exportPath,
    String? errorMessage,
    VoidCallback? onFileTap,
  }) {
    if (fileName == null) {
      return _buildText(null, isPlaceholder: true);
    }

    if (exportPath != null && onFileTap != null) {
      final hasError = errorMessage != null;
      final fileColor = hasError
          ? Theme.of(context).colorScheme.error
          : Theme.of(context).colorScheme.primary; // 文件名文字颜色, 有错误时是error色
      final tooltipMessage = errorMessage ?? exportPath;

      return Row(
        children: [
          Expanded(
            child: Tooltip(
              message: tooltipMessage,
              child: GestureDetector(
                onTap: onFileTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(
                    children: [
                      Icon(Icons.file_present_rounded, size: 16, color: fileColor),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          fileName,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: fileColor,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return _buildText(fileName);
  }

  DataRow _buildDataRow(ExportDataTaskListItemModel task) {
    final tasksService = ref.read(exportDataTasksServicesProvider.notifier);
    final fileName = task.fileName;
    final exportPath = task.exportFilePath;
    final instanceName = task.instanceName;
    final schema = task.schema;

    return DataRow(
      cells: [
        DataCell(
          _buildFileName(
            context,
            fileName: fileName,
            exportPath: exportPath,
            errorMessage: _fileErrors[task.id.value],
            onFileTap: exportPath != null ? () => _openFile(exportPath, task.id.value) : null,
          ),
        ),
        DataCell(_buildText(task.desc)),
        DataCell(_buildText(instanceName, isPlaceholder: instanceName == null)),
        DataCell(_buildText(schema, isPlaceholder: schema == null)),
        DataCell(
          Tooltip(
            message: task.createdAt.formatFullDateTime(context),
            child: Text(task.createdAt.formatDateTime(context)),
          ),
        ),
        DataCell(Text(task.duration?.format() ?? '-')),
        DataCell(_buildStatusChip(context, task)),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RectangleIconButton.small(
                tooltip: AppLocalizations.of(context)!.tooltip_open_folder,
                icon: Icons.folder_open,
                onPressed: exportPath != null ? () => _openFileInFolder(exportPath, task.id.value) : null,
              ),
              const SizedBox(width: kSpacingTiny),
              RectangleIconButton.small(
                tooltip: AppLocalizations.of(context)!.tooltip_delete_task,
                icon: Icons.delete,
                onPressed: () => tasksService.deleteTask(task.id),
              ),
            ],
          ),
        ),
      ],
    );
  }

  List<DataColumn> _buildColumns(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return [
      DataColumn(
        label: Text(l10n.task_column_file_name),
        columnWidth: const FlexColumnWidth(2),
      ),
      DataColumn(
        label: Text(l10n.db_instance_desc),
        columnWidth: const FlexColumnWidth(1.5),
      ),
      DataColumn(
        label: Text(l10n.metadata_tree_instance),
        columnWidth: const FlexColumnWidth(),
      ),
      DataColumn(
        label: Text(l10n.metadata_tree_schema),
        columnWidth: const FlexColumnWidth(),
      ),
      DataColumn(
        label: Text(l10n.task_column_created_at),
        columnWidth: const FlexColumnWidth(),
      ),
      DataColumn(
        label: Text(l10n.duration),
        columnWidth: const FlexColumnWidth(),
      ),
      DataColumn(
        label: Text(l10n.task_column_status),
        columnWidth: const FlexColumnWidth(),
      ),
      DataColumn(
        label: Text(l10n.db_instance_op),
        columnWidth: const FlexColumnWidth(),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final model = ref.watch(exportDataTaskPaginationListProvider);

    return model.tasks.isEmpty
        ? EmptyPage(
            child: Text(
              AppLocalizations.of(context)!.task_no_tasks,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant, // 没有任务时显示的文字颜色
              ),
            ),
          )
        : Scrollbar(
            controller: _verticalScrollController,
            child: SingleChildScrollView(
              controller: _verticalScrollController,
              scrollDirection: Axis.vertical,
              child: DataTable(
                checkboxHorizontalMargin: 0,
                horizontalMargin: 0,
                columnSpacing: kSpacingSmall,
                dividerThickness: kDividerThickness,
                showBottomBorder: true,
                columns: _buildColumns(context),
                rows: model.tasks.map(_buildDataRow).toList(),
                sortAscending: false,
                showCheckboxColumn: true,
              ),
            ),
          );
  }
}
