import 'dart:async';
import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_agent.dart';
import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/models/ai_tools.dart';
import 'package:client/models/instances.dart';
import 'package:client/models/sessions.dart';
import 'package:js_sandbox/js_sandbox.dart';
import 'package:client/services/ai/db_session.dart';
import 'package:client/services/ai/widget.dart';
import 'package:client/services/instances/instances.dart';
import 'package:db_driver/db_driver.dart';
import 'package:sql_parser/parser.dart';
import 'package:dynamic_widget/dynamic_widget.dart';
import 'package:uuid/uuid.dart';

/// In-thread choice card tool definition.
const askLlmTool = LlmTool(
  name: askToolId,
  description:
      'Asks the user to pick one or more options before continuing. '
      'Pass question and 2–6 options of {id, label}. multiple=true allows '
      'several selections. allowCustom defaults to true and keeps a free-form '
      'answer field (id "custom"). Returns the selected id/label, or ids/labels '
      'for multiple selection. Use this when a decision is ambiguous or the '
      'user should choose between concrete alternatives.',
  parameters: {
    'type': 'object',
    'properties': {
      'question': {
        'type': 'string',
        'description': 'The question shown on the card.',
      },
      'options': {
        'type': 'array',
        'description': 'Two to six {id, label} choices.',
        'items': {
          'type': 'object',
          'properties': {
            'id': {'type': 'string', 'description': 'Value returned when this option is picked.'},
            'label': {'type': 'string', 'description': 'Text the user reads.'},
          },
          'required': ['id', 'label'],
        },
      },
      'multiple': {
        'type': 'boolean',
        'description': 'True when more than one option may apply.',
      },
      'allowCustom': {
        'type': 'boolean',
        'description': 'True keeps the custom-answer field. Defaults to true.',
      },
    },
    'required': ['question', 'options'],
    'additionalProperties': false,
  },
);

/// Asks the business UI to present a question and waits for the answer payload.
typedef AskQuestionHandler = Future<AskToolOutputModel> Function(AskQuestionModel question);

/// Parses, validates and normalizes an `ask` tool call argument string.
AskQuestionModel? parseAskQuestion(String json) {
  try {
    final decoded = jsonDecode(json);
    if (decoded is! Map) return null;
    return _normalizeAskQuestion({for (final entry in decoded.entries) '${entry.key}': entry.value});
  } catch (_) {
    return null;
  }
}

AskQuestionModel? _normalizeAskQuestion(Map<String, Object?> input) {
  try {
    final question = AskQuestionModel.fromJson(Map<String, dynamic>.from(input));
    if (question.question.trim().isEmpty) return null;
    if (question.options.length < 2 || question.options.length > 6) return null;
    if (question.options.any((option) => option.label.trim().isEmpty)) return null;
    return question.copyWith(
      question: question.question.trim(),
      options: [
        for (final option in question.options)
          option.copyWith(
            id: option.id.trim().isEmpty ? option.label.trim() : option.id.trim(),
            label: option.label.trim(),
          ),
      ],
    );
  } catch (_) {
    return null;
  }
}

class AskTool extends AITool {
  const AskTool();

  @override
  String get name => askToolId;

  @override
  String get signature => 'ask({question, options, multiple?, allowCustom?})';

  @override
  String get description => askLlmTool.description;

  @override
  LlmTool get definition => askLlmTool;

  @override
  bool get exposeToMcp => false;

  @override
  bool validateArguments(String argumentsJson) => parseAskQuestion(argumentsJson) != null;

  AskQuestionModel _requireQuestion(Map<String, Object?> input) {
    final question = _normalizeAskQuestion(input);
    if (question == null) {
      throw const ScriptCallException(
        'invalid_arguments',
        'ask needs a question and 2–6 options ({id, label}).',
      );
    }
    return question;
  }

  @override
  Future<void> valid(AIToolContext context, Map<String, Object?> input) async {
    _requireQuestion(input);
    await super.valid(context, input);
  }

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final question = _requireQuestion(input);
    final askQuestion = context.askQuestion;
    if (askQuestion == null) {
      throw const ScriptCallException(
        'ask_unavailable',
        'ask is unavailable because no interactive UI is attached.',
      );
    }
    final payload = await askQuestion(question);
    return payload.copyWith(question: question.question);
  }

  @override
  ToolResult buildToolResult(Object? value) {
    final output = value! as AskToolOutputModel;
    return ToolResult(kind: name, status: output.status, data: jsonEncode(output.toJson()));
  }
}

Map<String, Object?>? decodeToolArgs(String argumentsJson) {
  try {
    final decoded = jsonDecode(argumentsJson);
    if (decoded is Map) {
      return {for (final entry in decoded.entries) '${entry.key}': entry.value};
    }
  } on FormatException {
    return null;
  }
  return null;
}

Map<String, Object?> _objectSchema(
  Map<String, Object?> properties, {
  List<String> required = const [],
}) => {
  'type': 'object',
  'properties': properties,
  'required': required,
  'additionalProperties': false,
};

Map<String, Object?> _strProperty(String description) => {
  'type': 'string',
  'description': description,
};

Map<String, Object?> _intProperty(
  String description, {
  int? minimum,
  int? maximum,
  int? defaultValue,
}) => {
  'type': 'integer',
  'description': description,
  if (minimum != null) 'minimum': minimum,
  if (maximum != null) 'maximum': maximum,
  if (defaultValue != null) 'default': defaultValue,
};

List<String> get _databaseTypeNames => [for (final type in DatabaseType.values) type.name];
List<String> get _queryStateNames => [for (final state in SQLExecuteState.values) state.name];

const String runScriptToolDescription = '''
Execute a JavaScript snippet in an isolated QuickJS sandbox for in-memory computation over one or more query results.
The script runs as an async function body with a 30 second timeout; there is no file system, network, Node API or database access.
Inside the script, call await getQueryResult(queryId) with the exact opaque queryId string returned by the query tools; combine, filter or aggregate tables in memory.
Only the JSON-safe return value is sent back (at most 16KB; larger values are replaced by a truncated preview).
console.log is ignored. Return only a small summary; query results stay in the session.
''';

const String kSandboxApiDocumentation =
    'await getQueryResult(queryId) — Load one finished query result into memory. queryId is the exact opaque string returned by the query tools (do not convert it to a number). Returns {queryId, sessionId, state, columns:[{name,type}], rows:[[string]], rowCount}; queryId and sessionId are opaque id strings. Cell values are strings. Up to 100 calls are allowed per script.';

LlmTool buildRunScriptLlmTool(String apiDocumentation) => LlmTool(
  name: runScriptToolName,
  description: '$runScriptToolDescription\n\n$apiDocumentation',
  parameters: {
    'type': 'object',
    'properties': {
      'source': {
        'type': 'string',
        'description':
            'JavaScript source executed as an async function body. Use await getQueryResult(queryId) for query tables and `return` a JSON-safe value (max 16KB).',
      },
    },
    'required': ['source'],
    'additionalProperties': false,
  },
);

