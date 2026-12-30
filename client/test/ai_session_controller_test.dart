import 'dart:typed_data';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/l10n/app_localizations.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/models/instances.dart';
import 'package:client/models/sessions.dart';
import 'package:client/models/sql_result_detail.dart';
import 'package:client/repositories/ai/db_session.dart';
import 'package:client/services/ai/session_controller.dart';
import 'package:client/services/ai/side_panel.dart';
import 'package:client/widgets/chat_list_view.dart';
import 'package:db_driver/db_driver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

AIDBSessionModel _dbSession(int id) => AIDBSessionModel(
  id: SessionId(value: id),
  instanceId: InstanceId(value: id),
  instanceName: 'db-$id',
  dbType: DatabaseType.mysql,
);

SQLResultDetailModel _query(int dbSessionId, int queryId, {String? sql}) => SQLResultDetailModel(
  resultId: ResultId(
    sessionId: SessionId(value: dbSessionId),
    value: queryId,
  ),
  state: SQLExecuteState.done,
  query: sql ?? 'select $queryId',
);

class _FakeAIDBSessionsRepo implements AIDBSessionsRepo {
  _FakeAIDBSessionsRepo(this.model);

  AIDBSessionsModel model;

  @override
  List<AIDBSessionModel> getDbSessions(AISessionId sessionId) => model.dbSessions;

  @override
  List<SQLResultDetailModel> listQueries(
    AISessionId sessionId, {
    SessionId? dbSessionId,
  }) => model.queries;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _chatHost(ChatScrollController controller, {bool show = true, int itemCount = 40}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: show
          ? ChatListView(
              chatScrollController: controller,
              itemCount: itemCount,
              itemBuilder: (context, index) => SizedBox(
                height: 80,
                child: Text('message-$index'),
              ),
            )
          : const SizedBox.shrink(),
    ),
  );
}

