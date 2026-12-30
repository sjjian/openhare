// 报存与session 有关的所有controller, 没想好怎么处理他们，感觉用riverpod 不太好。先自己处理吧

import 'package:client/models/sessions.dart';
import 'package:client/repositories/sessions/sessions.dart';
import 'package:client/services/sessions/sessions.dart';
import 'package:client/widgets/data_grid.dart';
import 'package:client/widgets/split_view.dart';
import 'package:sql_editor/sql_editor.dart';
import 'package:db_driver/db_driver.dart';
import 'package:flutter/material.dart';
import 'package:client/widgets/scroll.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'session_controller.g.dart';

class SessionController {
  // split
  final SplitViewController editorResultSplitViewCtrl;
  final SplitViewController rightSidebarSplitViewCtrl;
  final SplitViewController metadataDetailSplitViewCtrl;

  // sql editor
  final SqlEditorController sqlEditorController;
  final ScrollController sqlEditorScrollController;
  final ScrollController sqlEditorHorizontalScrollController;

  // drawer
  final KeepOffestScrollController metadataTreeScrollController;
  final TextEditingController metadataSearchController;

  SessionController({
    required this.editorResultSplitViewCtrl,
    required this.rightSidebarSplitViewCtrl,
    required this.metadataDetailSplitViewCtrl,
    required this.sqlEditorController,
    required this.sqlEditorScrollController,
    required this.sqlEditorHorizontalScrollController,
    required this.metadataTreeScrollController,
    required this.metadataSearchController,
  });

  static Map<SessionId, SessionController> cache = {};

  static SessionController init(SessionId sessionId, DatabaseType dbType, String code) {
    if (cache.containsKey(sessionId)) {
      return cache[sessionId]!;
    }
    final sqlEditorController = SqlEditorController(
      text: code,
      dialectType: dbType.dialectType,
    );

    final controller = SessionController(
      editorResultSplitViewCtrl: SplitViewController(secondSize: 500, firstMinSize: 100, secondMinSize: 140),
      rightSidebarSplitViewCtrl: SplitViewController(secondSize: 400, firstMinSize: 300, secondMinSize: 360),
      metadataDetailSplitViewCtrl: SplitViewController(
        // 右侧元数据区上下各留 5px，详情栏比左侧 SQL 结果区少 5px 时两者分割线顶部对齐
        secondSize: 495,
        firstMinSize: 95,
        secondMinSize: 135,
      ),
      // sql editor
      sqlEditorController: sqlEditorController,
      sqlEditorScrollController: ScrollController(),
      sqlEditorHorizontalScrollController: ScrollController(),
      // drawer
      metadataTreeScrollController: KeepOffestScrollController(),
      metadataSearchController: TextEditingController(),
    );
    cache[sessionId] = controller;
    return controller;
  }

  static SessionController? getSessionController(SessionId sessionId) {
    return cache[sessionId];
  }

  static void removeSessionController(SessionId sessionId) {
    if (cache.containsKey(sessionId)) {
      cache[sessionId]!.editorResultSplitViewCtrl.dispose();
      cache[sessionId]!.rightSidebarSplitViewCtrl.dispose();
      cache[sessionId]!.metadataDetailSplitViewCtrl.dispose();
      // sql editor
      cache[sessionId]!.sqlEditorController.dispose();
      cache[sessionId]!.sqlEditorScrollController.dispose();
      cache[sessionId]!.sqlEditorHorizontalScrollController.dispose();
      // drawer
      cache[sessionId]!.metadataTreeScrollController.dispose();
      cache[sessionId]!.metadataSearchController.dispose();
      // remove cache
      cache.remove(sessionId);
    }
  }
}

class SQLResultController {
  final DataGridController controller;

  /// 表格滚动控制器
  final KeepOffestLinkedScrollControllerGroup horizontalScrollGroup;
  final KeepOffestLinkedScrollControllerGroup verticalScrollGroup;

  SQLResultController({
    required this.controller,
    required this.horizontalScrollGroup,
    required this.verticalScrollGroup,
  });

  static Map<ResultId, SQLResultController> cache = {};

  // 使用init回调，如果存在则跳过初始化
  static SQLResultController sqlResultController(ResultId resultId, DataGridController Function() init) {
    if (cache.containsKey(resultId)) {
      return cache[resultId]!;
    }
    final controller = SQLResultController(
      controller: init(),
      horizontalScrollGroup: KeepOffestLinkedScrollControllerGroup(),
      verticalScrollGroup: KeepOffestLinkedScrollControllerGroup(),
    );
    cache[resultId] = controller;
    return controller;
  }

  static void removeSQLResultController(ResultId resultId) {
    if (cache.containsKey(resultId)) {
      cache[resultId]!.controller.dispose();
      cache.remove(resultId);
    }
  }

  /// 清除某个会话所有结果表格的单元格选中状态。
  static void clearSelectedCells(SessionId sessionId) {
    for (final entry in cache.entries) {
      if (entry.key.sessionId != sessionId) continue;
      entry.value.controller.clearSelectedCell();
    }
  }
}

@Riverpod(keepAlive: true)
class SelectedSessionControllerNotifier extends _$SelectedSessionControllerNotifier {
  @override
  SessionController build() {
    SessionDetailModel? sessionDetailModel = ref.watch(selectedSessionDetailProvider);
    if (sessionDetailModel == null) {
      return SessionController.init(SessionId(value: 0), DatabaseType.mysql, "");
    }
    final code = ref.watch(sessionRepoProvider).getCode(sessionDetailModel.sessionId);
    return SessionController.init(
      sessionDetailModel.sessionId,
      sessionDetailModel.dbType ?? DatabaseType.mysql,
      code ?? "",
    );
  }
}