RunScriptToolInputModel? decodeRunScriptInput(String argumentsJson) {
  try {
    final decoded = jsonDecode(argumentsJson);
    if (decoded is! Map) return null;
    return RunScriptToolInputModel.fromJson(Map<String, dynamic>.from(decoded));
  } catch (_) {
    return null;
  }
}

RunScriptToolOutputModel _runScriptOutput(ScriptRunResult result) {
  if (result.ok) {
    return RunScriptToolOutputModel(
      status: ToolResultStatus.ok,
      value: result.value,
      summary: 'Script completed',
    );
  }
  final error = result.error ?? '';
  final errorCode = result.errorCode ?? '';
  return RunScriptToolOutputModel(
    status: result.cancelled ? ToolResultStatus.cancelled : ToolResultStatus.failed,
    error: error.length > 2000 ? '${error.substring(0, 2000)}…' : error,
    errorCode: errorCode.isEmpty ? null : errorCode,
  );
}

class RunScriptTool extends AITool {
  const RunScriptTool();

  @override
  String get name => runScriptToolName;

  @override
  String get signature => 'run_script({source})';

  @override
  String get description => runScriptToolDescription;

  @override
  LlmTool get definition => buildRunScriptLlmTool(kSandboxApiDocumentation);

  @override
  Map<String, Object?> toMcpResult(Object? value) {
    final output = value! as RunScriptToolOutputModel;
    final ok = output.status == ToolResultStatus.ok;
    return {
      'ok': ok,
      if (ok) 'value': output.value,
      if (!ok) 'error': output.error ?? '',
      if (!ok) 'errorCode': output.errorCode ?? '',
    };
  }

  @override
  bool validateArguments(String argumentsJson) {
    final input = decodeRunScriptInput(argumentsJson);
    return input != null && input.source.trim().isNotEmpty;
  }

  @override
  Future<void> valid(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, RunScriptToolInputModel.fromJson);
    _requireStringValue(data.source, 'source');
    await super.valid(context, input);
  }

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, RunScriptToolInputModel.fromJson);
    final source = _requireStringValue(data.source, 'source');
    final runScript = context.runScript;
    if (runScript == null) {
      throw const ScriptCallException(
        'run_script_unavailable',
        'run_script is unavailable in this context.',
      );
    }
    final result = await runScript(source);
    return _runScriptOutput(result);
  }

  @override
  ToolResult buildToolResult(Object? value) {
    final output = value! as RunScriptToolOutputModel;
    return ToolResult(kind: name, status: output.status, data: jsonEncode(output.toJson()));
  }
}

AgentTool buildAgentTool({
  required AITool tool,
  required Future<Object?> Function(LlmToolCall call, Map<String, Object?> params) execute,
}) {
  return AgentTool(
    definition: tool.definition,
    validator: tool.validateArguments,
    execute: (call) async {
      final params = decodeToolArgs(call.arguments);
      if (params == null) {
        final data = jsonEncode({
          'ok': false,
          'error': 'Invalid tool arguments: expected a valid JSON object.',
          'errorCode': 'invalid_arguments',
        });
        return AgentToolResult(result: ToolResult.failed(tool.name, data: data));
      }
      try {
        final value = await execute(call, params);
        return AgentToolResult(result: tool.buildToolResult(value));
      } on ScriptCallException catch (error) {
        final data = jsonEncode({
          'ok': false,
          'error': error.message,
          'errorCode': error.code,
          if (error.data != null) 'data': error.data,
        });
        final result = error.code == 'query_cancelled'
            ? ToolResult.cancelled(tool.name, data: data)
            : ToolResult.failed(tool.name, data: data);
        return AgentToolResult(result: result);
      } catch (error) {
        final data = jsonEncode({
          'ok': false,
          'error': '$error',
          'errorCode': 'tool_failed',
        });
        return AgentToolResult(result: ToolResult.failed(tool.name, data: data));
      }
    },
  );
}

const String showWidgetToolDescription = '''
Render a rich interactive widget directly inside the chat message flow.
Use run_script first to query or aggregate data, then call show_widget with one meta JSON document describing the widget (charts, metrics, tables, text cards, buttons).
The meta JSON is validated against the dynamic_widget component documentation; validation errors include a field path so you can fix the arguments and retry.
Use the same widgetId to update an existing widget in place; omit widgetId to create a new one.
Call this tool only when a visual dashboard, chart, metric, or table is helpful; ordinary answers should stay plain text.
After the widget is rendered, treat it as part of your reply; it may directly present the conclusion. Do not repeat its data or content in the assistant text reply; only add a brief supporting explanation or next-step suggestion if needed.
The input payload must be at most 256KB and widgetId at most 120 characters.
Returns the widgetId so later calls can update the same widget; validation errors include an errorCode and field path.
''';

LlmTool buildShowWidgetLlmTool() => LlmTool(
  name: showWidgetToolName,
  description: '$showWidgetToolDescription\n\n${defaultDynamicWidgetRegistry.documentation()}',
  parameters: {
    'type': 'object',
    'properties': {
      'widgetId': {
        'type': 'string',
        'description': 'Optional stable widget id. Reuse the same id to update an existing widget in place.',
      },
      'title': {
        'type': 'string',
        'description': 'Optional widget title shown above the widget content.',
      },
      'root': {
        'type': 'object',
        'description': 'Root widget node object; see the component documentation in the tool description.',
      },
    },
    'required': ['root'],
    'additionalProperties': false,
  },
);

class ShowWidgetTool extends AITool {
  const ShowWidgetTool();

  @override
  String get name => showWidgetToolName;

  @override
  String get signature => 'show_widget({widgetId?, title?, root})';

  @override
  String get description => showWidgetToolDescription;

  @override
  LlmTool get definition => buildShowWidgetLlmTool();

  @override
  bool get exposeToMcp => false;

  @override
  bool validateArguments(String argumentsJson) {
    final args = decodeToolArgs(argumentsJson);
    if (args == null) return false;
    return asStringKeyMap(args['root']) != null;
  }

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final normalizeInput = context.normalizeWidgetInput;
    if (normalizeInput == null) {
      throw const ScriptCallException(
        'show_widget_unavailable',
        'show_widget is unavailable in this context.',
      );
    }
    try {
      final inputModel = normalizeInput(input);
      return ShowWidgetToolOutputModel(
        status: ToolResultStatus.ok,
        widgetId: inputModel.widgetId,
        title: inputModel.title,
        summary: 'Widget rendered',
      );
    } on DynamicWidgetValidationException catch (error) {
      return ShowWidgetToolOutputModel(
        status: ToolResultStatus.failed,
        error: error.message,
        errorCode: 'invalid_widget_spec',
        path: error.path,
      );
    } catch (error) {
      return ShowWidgetToolOutputModel(
        status: ToolResultStatus.failed,
        error: '$error',
        errorCode: 'show_widget_failed',
      );
    }
  }

  @override
  ToolResult buildToolResult(Object? value) {
    final output = value! as ShowWidgetToolOutputModel;
    return ToolResult(kind: name, status: output.status, data: jsonEncode(output.toJson()));
  }
}

