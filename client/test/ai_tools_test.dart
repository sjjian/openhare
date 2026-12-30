import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/services/ai/tools.dart';
import 'package:js_sandbox/js_sandbox.dart';
import 'package:sql_parser/parser.dart';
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

  test('SQL permission classification follows existing sqlType and dangerous flags', () {
    expect(classifySqlCapability('SELECT * FROM t', DialectType.mysql), AIPermissionCapability.sqlQuery);
    expect(classifySqlCapability('INSERT INTO t VALUES (1)', DialectType.mysql), AIPermissionCapability.sqlModify);
    expect(
      classifySqlCapability('UPDATE t SET a = 1 WHERE id = 1', DialectType.mysql),
      AIPermissionCapability.sqlModify,
    );
    expect(classifySqlCapability('DELETE FROM t WHERE id = 1', DialectType.mysql), AIPermissionCapability.sqlModify);
    expect(classifySqlCapability('ALTER TABLE t ADD c INT', DialectType.mysql), AIPermissionCapability.sqlModify);
    expect(classifySqlCapability('DROP TABLE t', DialectType.mysql), AIPermissionCapability.sqlDangerous);
    expect(classifySqlCapability('TRUNCATE TABLE t', DialectType.mysql), AIPermissionCapability.sqlDangerous);
    expect(classifySqlCapability('DELETE FROM t', DialectType.mysql), AIPermissionCapability.sqlDangerous);
    expect(classifySqlCapability('UPDATE t SET a = 1', DialectType.mysql), AIPermissionCapability.sqlDangerous);
    expect(classifySqlCapability('SELECT 1; DROP TABLE t', DialectType.mysql), AIPermissionCapability.sqlDangerous);
    expect(
      classifySqlCapability('SELECT 1; INSERT INTO t VALUES (1)', DialectType.mysql),
      AIPermissionCapability.sqlModify,
    );
    // 既有解析层的未识别语句落在 other，按非 dql 归入修改；只有解析抛异常才归高危。
    expect(classifySqlCapability('not valid sql (((', DialectType.mysql), AIPermissionCapability.sqlModify);
  });

  test('query cancellation becomes a cancelled tool result identifying the user', () async {
    final tool = buildAgentTool(
      tool: kAITools.firstWhere((item) => item.name == 'queries_run'),
      execute: (call, params) async {
        throw const ScriptCallException(
          'query_cancelled',
          kAIQueryCancelledByUserMessage,
          data: {'cancelledBy': 'user'},
        );
      },
    );
    final result = await tool.execute(
      const LlmToolCall(
        id: 'call-1',
        name: 'queries_run',
        arguments: '{"sessionId":"s_1","sql":"SELECT 1"}',
      ),
    );
    expect(result.result.status, ToolResultStatus.cancelled);
    expect(result.result.data, contains('The user manually cancelled this query.'));
    expect(result.result.data, contains('"cancelledBy":"user"'));
  });

  test('tools map to independent SQL and platform capabilities', () {
    final byName = {for (final tool in kAITools) tool.name: tool};
    expect(byName['queries_run']!.capability, isNull);
    expect(byName['instances_create']!.capability, AIPermissionCapability.platformCreate);
    expect(byName['instances_update']!.capability, AIPermissionCapability.platformCreate);
    expect(byName['instances_delete']!.capability, AIPermissionCapability.platformDelete);
    for (final unrestricted in [
      'ask',
      'run_script',
      'show_widget',
      'sessions_list',
      'sessions_get',
      'sessions_open',
      'sessions_close',
      'sessions_setSchema',
      'queries_list',
      'instances_list',
      'instances_get',
    ]) {
      expect(byName[unrestricted]!.capability, isNull, reason: unrestricted);
    }
  });
}
