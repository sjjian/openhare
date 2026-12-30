import 'package:client/services/ai/tools.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('all registered tools expose structured JSON schemas', () {
    expect(
      kAITools.map((tool) => tool.name).toList(),
      [
        'ask',
        'run_script',
        'show_widget',
        'sessions_list',
        'sessions_get',
        'sessions_open',
        'sessions_close',
        'sessions_setSchema',
        'queries_run',
        'queries_list',
        'instances_list',
        'instances_get',
        'instances_create',
        'instances_update',
        'instances_delete',
      ],
    );
    for (final tool in kAITools) {
      final parameters = tool.definition.parameters;
      expect(parameters['type'], 'object', reason: tool.name);
      expect(parameters['additionalProperties'], isFalse, reason: tool.name);
      final properties = parameters['properties'];
      expect(properties, isA<Map>(), reason: tool.name);
      expect((properties as Map).isNotEmpty, isTrue, reason: tool.name);
      final required = parameters['required'];
      expect(required, isA<List>(), reason: tool.name);
      for (final key in required as List) {
        expect(properties.containsKey(key), isTrue, reason: '${tool.name}.$key');
      }
    }
    final byName = {for (final tool in kAITools) tool.name: tool.definition.parameters};
    for (final name in ['sessions_get', 'sessions_close', 'sessions_setSchema', 'queries_run']) {
      final properties = byName[name]!['properties'] as Map;
      expect(((properties['sessionId'] as Map)['type']), 'string', reason: name);
    }
    final queryListProps = byName['queries_list']!['properties'] as Map;
    expect(((queryListProps['sessionId'] as Map)['type']), 'string');
  });

  test('parseAskQuestion validates and normalizes ask arguments', () {
    final question = parseAskQuestion(
      '{"question":" Pick one? ","options":[{"id":"","label":" A "},{"id":" b ","label":" B "}],"multiple":true}',
    );
    expect(question, isNotNull);
    expect(question!.question, 'Pick one?');
    expect(question.options.map((option) => option.id).toList(), ['A', 'b']);
    expect(question.options.map((option) => option.label).toList(), ['A', 'B']);
    expect(question.multiple, isTrue);

    expect(parseAskQuestion('not-json'), isNull);
    expect(parseAskQuestion('{"question":"Pick one?","options":[{"label":"A"}]}'), isNull);
    expect(parseAskQuestion('{"question":"","options":[{"label":"A"},{"label":"B"}]}'), isNull);
  });
}