typedef _ScriptCallHandler =
    Future<Object?> Function(
      String method,
      Map<String, Object?> params,
      ScriptCallControl control,
    );

class _CurrentScriptRun {
  _CurrentScriptRun(this.onCall);

  final _ScriptCallHandler onCall;
  bool cancelled = false;
}

class _SessionScriptRuntime {
  _SessionScriptRuntime(this.sessionId) {
    runner = ScriptRunner(
      openTransport: () => IsolateTransport(),
      onCall: _onCall,
      timeout: const Duration(seconds: 30),
    );
  }

  final AISessionId sessionId;
  late final ScriptRunner runner;
  _CurrentScriptRun? current;

  Future<Object?> _onCall(
    String scope,
    String method,
    Map<String, Object?> params,
    ScriptCallControl control,
  ) async {
    final run = current;
    if (run == null || run.cancelled || control.isCancelled) {
      throw const ScriptCallException('cancelled', 'The script is no longer running.');
    }
    if (method == 'console/log') return null;
    return run.onCall(method, params, control);
  }

  Future<void> cancel() async {
    current?.cancelled = true;
    current = null;
    await runner.reset();
  }

  Future<void> dispose() async {
    current?.cancelled = true;
    current = null;
    await runner.dispose();
  }
}

/// Runs QuickJS scripts for the run_script tool inside the service layer.
class AISandboxRuntime {
  final Map<AISessionId, _SessionScriptRuntime> _runtimes = {};

  Future<ScriptRunResult> run({
    required AISessionId sessionId,
    required String source,
    required Future<Map<String, Object?>> Function(String queryId) getQueryResult,
    int maxApiCalls = 100,
    int maxResultBytes = 16384,
  }) async {
    final script = _runtimes.putIfAbsent(sessionId, () => _SessionScriptRuntime(sessionId));
    if (script.current != null) {
      return const ScriptRunResult.failed(
        'A script is already running in this session.',
        errorCode: 'script_busy',
      );
    }
    var apiCalls = 0;
    final run = _CurrentScriptRun((method, params, control) async {
      if (control.isCancelled) {
        throw const ScriptCallException('cancelled', 'The script is no longer running.');
      }
      if (method != 'getQueryResult') {
        throw ScriptCallException('method_not_found', 'Unknown sandbox API: $method');
      }
      if (apiCalls >= maxApiCalls) {
        throw ScriptCallException(
          'api_call_limit',
          'Sandbox API call limit reached ($maxApiCalls) for one script run.',
        );
      }
      apiCalls++;
      final rawQueryId = params['queryId'];
      final queryId = rawQueryId == null ? '' : '$rawQueryId'.trim();
      if (queryId.isEmpty) {
        throw const ScriptCallException('invalid_arguments', '"queryId" must be a non-empty string.');
      }
      try {
        return await getQueryResult(queryId);
      } on AIDBException catch (error) {
        throw ScriptCallException(error.code, error.message, data: error.data);
      } on ScriptCallException {
        rethrow;
      } catch (error) {
        throw ScriptCallException('internal_error', '$error');
      }
    });
    script.current = run;
    try {
      final result = await script.runner.run(source);
      if (run.cancelled || result.cancelled) {
        return const ScriptRunResult.failed(
          'The script was stopped.',
          errorCode: 'cancelled',
          cancelled: true,
        );
      }
      if (result.ok) {
        return ScriptRunResult.ok(_capValue(result.value, maxResultBytes));
      }
      return result;
    } finally {
      if (identical(script.current, run)) script.current = null;
    }
  }

  Future<void> cancelSession(AISessionId sessionId) async {
    await _runtimes[sessionId]?.cancel();
  }

  Future<void> disposeSession(AISessionId sessionId) async {
    final runtime = _runtimes.remove(sessionId);
    await runtime?.dispose();
  }

  Future<void> disposeAll() async {
    for (final sessionId in _runtimes.keys.toList()) {
      await disposeSession(sessionId);
    }
  }

  Object? _capValue(Object? value, int maxBytes) {
    try {
      final encoded = jsonEncode(value);
      if (utf8.encode(encoded).length <= maxBytes) return value;
      final previewLength = maxBytes > 1024 ? maxBytes - 1024 : maxBytes ~/ 2;
      final preview = encoded.length > previewLength ? encoded.substring(0, previewLength) : encoded;
      return {'truncated': true, 'maxBytes': maxBytes, 'preview': preview};
    } catch (_) {
      return '$value';
    }
  }
}

AIPermissionApprovalRequestModel _buildApprovalRequest({
  required String toolName,
  required AIPermissionCapability capability,
}) {
  return AIPermissionApprovalRequestModel(
    id: const Uuid().v4(),
    capability: capability,
    target: toolName,
  );
}

typedef AIToolApprovalHandler = Future<bool> Function(AIAgentApprovalModel request);

/// Runtime context injected into one tool validation/execution.
class AIToolContext {
  const AIToolContext({
    required this.sessionId,
    required this.permissions,
    required this.permissionMode,
    required this.dbSessions,
    required this.instances,
    required this.permissionRepo,
    this.toolCall,
    this.requestApproval,
    this.askQuestion,
    this.runScript,
    this.normalizeWidgetInput,
  });

  final AISessionId sessionId;
  final AIPermissionPolicyModel permissions;
  final AIPermissionMode permissionMode;
  final AIDBSessionsService dbSessions;
  final InstancesServices instances;
  final AIPermissionRepo permissionRepo;
  final LlmToolCall? toolCall;
  final AIToolApprovalHandler? requestApproval;
  final AskQuestionHandler? askQuestion;
  final Future<ScriptRunResult> Function(String source)? runScript;
  final ShowWidgetToolInputModel Function(Map<String, Object?> args)? normalizeWidgetInput;
}

/// Base class of every tool. [valid] checks permissions and [execute] runs the
/// tool with the raw dynamic input map.
abstract class AITool {
  const AITool();

  String get name;
  String get signature;
  String get description;

  /// 该工具受哪项权限能力约束；null 表示不设权限、始终允许。
  AIPermissionCapability? get capability => null;

  /// Model-facing definition. Tools with structured arguments override this.
  LlmTool get definition => LlmTool(
    name: name,
    description: '$signature — $description',
    parameters: const {
      'type': 'object',
      'properties': <String, Object?>{},
      'additionalProperties': true,
    },
  );

  /// Raw-arguments sanity check used by the agent loop before retrying.
  bool validateArguments(String argumentsJson) => true;

