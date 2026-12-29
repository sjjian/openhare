import 'package:ai_agent/ai_agent.dart';

/// Scripted provider for agent-loop tests.
class ScriptedProvider extends LlmProvider {
  ScriptedProvider(this.turns, {this.contextWindowTokens = LlmUsage.contextWindowTokens});

  final List<List<LlmEvent>> turns;
  final List<LlmRequest> requests = [];
  int _index = 0;

  @override
  final int contextWindowTokens;

  @override
  String get name => 'scripted';

  @override
  Stream<LlmEvent> complete(LlmRequest request) async* {
    requests.add(request);
    if (_index >= turns.length) {
      yield const LlmError('No more scripted turns');
      return;
    }
    final events = turns[_index++];
    for (final event in events) {
      if (event is LlmFinished && event.usage != null) {
        recordUsage(event.usage!);
      }
      yield event;
    }
  }
}
