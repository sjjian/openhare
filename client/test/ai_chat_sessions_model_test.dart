import 'package:client/models/ai_chat.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  AIChatSessionModel chat(int id, String title) => AIChatSessionModel(
    id: AIChatSessionId(value: id),
    title: title,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  test('AIChatSessionsModel resolves the selected chat and index', () {
    final chats = [chat(1, 'one'), chat(2, 'two')];
    final list = AIChatSessionsModel(
      sessions: chats,
      selectedSessionId: const AIChatSessionId(value: 2),
    );
    expect(list.selectedSession?.id.value, 2);
    expect(list.selectedIndex, 1);
  });

  test('AIChatSessionsModel falls back to the first chat and handles empty lists', () {
    final chats = [chat(1, 'one'), chat(2, 'two')];
    expect(AIChatSessionsModel(sessions: chats).selectedSession?.id.value, 1);
    expect(const AIChatSessionsModel().selectedSession, isNull);
    expect(const AIChatSessionsModel().selectedIndex, -1);
  });
}