  /// Dynamic tools such as queries_run resolve the capability from input.
  AIPermissionCapability? resolvePermissionCapability(
    AIToolContext context,
    Map<String, Object?> input,
  ) => capability;

  /// Whether the tool is exposed through the local MCP server.
  bool get exposeToMcp => true;

  /// Converts one successful [execute] value into a tool result envelope.
  ///
  /// Returning `null` from [execute] means a plain successful action and is
  /// projected as `{"ok": true}`. Map values are merged into the top-level
  /// object, and scalar/other values are kept under `value`.
  ToolResult buildToolResult(Object? value) {
    if (value == null) return ToolResult.ok(name, data: jsonEncode({'ok': true}));
    if (value is Map) {
      return ToolResult.ok(
        name,
        data: jsonEncode({
          'ok': true,
          for (final entry in value.entries) '${entry.key}': entry.value,
        }),
      );
    }
    return ToolResult.ok(name, data: jsonEncode({'ok': true, 'value': value}));
  }

  /// Converts one successful [execute] value into the MCP tool call payload.
  Map<String, Object?> toMcpResult(Object? value) {
    if (value == null) return {'ok': true};
    if (value is Map) {
      return {
        'ok': true,
        for (final entry in value.entries) '${entry.key}': entry.value,
      };
    }
    return {'ok': true, 'value': value};
  }

  Future<void> valid(
    AIToolContext context,
    Map<String, Object?> input,
  ) async {
    final realCapability = resolvePermissionCapability(context, input);
    if (realCapability == null) return;
    final handler = context.requestApproval;
    final toolCall = context.toolCall ?? LlmToolCall(id: '', name: name, arguments: jsonEncode(input));
    await context.permissionRepo.authorizeTool(
      toolName: name,
      capability: realCapability,
      permissions: context.permissions,
      buildApprovalRequest: () => _buildApprovalRequest(toolName: name, capability: realCapability),
      mode: context.permissionMode,
      requestApproval: handler == null
          ? null
          : (permission) => handler(
              AIAgentApprovalModel(
                permission: permission,
                toolCall: toolCall,
              ),
            ),
    );
  }

  Future<Object?> execute(
    AIToolContext context,
    Map<String, Object?> input,
  );
}

T _decodeInput<T>(Map<String, Object?> input, T Function(Map<String, dynamic>) fromJson) {
  try {
    return fromJson(Map<String, dynamic>.from(input));
  } on ScriptCallException {
    rethrow;
  } catch (error) {
    throw ScriptCallException('invalid_arguments', 'Invalid tool arguments: $error');
  }
}

String _requireStringValue(String value, String key) {
  final text = value.trim();
  if (text.isNotEmpty) return text;
  throw ScriptCallException('invalid_arguments', '"$key" is required and must be a non-empty string.');
}

String? _optionalText(String? value) {
  if (value == null) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}

String _requireInstanceValue(Object? value) {
  if (value == null) {
    throw const ScriptCallException('invalid_arguments', '"instance" is required.');
  }
  final text = '$value'.trim();
  if (text.isEmpty) {
    throw const ScriptCallException('invalid_arguments', '"instance" is required.');
  }
  return text;
}

/// 基于现有 `sqlType + isDangerousSQL` 归入三类 SQL 权限：
/// dql -> 查询；非 dql -> 修改；危险语句或解析失败 -> 高危。
/// 多语句取最高风险：高危 > 修改 > 查询。
AIPermissionCapability classifySqlCapability(String sql, DialectType dialect) {
  try {
    final parts = splitSQL(
      dialect,
      sql,
      skipWhitespace: true,
      skipComment: true,
    ).map((chunk) => chunk.content.trim()).where((text) => text.isNotEmpty).toList();
    if (parts.isEmpty) return AIPermissionCapability.sqlQuery;
    var capability = AIPermissionCapability.sqlQuery;
    for (final part in parts) {
      final parsed = parser(dialect, part);
      if (parsed.isDangerousSQL) return AIPermissionCapability.sqlDangerous;
      if (parsed.sqlType != SQLType.dql) {
        capability = AIPermissionCapability.sqlModify;
      }
    }
    return capability;
  } catch (_) {
    return AIPermissionCapability.sqlDangerous;
  }
}

AIPermissionCapability _sqlCapability(
  AIDBSessionsService dbSessions,
  AISessionId sessionId,
  QueriesRunToolInputModel input,
) {
  final sql = input.sql;
  var dialect = DialectType.mysql;
  try {
    final dbSessionId = dbSessions.resolveSessionId(sessionId, input.sessionId);
    if (dbSessionId != null) {
      final session = dbSessions.dbSessionOf(sessionId, dbSessionId);
      if (session != null) dialect = session.dbType.dialectType;
    }
  } catch (_) {}
  return classifySqlCapability(sql, dialect);
}

InstanceModel? _findInstance(InstancesServices instances, Object? raw) {
  if (raw == null) return null;
  if (raw is num) return instances.getInstanceById(InstanceId(value: raw.toInt()));
  final text = '$raw'.trim();
  if (text.isEmpty) return null;
  final numeric = int.tryParse(text);
  if (numeric != null) return instances.getInstanceById(InstanceId(value: numeric));
  return instances.getInstanceByName(text);
}

Map<String, Object?> _sessionJson(AIToolContext context, AIDBSessionModel session) => {
  'sessionId': context.dbSessions.publicSessionId(context.sessionId, session.id),
  'instanceId': session.instanceId.value,
  'instance': session.instanceName,
  'dbType': session.dbType.name,
  'schema': session.schema?.toString(),
  'state': session.state.name,
  'error': session.error,
};

Map<String, Object?> _instanceDetailJson(InstanceModel instance) => {
  'id': instance.id.value,
  'name': instance.name,
  'dbType': instance.dbType.name,
  'desc': instance.desc,
  'user': instance.user,
  'target': instance.target.toString(),
  ...instance.target.when(
    network: (host, port) => {'host': host, 'port': port},
    dbFile: (file) => {'file': file},
  ),
  'activeSchemas': [for (final schema in instance.activeSchemas) schema.toString()],
};

SessionId _requireDbSessionId(AIToolContext context, String publicSessionId) {
  final resolved = context.dbSessions.resolveSessionId(context.sessionId, publicSessionId);
  if (resolved == null) {
    throw ScriptCallException(
      'session_not_found',
      'Unknown database session: $publicSessionId. Session ids are only valid for the current app run; call sessions_list to get current ids.',
    );
  }
  return resolved;
}

AIDBSessionModel _sessionFor(AIToolContext context, String publicSessionId) {
  final dbSessionId = _requireDbSessionId(context, publicSessionId);
  final session = context.dbSessions.dbSessionOf(context.sessionId, dbSessionId);
  if (session == null) {
    throw ScriptCallException(
      'session_not_found',
      'Unknown database session: $publicSessionId. Session ids are only valid for the current app run; call sessions_list to get current ids.',
    );
  }
  return session;
}

