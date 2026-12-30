import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_agent.dart';
import 'package:client/models/ai_permission.dart';
import 'package:client/screens/ai_agent/interaction_cards.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

AIAgentApprovalModel _approval(
  String method,
  AIPermissionAction action, {
  Map<String, Object?>? arguments,
}) {
  return AIAgentApprovalModel(
    permission: AIPermissionApprovalRequestModel(
      id: 'req-1',
      type: AIPermissionTypes.toolCall,
      action: action,
      target: method,
    ),
    toolCall: LlmToolCall(
      id: 'call-1',
      name: method,
      arguments: jsonEncode(arguments ?? const <String, Object?>{}),
    ),
  );
}

Widget _wrap(Widget child) {
  return ProviderScope(
    child: MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Center(child: SizedBox(width: 600, child: child)),
      ),
    ),
  );
}

void main() {
  testWidgets('approval cards use localized titles and action-specific confirm labels', (tester) async {
    final semantics = tester.ensureSemantics();
    final cases = <(String, AIPermissionAction, String, String, Map<String, Object?>?)>[
      (
        'queries_run',
        AIPermissionAction.write,
        '执行 SQL 语句',
        '执行',
        {'sessionId': 's_1', 'sql': 'INSERT INTO t VALUES (1)'},
      ),
      ('queries_run', AIPermissionAction.delete, '执行危险 SQL', '执行', {'sessionId': 's_1', 'sql': 'DROP TABLE t'}),
      ('sessions_list', AIPermissionAction.read, '查看数据库会话列表', '执行', null),
      ('sessions_get', AIPermissionAction.read, '查看数据库会话', '执行', {'sessionId': 's_1'}),
      ('sessions_open', AIPermissionAction.read, '打开数据库会话', '执行', {'instance': 'test-6211'}),
      ('sessions_close', AIPermissionAction.read, '关闭数据库会话', '执行', {'sessionId': 's_1'}),
      (
        'sessions_setSchema',
        AIPermissionAction.update,
        '切换当前 schema',
        '保存',
        {'sessionId': 's_1', 'schema': 'test_crm'},
      ),
      ('queries_list', AIPermissionAction.read, '查看查询记录', '执行', null),
      ('instances_list', AIPermissionAction.read, '查看数据库实例列表', '执行', null),
      ('instances_get', AIPermissionAction.read, '查看数据库实例', '执行', {'id': 1}),
      ('instances_create', AIPermissionAction.write, '创建数据库实例', '创建', {'name': 'test', 'dbType': 'mysql'}),
      (
        'instances_update',
        AIPermissionAction.update,
        '更新数据库实例',
        '保存',
        {
          'id': 1,
          'patch': {'desc': 'new'},
        },
      ),
      ('instances_delete', AIPermissionAction.delete, '删除数据库实例', '删除', {'id': 1}),
      ('ask', AIPermissionAction.read, '向用户提问', '执行', null),
      ('run_script', AIPermissionAction.read, '运行脚本', '执行', {'source': 'return 1;'}),
      ('show_widget', AIPermissionAction.read, '展示组件', '执行', {'root': <String, Object?>{}}),
    ];

    for (final (method, action, title, confirm, arguments) in cases) {
      await tester.pumpWidget(
        _wrap(
          AIAgentApprovalCard(
            approval: _approval(method, action, arguments: arguments),
            onResolve: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(title), findsOneWidget, reason: method);
      expect(find.byIcon(Icons.close), findsOneWidget, reason: method);
      expect(find.byIcon(Icons.check), findsOneWidget, reason: method);
      expect(find.bySemanticsLabel('取消'), findsOneWidget, reason: method);
      expect(find.bySemanticsLabel(confirm), findsOneWidget, reason: method);
      expect(find.textContaining('$method · ${action.name}'), findsNothing, reason: method);
    }
    semantics.dispose();
  });

  testWidgets('approval card formats JSON preview', (tester) async {
    await tester.pumpWidget(
      _wrap(
        AIAgentApprovalCard(
          approval: _approval(
            'instances_update',
            AIPermissionAction.update,
            arguments: {
              'id': 1,
              'patch': {'desc': 'new'},
            },
          ),
          onResolve: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final preview = tester.widget<SelectableText>(find.byType(SelectableText).first);
    expect(preview.data, contains('\n'));
  });
}
