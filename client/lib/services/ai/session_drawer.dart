import 'package:client/models/ai_session.dart';
import 'package:client/services/ai/sessions.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'session_drawer.g.dart';

@Riverpod(keepAlive: true)
class AISessionDrawerServices extends _$AISessionDrawerServices {
  @override
  AISessionDrawerModel build(AISessionId sessionId) {
    return AISessionDrawerModel(sessionId: sessionId, isRightPageOpen: true);
  }

  void showRightPage() {
    state = state.copyWith(isRightPageOpen: true);
  }

  void hideRightPage() {
    state = state.copyWith(isRightPageOpen: false);
  }
}

@Riverpod(keepAlive: true)
class AISessionDrawerNotifier extends _$AISessionDrawerNotifier {
  @override
  AISessionDrawerModel build() {
    final selectedSessionId = ref.watch(aISessionsServiceProvider).selectedSessionId;
    if (selectedSessionId == null) {
      return ref.watch(aISessionDrawerServicesProvider(const AISessionId(value: 0)));
    }
    return ref.watch(aISessionDrawerServicesProvider(selectedSessionId));
  }
}