List<String> _parseInitQueries(Object? raw) {
  if (raw == null) return const [];
  if (raw is List) {
    return [
      for (final item in raw)
        if ('$item'.trim().isNotEmpty) '$item'.trim(),
    ];
  }
  final text = '$raw'.trim();
  if (text.isEmpty) return [];
  return [
    for (final part in text.split(';'))
      if (part.trim().isNotEmpty) '${part.trim()};',
  ];
}

int _listLimit(int? raw, {int defaultValue = 50, int max = 200}) {
  return (raw ?? defaultValue).clamp(1, max);
}

String? _dbTypeFilter(String? raw) {
  final text = raw?.trim() ?? '';
  if (text.isEmpty) return null;
  if (!_databaseTypeNames.contains(text)) {
    throw ScriptCallException(
      'invalid_arguments',
      'Unknown dbType "$text". Expected one of: ${_databaseTypeNames.join(', ')}.',
    );
  }
  return text;
}

String? _queryStateFilter(String? raw) {
  final text = raw?.trim() ?? '';
  if (text.isEmpty) return null;
  if (!_queryStateNames.contains(text)) {
    throw ScriptCallException(
      'invalid_arguments',
      'Unknown query state "$text". Expected one of: ${_queryStateNames.join(', ')}.',
    );
  }
  return text;
}

class SessionsListTool extends AITool {
  const SessionsListTool();

  @override
  String get name => 'sessions_list';

  @override
  String get signature => 'sessions_list({instance?, dbType?, limit?})';

  @override
  String get description =>
      'List database sessions opened in this AI session. '
      'Optional filters: instance (name or id), dbType, and limit (default 50, max 200). '
      'Returns {sessions: [{sessionId, instanceId, instanceName}], total, truncated}; '
      'pass a returned sessionId verbatim to other session/query tools, or call sessions_get for details.';

  @override
  LlmTool get definition => LlmTool(
    name: name,
    description: description,
    parameters: _objectSchema({
      'instance': {
        'type': ['integer', 'string'],
        'description': 'Optional instance id or name filter.',
      },
      'dbType': {
        'type': 'string',
        'enum': _databaseTypeNames,
        'description': 'Optional database type filter.',
      },
      'limit': _intProperty(
        'Maximum number of sessions to return (default 50, max 200).',
        minimum: 1,
        maximum: 200,
        defaultValue: 50,
      ),
    }),
  );

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, SessionsListToolInputModel.fromJson);
    final instanceText = _optionalText(data.instance?.toString());
    final dbType = _dbTypeFilter(data.dbType);
    final limit = _listLimit(data.limit);
    final sessions = context.dbSessions.dbSessionsOf(context.sessionId).where((session) {
      if (dbType != null && session.dbType.name != dbType) return false;
      if (instanceText != null) {
        final numeric = int.tryParse(instanceText);
        final matchesId = numeric != null && session.instanceId.value == numeric;
        final matchesName = session.instanceName.toLowerCase() == instanceText.toLowerCase();
        if (!matchesId && !matchesName) return false;
      }
      return true;
    }).toList()..sort((a, b) => a.id.value.compareTo(b.id.value));
    return {
      'sessions': [
        for (final session in sessions.take(limit))
          {
            'sessionId': context.dbSessions.publicSessionId(context.sessionId, session.id),
            'instanceId': session.instanceId.value,
            'instanceName': session.instanceName,
          },
      ],
      'total': sessions.length,
      'truncated': sessions.length > limit,
    };
  }
}

class SessionsGetTool extends AITool {
  const SessionsGetTool();

  @override
  String get name => 'sessions_get';

  @override
  String get signature => 'sessions_get(sessionId)';

  @override
  String get description =>
      'Get details of one database session by its opaque sessionId string from sessions_list/sessions_open. '
      'Returns instance id/name, dbType, current schema, connection state and error.';

  @override
  LlmTool get definition => LlmTool(
    name: name,
    description: description,
    parameters: _objectSchema(
      {
        'sessionId': _strProperty('Opaque database session id string from sessions_list/sessions_open.'),
      },
      required: ['sessionId'],
    ),
  );

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, SessionsGetToolInputModel.fromJson);
    return _sessionJson(context, _sessionFor(context, data.sessionId));
  }
}

class SessionsOpenTool extends AITool {
  const SessionsOpenTool();

  @override
  String get name => 'sessions_open';

  @override
  String get signature => 'sessions_open({instance, schema?})';

  @override
  String get description =>
      'Open a database session for a saved instance in this AI session (reuses an existing session for the same instance and schema). '
      '`instance` accepts an instance name or id; schema is optional. Returns {sessionId}.';

  @override
  LlmTool get definition => LlmTool(
    name: name,
    description: description,
    parameters: _objectSchema(
      {
        'instance': {
          'type': ['integer', 'string'],
          'description': 'Saved instance name or id.',
        },
        'schema': _strProperty('Optional schema/database reference for the new session.'),
      },
      required: ['instance'],
    ),
  );

  @override
  Future<void> valid(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, SessionsOpenToolInputModel.fromJson);
    await super.valid(context, input);
    _requireInstanceValue(data.instance);
    final instance = _findInstance(context.instances, data.instance);
    if (instance == null) return;
    final schemaText = _optionalText(data.schema);
    final schema = schemaText == null ? null : DatabaseRef.fromString(schemaText);
    final sessions = context.dbSessions.dbSessionsOf(context.sessionId);
    final reusesExisting = sessions.any(
      (session) => session.instanceId.value == instance.id.value && session.schema == schema,
    );
    final limit = context.permissions.maxOpenSessions;
    if (!reusesExisting && sessions.length >= limit) {
      throw ScriptCallException(
        'session_limit_reached',
        'Open database session limit reached ($limit). Close an idle session with sessions_close and retry, '
            'or raise the "max open sessions" limit in permission settings.',
        data: {'limit': limit, 'open': sessions.length},
      );
    }
  }

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, SessionsOpenToolInputModel.fromJson);
    final rawInstance = _requireInstanceValue(data.instance);
    final instance = _findInstance(context.instances, rawInstance);
    if (instance == null) {
      throw ScriptCallException('instance_not_found', 'Database instance not found: $rawInstance');
    }
    final schemaText = _optionalText(data.schema);
    final session = await context.dbSessions.openSession(
      context.sessionId,
      instanceId: instance.id,
      schema: schemaText == null ? null : DatabaseRef.fromString(schemaText),
    );
    return {'sessionId': context.dbSessions.publicSessionId(context.sessionId, session.id)};
  }
}

class SessionsCloseTool extends AITool {
  const SessionsCloseTool();

  @override
  String get name => 'sessions_close';

  @override
  String get signature => 'sessions_close(sessionId)';