void main() {
  tearDown(() {
    for (final sessionId in AISessionController.cache.keys.toList()) {
      AISessionController.removeSessionController(sessionId);
    }
  });

  test('AI input controller keeps draft text and pending images across cache reuse', () {
    const sessionId = AISessionId(value: 11);
    final session = AISessionController.getSessionController(sessionId);
    expect(identical(AISessionController.getSessionController(sessionId), session), isTrue);

    final input = session.inputController;
    var notifications = 0;
    input.addListener(() => notifications++);
    input.textController.text = 'draft message';
    final image = LlmImage(id: 'img-1', bytes: Uint8List.fromList([1, 2, 3]));
    input.addImages([image]);
    expect(input.pendingImages.single.id, 'img-1');
    expect(notifications, 1);

    input.removeImage(const LlmImage(id: 'img-1'));
    expect(input.pendingImages, isEmpty);
    expect(notifications, 2);

    input.addImages([image]);
    input.clearDraft();
    expect(input.textController.displayText, isEmpty);
    expect(input.pendingImages, isEmpty);
    expect(notifications, 4);

    AISessionController.removeSessionController(sessionId);
    expect(AISessionController.cache.containsKey(sessionId), isFalse);
    final recreated = AISessionController.getSessionController(sessionId);
    expect(identical(recreated, session), isFalse);
    expect(recreated.inputController.textController.displayText, isEmpty);
  });

  test('side panel services initialize selection and follow latest only while following', () {
    const sessionId = AISessionId(value: 12);
    final repo = _FakeAIDBSessionsRepo(const AIDBSessionsModel());
    final container = ProviderContainer(
      overrides: [aiDBSessionsRepoProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    final provider = aISidePanelServicesProvider(sessionId);
    final services = container.read(provider.notifier);
    final initial = AIDBSessionsModel(dbSessions: [_dbSession(1)], queries: [_query(1, 1)]);
    repo.model = initial;

    expect(services.sync(initial), isTrue);
    expect(container.read(provider).selectedDbSessionId, const SessionId(value: 1));
    expect(container.read(provider).selectedQueryId, 1);
    expect(services.sync(initial), isFalse);

    final withSecond = AIDBSessionsModel(
      dbSessions: [_dbSession(1)],
      queries: [_query(1, 1), _query(1, 2)],
    );
    repo.model = withSecond;
    expect(services.sync(withSecond), isTrue);
    expect(container.read(provider).selectedQueryId, 2);
    expect(services.sync(withSecond), isFalse);

    services.selectQuery(1);
    final withThird = AIDBSessionsModel(
      dbSessions: [_dbSession(1)],
      queries: [_query(1, 1), _query(1, 2), _query(1, 3)],
    );
    repo.model = withThird;
    expect(services.sync(withThird), isFalse);
    expect(container.read(provider).selectedQueryId, 1);
    expect(services.sync(withThird), isFalse);

    final withoutSelected = AIDBSessionsModel(
      dbSessions: [_dbSession(1)],
      queries: [_query(1, 2), _query(1, 3)],
    );
    repo.model = withoutSelected;
    expect(services.sync(withoutSelected), isTrue);
    expect(container.read(provider).selectedQueryId, 3);
    expect(services.sync(withoutSelected), isFalse);
  });

  test('side panel services handle db session switching, removal and view mode', () {
    const sessionId = AISessionId(value: 13);
    final twoSessions = AIDBSessionsModel(
      dbSessions: [_dbSession(1), _dbSession(2)],
      queries: [_query(1, 10), _query(2, 20)],
    );
    final repo = _FakeAIDBSessionsRepo(twoSessions);
    final container = ProviderContainer(
      overrides: [aiDBSessionsRepoProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    final provider = aISidePanelServicesProvider(sessionId);
    final services = container.read(provider.notifier);
    expect(container.read(provider).selectedDbSessionId, const SessionId(value: 1));
    expect(container.read(provider).selectedQueryId, 10);

    services.selectDbSession(const SessionId(value: 2));
    expect(container.read(provider).selectedDbSessionId, const SessionId(value: 2));
    expect(container.read(provider).selectedQueryId, 20);
    expect(services.sync(twoSessions), isFalse);

    services.setShowSqlCode(true);
    expect(container.read(provider).showSqlCode, isTrue);

    final firstOnly = AIDBSessionsModel(
      dbSessions: [_dbSession(1)],
      queries: [_query(1, 10)],
    );
    repo.model = firstOnly;
    expect(services.sync(firstOnly), isTrue);
    expect(container.read(provider).selectedDbSessionId, const SessionId(value: 1));
    expect(container.read(provider).selectedQueryId, 10);

    const empty = AIDBSessionsModel();
    repo.model = empty;
    expect(services.sync(empty), isTrue);
    expect(container.read(provider).selectedDbSessionId, isNull);
    expect(container.read(provider).selectedQueryId, isNull);
    expect(services.sync(empty), isFalse);
  });

  testWidgets('chat scroll controller restores position or bottom state across remount', (tester) async {
    final controller = ChatScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(_chatHost(controller));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    final scrollable = find.byType(Scrollable).first;
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(controller.autoScrollEnabled, isTrue);
    expect(position.pixels, greaterThan(0));

    await tester.drag(find.byType(ListView), const Offset(0, 500));
    await tester.pumpAndSettle();
    expect(controller.autoScrollEnabled, isFalse);
    final savedOffset = position.pixels;
    expect(savedOffset, lessThan(position.maxScrollExtent));

    await tester.pumpWidget(_chatHost(controller, show: false));
    await tester.pump();
    await tester.pumpWidget(_chatHost(controller));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    final restoredPosition = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    expect(restoredPosition.pixels, closeTo(savedOffset, 1));
    expect(controller.autoScrollEnabled, isFalse);

    controller.goToBottom();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(controller.autoScrollEnabled, isTrue);
    expect(
      tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels,
      closeTo(position.maxScrollExtent, 1),
    );

    await tester.pumpWidget(_chatHost(controller, show: false));
    await tester.pump();
    await tester.pumpWidget(_chatHost(controller));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(
      tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels,
      closeTo(position.maxScrollExtent, 1),
    );
    await tester.pump(const Duration(milliseconds: 250));
  });
}
