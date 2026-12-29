import 'package:client/services/ai/tools.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