  @override
  String get description =>
      'Close a database session by its opaque sessionId string, cancelling its running queries. Returns {ok: true}.';

  @override
  LlmTool get definition => LlmTool(
    name: name,
    description: description,
    parameters: _objectSchema(
      {
        'sessionId': _strProperty('Opaque database session id string from sessions_list/sessions_open.'),
      },
      required: ['sessionId'],
    ),
  );

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, SessionsCloseToolInputModel.fromJson);
    final dbSessionId = _requireDbSessionId(context, data.sessionId);
    await context.dbSessions.closeSession(context.sessionId, dbSessionId);
    return null;
  }
}

class SessionsSetSchemaTool extends AITool {
  const SessionsSetSchemaTool();

  @override
  String get name => 'sessions_setSchema';

  @override
  String get signature => 'sessions_setSchema(sessionId, schema)';

  @override
  String get description =>
      'Switch the current schema/database of a database session by sessionId string. Returns {ok: true}.';

  @override
  LlmTool get definition => LlmTool(
    name: name,
    description: description,
    parameters: _objectSchema(
      {
        'sessionId': _strProperty('Opaque database session id string from sessions_list/sessions_open.'),
        'schema': _strProperty('Target schema/database reference.'),
      },
      required: ['sessionId', 'schema'],
    ),
  );

  @override
  Future<void> valid(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, SessionsSetSchemaToolInputModel.fromJson);
    await super.valid(context, input);
    _requireStringValue(data.schema, 'schema');
  }

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, SessionsSetSchemaToolInputModel.fromJson);
    final schema = _requireStringValue(data.schema, 'schema');
    final dbSessionId = _requireDbSessionId(context, data.sessionId);
    await context.dbSessions.setSessionSchema(context.sessionId, dbSessionId, schema);
    return null;
  }
}

bool _isTerminalQueryState(SQLExecuteState state) =>
    state == SQLExecuteState.done || state == SQLExecuteState.error || state == SQLExecuteState.cancel;

class QueriesRunTool extends AITool {
  const QueriesRunTool();

  @override
  String get name => 'queries_run';

  @override
  String get signature => 'queries_run({sessionId, sql})';

  @override
  String get description =>
      'Execute SQL synchronously in a database session. Waits for the query to finish, stores the result in the session and returns {queryId} as an opaque string. '
      'On SQL failure returns an error. If the user cancels the query, returns errorCode query_cancelled. '
      'Use queries_list to find query ids and run_script with getQueryResult(queryId) to read rows/columns; pass ids verbatim. '
      'DQL is a query capability; writes/updates modify data and dangerous SQL is destructive.';

  @override
  LlmTool get definition => LlmTool(
    name: name,
    description: description,
    parameters: _objectSchema(
      {
        'sessionId': _strProperty('Opaque database session id string from sessions_list/sessions_open.'),
        'sql': _strProperty('SQL statement(s) to execute in that session.'),
      },
      required: ['sessionId', 'sql'],
    ),
  );

  @override
  AIPermissionCapability? resolvePermissionCapability(AIToolContext context, Map<String, Object?> input) {
    final data = _decodeInput(input, QueriesRunToolInputModel.fromJson);
    return _sqlCapability(context.dbSessions, context.sessionId, data);
  }

  @override
  Future<void> valid(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, QueriesRunToolInputModel.fromJson);
    await super.valid(context, input);
    _requireStringValue(data.sql, 'sql');
  }

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, QueriesRunToolInputModel.fromJson);
    final sql = _requireStringValue(data.sql, 'sql');
    final dbSessionId = _requireDbSessionId(context, data.sessionId);
    final created = context.dbSessions.runQuery(context.sessionId, dbSessionId, sql);
    final queryId = created.resultId.value;
    var query = created;
    while (!_isTerminalQueryState(query.state)) {
      query = await context.dbSessions.waitQuery(
        context.sessionId,
        queryId,
        timeoutMs: 120000,
      );
      if (!_isTerminalQueryState(query.state)) {
        // Throws query_not_found when the AI session/database state was disposed.
        context.dbSessions.queryOf(context.sessionId, queryId);
      }
    }
    if (query.state == SQLExecuteState.error) {
      throw ScriptCallException(
        query.errorCode ?? 'query_failed',
        query.error ?? 'Query failed.',
      );
    }
    if (query.state == SQLExecuteState.cancel) {
      throw const ScriptCallException(
        'query_cancelled',
        kAIQueryCancelledByUserMessage,
        data: {'cancelledBy': 'user'},
      );
    }
    return {'queryId': context.dbSessions.publicQueryId(context.sessionId, queryId)};
  }
}

class QueriesListTool extends AITool {
  const QueriesListTool();

  @override
  String get name => 'queries_list';

  @override
  String get signature => 'queries_list({sessionId?, state?, limit?})';

  @override
  String get description =>
      'List opaque query id strings in this AI session, newest first. Optional filters: sessionId (opaque database session id string), '
      'state (init/executing/done/error/cancel) and limit (default 50, max 200). '
      'Returns {queryIds: [string], total, truncated}; does not return rows, columns or SQL. '
      'Use run_script with getQueryResult(queryId) to read a query result; pass query ids verbatim.';

  @override
  LlmTool get definition => LlmTool(
    name: name,
    description: description,
    parameters: _objectSchema({
      'sessionId': _strProperty('Optional opaque database session id string filter from sessions_list.'),
      'state': {
        'type': 'string',
        'enum': _queryStateNames,
        'description': 'Optional query state filter.',
      },
      'limit': _intProperty(
        'Maximum number of ids to return (default 50, max 200).',
        minimum: 1,
        maximum: 200,
        defaultValue: 50,
      ),
    }),
  );

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, QueriesListToolInputModel.fromJson);
    final stateFilter = _queryStateFilter(data.state);
    final limit = _listLimit(data.limit);
    final publicSessionId = _optionalText(data.sessionId);
    final dbSessionId = publicSessionId == null ? null : _requireDbSessionId(context, publicSessionId);
    final queries =
        context.dbSessions
            .listQueries(context.sessionId, dbSessionId: dbSessionId)
            .where((query) => stateFilter == null || query.state.name == stateFilter)
            .toList()
          ..sort((a, b) => b.resultId.value.compareTo(a.resultId.value));
    return {
      'queryIds': [
        for (final query in queries.take(limit))
          context.dbSessions.publicQueryId(context.sessionId, query.resultId.value),
      ],
      'total': queries.length,
      'truncated': queries.length > limit,
    };
  }
}

class InstancesListTool extends AITool {
  const InstancesListTool();

  @override
  String get name => 'instances_list';

  @override
  String get signature => 'instances_list({query?, dbType?, limit?})';

  @override
  String get description =>
      'List saved database instances with their ids and names. Optional filters: query (case-insensitive match on name/desc/host/file), '
      'dbType and limit (default 50, max 200). Returns {instances: [{id, name}], total, truncated}; use a returned id or name directly, or call instances_get for full details.';

