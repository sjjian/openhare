import 'package:client/models/ai_session.dart';
import 'package:client/services/ai/session_drawer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AI session drawer toggles right page open state', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    const sessionId = AISessionId(value: 1);
    final provider = aISessionDrawerServicesProvider(sessionId);
    final services = container.read(provider.notifier);

    expect(container.read(provider).sessionId, sessionId);
    expect(container.read(provider).isRightPageOpen, isTrue);

    services.hideRightPage();
    expect(container.read(provider).isRightPageOpen, isFalse);

    services.showRightPage();
    expect(container.read(provider).isRightPageOpen, isTrue);
  });
}
