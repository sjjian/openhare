import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/widgets/chat_list_view.dart';
import 'package:client/widgets/data_grid.dart';
import 'package:client/widgets/mention_text.dart';
import 'package:client/widgets/scroll.dart';
import 'package:client/widgets/split_view.dart';
import 'package:flutter/foundation.dart';
import 'package:sql_editor/sql_editor.dart';
import 'package:sql_parser/parser.dart';

/// AI 对话输入区的跨会话草稿状态。
///
/// 文本与 mention segments 由 [textController] 持有，待发送图片与其一起缓存。
class AIInputController extends ChangeNotifier {
  AIInputController() : textController = MentionTextEditingController();

  final MentionTextEditingController textController;
  final List<LlmImage> _pendingImages = [];

  List<LlmImage> get pendingImages => List<LlmImage>.unmodifiable(_pendingImages);

  void addImages(Iterable<LlmImage> images) {
    final added = images.toList(growable: false);
    if (added.isEmpty) return;
    _pendingImages.addAll(added);
    notifyListeners();
  }

  void removeImage(LlmImage image) {
    final before = _pendingImages.length;
    _pendingImages.removeWhere((item) => item.id == image.id);
    if (_pendingImages.length != before) {
      notifyListeners();
    }
  }

  void clearImages() {
    if (_pendingImages.isEmpty) return;
    _pendingImages.clear();
    notifyListeners();
  }

  void clearDraft() {
    textController.clear();
    clearImages();
  }

  @override
  void dispose() {
    textController.dispose();
    super.dispose();
  }
}

/// 当前查询结果的表格控制器与滚动组，一个 AI 会话共享一组。
class AIResultGridController {
  AIResultGridController({
    required this.queryId,
    required this.controller,
    required this.horizontalScrollGroup,
    required this.verticalScrollGroup,
  });

  final int queryId;
  final DataGridController controller;
  final KeepOffestLinkedScrollControllerGroup horizontalScrollGroup;
  final KeepOffestLinkedScrollControllerGroup verticalScrollGroup;

  void dispose() {
    controller.dispose();
  }
}

/// 右侧栏当前查询的只读 SQL 预览控制器与滚动位置。
class AISqlPreviewController {
  AISqlPreviewController({
    required this.queryId,
    required String sql,
    required DialectType dialect,
  }) : editorController = SqlEditorController(text: sql, dialectType: dialect),
       verticalScrollController = KeepOffestScrollController(),
       horizontalScrollController = KeepOffestScrollController();

  final int queryId;
  final SqlEditorController editorController;
  final KeepOffestScrollController verticalScrollController;
  final KeepOffestScrollController horizontalScrollController;

  void dispose() {
    editorController.dispose();
    verticalScrollController.dispose();
    horizontalScrollController.dispose();
  }
}

/// 缓存与单个 AI 会话有关的 UI controller。
///
/// 业务数据仍由 Riverpod service/repo 管理；这里只持有切换 tab 或离开页面后
/// 需要保留的 controller。
class AISessionController {
  AISessionController._(this.sessionId)
    : sidebarSplitViewController = SplitViewController(
        secondSize: 400,
        firstMinSize: 360,
        secondMinSize: 360,
      ),
      chatScrollController = ChatScrollController(),
      inputController = AIInputController();

  final AISessionId sessionId;

  // split
  final SplitViewController sidebarSplitViewController;

  // chat
  final ChatScrollController chatScrollController;
  final AIInputController inputController;

  // side panel
  AIResultGridController? resultGridController;
  AISqlPreviewController? sqlPreviewController;

  static final Map<AISessionId, AISessionController> cache = {};

  static AISessionController getSessionController(AISessionId sessionId) {
    final cached = cache[sessionId];
    if (cached != null) return cached;
    final controller = AISessionController._(sessionId);
    cache[sessionId] = controller;
    return controller;
  }

  static void removeSessionController(AISessionId sessionId) {
    cache.remove(sessionId)?.dispose();
  }

  void dispose() {
    sidebarSplitViewController.dispose();
    chatScrollController.dispose();
    inputController.dispose();
    resultGridController?.dispose();
    resultGridController = null;
    sqlPreviewController?.dispose();
    sqlPreviewController = null;
  }
}