  @override
  LlmTool get definition => LlmTool(
    name: name,
    description: description,
    parameters: _objectSchema({
      'query': _strProperty('Optional case-insensitive text filter for name, desc, host or file.'),
      'dbType': {
        'type': 'string',
        'enum': _databaseTypeNames,
        'description': 'Optional database type filter.',
      },
      'limit': _intProperty(
        'Maximum number of ids to return (default 50, max 200).',
        minimum: 1,
        maximum: 200,
        defaultValue: 50,
      ),
    }),
  );

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, InstancesListToolInputModel.fromJson);
    final query = _optionalText(data.query)?.toLowerCase();
    final dbType = _dbTypeFilter(data.dbType);
    final limit = _listLimit(data.limit);
    final all = context.instances.instances('', pageNumber: 1, pageSize: 100000).instances;
    final filtered = all.where((instance) {
      if (dbType != null && instance.dbType.name != dbType) return false;
      if (query != null) {
        final targetText = instance.target.when(
          network: (host, port) => '$host:$port',
          dbFile: (file) => file,
        );
        final haystack = '${instance.name}\n${instance.desc}\n$targetText'.toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      return true;
    }).toList()..sort((a, b) => a.id.value.compareTo(b.id.value));
    return {
      'instances': [
        for (final instance in filtered.take(limit)) {'id': instance.id.value, 'name': instance.name},
      ],
      'total': filtered.length,
      'truncated': filtered.length > limit,
    };
  }
}

class InstancesGetTool extends AITool {
  const InstancesGetTool();

  @override
  String get name => 'instances_get';

  @override
  String get signature => 'instances_get(id)';

  @override
  String get description =>
      'Get details of one saved database instance by id or name. '
      'Sensitive credentials (password) and internal custom/initQueries fields are omitted.';

  @override
  LlmTool get definition => LlmTool(
    name: name,
    description: description,
    parameters: _objectSchema(
      {
        'id': {
          'type': ['integer', 'string'],
          'description': 'Instance id (integer) or instance name (string).',
        },
      },
      required: ['id'],
    ),
  );

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, InstancesGetToolInputModel.fromJson);
    final instance = _findInstance(context.instances, data.id);
    if (instance == null) {
      throw ScriptCallException('instance_not_found', 'Database instance not found: ${data.id}');
    }
    return _instanceDetailJson(instance);
  }
}

class InstancesCreateTool extends AITool {
  const InstancesCreateTool();

  @override
  String get name => 'instances_create';

  @override
  String get signature =>
      'instances_create({name, dbType, host?, port?, file?, user?, password?, desc?, custom?, initQueries?})';

  @override
  String get description =>
      'Create a saved database instance and return {id}. Use `file` for file-based databases (sqlite/duckdb) '
      'or `host`/`port` for network databases; SSH tunnels cannot be set up through this tool. '
      'password is write-only and never returned by tools.';

  @override
  AIPermissionCapability get capability => AIPermissionCapability.platformCreate;

  @override
  LlmTool get definition => LlmTool(
    name: name,
    description: description,
    parameters: _objectSchema(
      {
        'name': _strProperty('Unique instance name.'),
        'dbType': {
          'type': 'string',
          'enum': _databaseTypeNames,
          'description': 'Database type.',
        },
        'host': _strProperty('Host name or IP for a network database.'),
        'port': _intProperty('Port for a network database.', minimum: 1, maximum: 65535),
        'file': _strProperty('Database file path for a file-based database.'),
        'user': _strProperty('Database username.'),
        'password': _strProperty('Database password (write-only; omitted from results).'),
        'desc': _strProperty('Optional description.'),
        'custom': {
          'type': 'object',
          'description': 'Optional driver-specific custom key/value settings.',
          'additionalProperties': true,
        },
        'initQueries': {
          'description': 'Optional initial SQL statements as a semicolon-separated string or an array of strings.',
          'oneOf': [
            {'type': 'string'},
            {
              'type': 'array',
              'items': {'type': 'string'},
            },
          ],
        },
      },
      required: ['name', 'dbType'],
    ),
  );

  @override
  Future<void> valid(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, InstancesCreateToolInputModel.fromJson);
    await super.valid(context, input);
    _requireStringValue(data.name, 'name');
    _requireStringValue(data.dbType, 'dbType');
  }

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, InstancesCreateToolInputModel.fromJson);
    final name = _requireStringValue(data.name, 'name');
    final dbTypeText = _requireStringValue(data.dbType, 'dbType');
    DatabaseType? dbType;
    for (final item in DatabaseType.values) {
      if (item.name == dbTypeText) {
        dbType = item;
        break;
      }
    }
    if (dbType == null) {
      throw ScriptCallException(
        'invalid_arguments',
        'Unknown dbType "$dbTypeText". Expected one of: ${_databaseTypeNames.join(', ')}',
      );
    }
    if (context.instances.isInstanceExist(name)) {
      throw ScriptCallException('instance_exists', 'A database instance named "$name" already exists.');
    }
    final file = _optionalText(data.file);
    final host = _optionalText(data.host);
    final target = file != null
        ? ConnectTarget.dbFile(dbFile: file)
        : ConnectTarget.network(host: host ?? '', port: data.port ?? 0);
    final custom = <String, String>{};
    final rawCustom = data.custom;
    if (rawCustom != null) {
      for (final entry in rawCustom.entries) {
        custom[entry.key] = '${entry.value ?? ''}';
      }
    }
    final initQueries = _parseInitQueries(data.initQueries);
    final now = DateTime.now();
    context.instances.addInstance(
      InstanceModel(
        id: const InstanceId(value: 0),
        dbType: dbType,
        name: name,
        target: target,
        sshTunnel: null,
        user: _optionalText(data.user) ?? '',
        password: _optionalText(data.password) ?? '',
        desc: _optionalText(data.desc) ?? '',
        custom: custom,
        initQuerys: initQueries,
        activeSchemas: const [],
        createdAt: now,
        latestOpenAt: now,
      ),
    );
    final created = context.instances.getInstanceByName(name);
    if (created == null) {
      throw const ScriptCallException('internal_error', 'Failed to create database instance.');
    }
    return {'id': created.id.value};
  }
}

class InstancesUpdateTool extends AITool {
  const InstancesUpdateTool();

  @override
  String get name => 'instances_update';

  @override
  String get signature => 'instances_update(id, patch)';

  @override
  String get description =>
      'Update a saved database instance and return {ok: true}. `id` accepts an instance id or name. '
      'patch accepts name, host, port, file, user, password, desc, custom, initQueries; omitted fields stay unchanged. '
      'password is write-only.';

  @override
  AIPermissionCapability get capability => AIPermissionCapability.platformCreate;

