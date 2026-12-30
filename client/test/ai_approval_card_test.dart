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
  AIPermissionCapability capability, {
  Map<String, Object?>? arguments,
}) {
  return AIAgentApprovalModel(
    permission: AIPermissionApprovalRequestModel(
      id: 'req-1',
      capability: capability,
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
    final cases = <(String, AIPermissionCapability, String, String, Map<String, Object?>?)>[
      (
        'queries_run',
        AIPermissionCapability.sqlModify,
        '执行 SQL 语句',
        '执行',
        {'sessionId': 's_1', 'sql': 'INSERT INTO t VALUES (1)'},
      ),
      ('queries_run', AIPermissionCapability.sqlDangerous, '执行危险 SQL', '执行', {'sessionId': 's_1', 'sql': 'DROP TABLE t'}),
      ('sessions_list', AIPermissionCapability.platformCreate, '查看数据库会话列表', '执行', null),
      ('sessions_get', AIPermissionCapability.platformCreate, '查看数据库会话', '执行', {'sessionId': 's_1'}),
      ('sessions_open', AIPermissionCapability.platformCreate, '打开数据库会话', '执行', {'instance': 'test-6211'}),
      ('sessions_close', AIPermissionCapability.platformCreate, '关闭数据库会话', '执行', {'sessionId': 's_1'}),
      (
        'sessions_setSchema',
        AIPermissionCapability.platformCreate,
        '切换当前 schema',
        '保存',
        {'sessionId': 's_1', 'schema': 'test_crm'},
      ),
      ('queries_list', AIPermissionCapability.platformCreate, '查看查询记录', '执行', null),
      ('instances_list', AIPermissionCapability.platformCreate, '查看数据库实例列表', '执行', null),
      ('instances_get', AIPermissionCapability.platformCreate, '查看数据库实例', '执行', {'id': 1}),
      ('instances_create', AIPermissionCapability.platformCreate, '创建数据库实例', '创建', {'name': 'test', 'dbType': 'mysql'}),
      (
        'instances_update',
        AIPermissionCapability.platformCreate,
        '更新数据库实例',
        '保存',
        {
          'id': 1,
          'patch': {'desc': 'new'},
        },
      ),
      ('instances_delete', AIPermissionCapability.platformDelete, '删除数据库实例', '删除', {'id': 1}),
      ('ask', AIPermissionCapability.platformCreate, '向用户提问', '执行', null),
      ('run_script', AIPermissionCapability.platformCreate, '运行脚本', '执行', {'source': 'return 1;'}),
      ('show_widget', AIPermissionCapability.platformCreate, '展示组件', '执行', {'root': <String, Object?>{}}),
    ];

    for (final (method, capability, title, confirm, arguments) in cases) {
      await tester.pumpWidget(
        _wrap(
          AIAgentApprovalCard(
            approval: _approval(method, capability, arguments: arguments),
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
      expect(find.textContaining('$method · ${capability.name}'), findsNothing, reason: method);
    }
    semantics.dispose();
  });

  testWidgets('approval card formats JSON preview', (tester) async {
    await tester.pumpWidget(
      _wrap(
        AIAgentApprovalCard(
          approval: _approval(
            'instances_update',
            AIPermissionCapability.platformCreate,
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
