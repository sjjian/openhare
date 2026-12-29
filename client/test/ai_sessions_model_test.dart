import 'package:client/models/ai_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  AISessionModel chat(int id, String title) => AISessionModel(
    id: AISessionId(value: id),
    title: title,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  test('AISessionsModel resolves the selected chat and index', () {
    final chats = [chat(1, 'one'), chat(2, 'two')];
    final list = AISessionsModel(
      sessions: chats,
      selectedSessionId: const AISessionId(value: 2),
    );
    expect(list.selectedSession?.id.value, 2);
    expect(list.selectedIndex, 1);
  });

  test('AISessionsModel falls back to the first chat and handles empty lists', () {
    final chats = [chat(1, 'one'), chat(2, 'two')];
    expect(AISessionsModel(sessions: chats).selectedSession?.id.value, 1);
    expect(const AISessionsModel().selectedSession, isNull);
    expect(const AISessionsModel().selectedIndex, -1);
  });
}