  @override
  LlmTool get definition => LlmTool(
    name: name,
    description: description,
    parameters: _objectSchema(
      {
        'id': {
          'type': ['integer', 'string'],
          'description': 'Instance id (integer) or instance name (string).',
        },
        'patch': {
          'type': 'object',
          'description': 'Fields to update; omitted fields stay unchanged.',
          'additionalProperties': false,
          'properties': {
            'name': _strProperty('New instance name.'),
            'host': _strProperty('Network host.'),
            'port': _intProperty('Network port.', minimum: 1, maximum: 65535),
            'file': _strProperty('Database file path.'),
            'user': _strProperty('Database username.'),
            'password': _strProperty('New password (write-only).'),
            'desc': _strProperty('Description.'),
            'custom': {
              'type': 'object',
              'description': 'Driver-specific custom key/value settings.',
              'additionalProperties': true,
            },
            'initQueries': {
              'description': 'Initial SQL statements as a semicolon-separated string or an array of strings.',
              'oneOf': [
                {'type': 'string'},
                {
                  'type': 'array',
                  'items': {'type': 'string'},
                },
              ],
            },
          },
        },
      },
      required: ['id', 'patch'],
    ),
  );

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, InstancesUpdateToolInputModel.fromJson);
    final instance = _findInstance(context.instances, data.id);
    if (instance == null) {
      throw ScriptCallException('instance_not_found', 'Database instance not found: ${data.id}');
    }
    final patch = data.patch;
    final nextName = _optionalText(patch['name'] is String ? patch['name'] as String : null) ?? instance.name;
    if (nextName != instance.name && context.instances.isInstanceExist(nextName)) {
      throw ScriptCallException('instance_exists', 'A database instance named "$nextName" already exists.');
    }
    var target = instance.target;
    final file = _optionalText(patch['file'] is String ? patch['file'] as String : null);
    final host = _optionalText(patch['host'] is String ? patch['host'] as String : null);
    final rawPort = patch['port'];
    final port = rawPort == null ? null : (rawPort is num ? rawPort.toInt() : int.tryParse('$rawPort'));
    if (file != null) {
      target = ConnectTarget.dbFile(dbFile: file);
    } else if (host != null || port != null) {
      final existing = target.whenOrNull(
        network: (existingHost, existingPort) => (host: existingHost, port: existingPort),
      );
      target = ConnectTarget.network(
        host: host ?? existing?.host ?? '',
        port: port ?? existing?.port ?? 0,
      );
    }
    var custom = instance.custom;
    final rawCustom = patch['custom'];
    if (rawCustom is Map) {
      custom = {
        for (final entry in rawCustom.entries) '${entry.key}': '${entry.value ?? ''}',
      };
    }
    final initQueries = patch.containsKey('initQueries')
        ? _parseInitQueries(patch['initQueries'])
        : instance.initQuerys;
    final updated = instance.copyWith(
      name: nextName,
      target: target,
      user: _optionalText(patch['user'] is String ? patch['user'] as String : null) ?? instance.user,
      password: patch.containsKey('password') ? (patch['password']?.toString() ?? '') : instance.password,
      desc: _optionalText(patch['desc'] is String ? patch['desc'] as String : null) ?? instance.desc,
      custom: custom,
      initQuerys: initQueries,
    );
    context.instances.updateInstance(updated);
    return null;
  }
}

class InstancesDeleteTool extends AITool {
  const InstancesDeleteTool();

  @override
  String get name => 'instances_delete';

  @override
  String get signature => 'instances_delete(id)';

  @override
  String get description =>
      'Delete a saved database instance and its database sessions. This is irreversible. Returns {ok: true}.';

  @override
  AIPermissionCapability get capability => AIPermissionCapability.platformDelete;

  @override
  LlmTool get definition => LlmTool(
    name: name,
    description: description,
    parameters: _objectSchema(
      {
        'id': {
          'type': ['integer', 'string'],
          'description': 'Instance id (integer) or instance name (string).',
        },
      },
      required: ['id'],
    ),
  );

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, InstancesDeleteToolInputModel.fromJson);
    final instance = _findInstance(context.instances, data.id);
    if (instance == null) {
      throw ScriptCallException('instance_not_found', 'Database instance not found: ${data.id}');
    }
    await context.instances.deleteInstance(instance.id);
    return null;
  }
}

/// All tools registered for the AI agent and exposed to MCP when allowed.
const List<AITool> kAITools = [
  AskTool(),
  RunScriptTool(),
  ShowWidgetTool(),
  SessionsListTool(),
  SessionsGetTool(),
  SessionsOpenTool(),
  SessionsCloseTool(),
  SessionsSetSchemaTool(),
  QueriesRunTool(),
  QueriesListTool(),
  InstancesListTool(),
  InstancesGetTool(),
  InstancesCreateTool(),
  InstancesUpdateTool(),
  InstancesDeleteTool(),
];

/// Builds the model-facing list of tool signatures and descriptions.
String buildAIToolDocumentation(Iterable<AITool> tools) {
  final buffer = StringBuffer();
  for (final tool in tools) {
    buffer.writeln('- ${tool.signature} — ${tool.description}');
  }
  return buffer.toString().trim();
}

/// Validates and executes one registered tool with service dependencies.
Future<Object?> executeAITool({
  required Iterable<AITool> tools,
  required String name,
  required Map<String, Object?> params,
  required AISessionId sessionId,
  required AIPermissionPolicyModel permissions,
  required AIDBSessionsService dbSessions,
  required InstancesServices instances,
  required AIPermissionRepo permissionRepo,
  LlmToolCall? toolCall,
  AIPermissionMode permissionMode = AIPermissionMode.interactive,
  AIToolApprovalHandler? requestApproval,
  AskQuestionHandler? askQuestion,
  Future<ScriptRunResult> Function(String source)? runScript,
}) async {
  final tool = tools.where((item) => item.name == name).firstOrNull;
  if (tool == null) {
    throw ScriptCallException(
      'method_not_found',
      'Unknown tool: $name. Available: ${tools.map((item) => item.name).join(', ')}',
    );
  }
  final context = AIToolContext(
    sessionId: sessionId,
    permissions: permissions,
    permissionMode: permissionMode,
    dbSessions: dbSessions,
    instances: instances,
    permissionRepo: permissionRepo,
    toolCall: toolCall,
    requestApproval: requestApproval,
    askQuestion: askQuestion,
    runScript: runScript,
    normalizeWidgetInput: parseAndNormalizeWidgetInput,
  );
  try {
    await tool.valid(context, params);
    return await tool.execute(context, params);
  } on AIPermissionDeniedException catch (error) {
    throw ScriptCallException('permission_denied', error.message, data: error.data);
  } on ScriptCallException {
    rethrow;
  } on AIDBException catch (error) {
    throw ScriptCallException(error.code, error.message, data: error.data);
  } catch (error) {
    throw ScriptCallException('internal_error', '$error');
  }
}
