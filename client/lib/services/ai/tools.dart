import 'dart:async';
import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_permission.dart';
import 'package:client/models/ai_session.dart';
import 'package:client/models/ai_tools.dart';
import 'package:client/models/instances.dart';
import 'package:client/models/sessions.dart';
import 'package:client/models/sql_result_detail.dart';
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
      'answer field. Use this when a decision is ambiguous or the user should '
      'choose between concrete alternatives.',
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
  AIPermissionAction get action => AIPermissionAction.read;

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

const String runScriptToolDescription = '''
Execute a JavaScript snippet in an isolated QuickJS sandbox for in-memory computation over one or more tables.
The sandbox has no file system, network, Node APIs or database access. Inside the script, call await getQueryResult(queryId)
to load the rows and columns of a completed query as an in-memory table; combine, filter or aggregate multiple tables in memory.
Return only a small JSON-safe summary; query results stay in the session and can be loaded by queryId.
''';

const String kSandboxApiDocumentation =
    'getQueryResult(queryId) — Load the rows and columns of a completed query as an in-memory table.';

LlmTool buildRunScriptLlmTool(String apiDocumentation) => LlmTool(
  name: runScriptToolName,
  description: '$runScriptToolDescription\n\n$apiDocumentation',
  parameters: {
    'type': 'object',
    'properties': {
      'source': {
        'type': 'string',
        'description':
            'JavaScript source executed as an async function body. Use await getQueryResult(queryId) for query tables and `return` a JSON-safe value.',
      },
    },
    'required': ['source'],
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

RunScriptToolOutputModel _runScriptOutput(String source, ScriptRunResult result) {
  if (result.ok) {
    return RunScriptToolOutputModel(
      status: ToolResultStatus.ok,
      source: source,
      value: result.value,
      summary: 'Script completed',
    );
  }
  final error = result.error ?? '';
  final errorCode = result.errorCode ?? '';
  return RunScriptToolOutputModel(
    status: result.cancelled ? ToolResultStatus.cancelled : ToolResultStatus.failed,
    source: source,
    error: error,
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
  AIPermissionAction get action => AIPermissionAction.read;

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
    return _runScriptOutput(source, result);
  }

  @override
  ToolResult buildToolResult(Object? value) {
    final output = value! as RunScriptToolOutputModel;
    return ToolResult(kind: name, status: output.status, data: jsonEncode(output.toJson()));
  }
}

AgentTool buildAgentTool({
  required AITool tool,
  required Future<Object?> Function(String name, Map<String, Object?> params) execute,
}) {
  return AgentTool(
    definition: tool.definition,
    validator: tool.validateArguments,
    execute: (argumentsJson) async {
      final params = decodeToolArgs(argumentsJson) ?? const <String, Object?>{};
      try {
        final value = await execute(tool.name, params);
        return AgentToolResult(result: tool.buildToolResult(value));
      } on ScriptCallException catch (error) {
        final data = jsonEncode({
          'ok': false,
          'error': error.message,
          'errorCode': error.code,
          if (error.data != null) 'data': error.data,
        });
        return AgentToolResult(result: ToolResult.failed(tool.name, data: data));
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
  AIPermissionAction get action => AIPermissionAction.read;

  @override
  LlmTool get definition => buildShowWidgetLlmTool();

  @override
  bool get exposeToMcp => false;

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
      final meta = <String, Object?>{
        'widgetId': inputModel.widgetId,
        if (inputModel.title != null && inputModel.title!.isNotEmpty) 'title': inputModel.title,
        'root': inputModel.root,
      };
      return ShowWidgetToolOutputModel(
        status: ToolResultStatus.ok,
        widgetId: inputModel.widgetId,
        title: inputModel.title,
        widget: meta,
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
    required Future<Map<String, Object?>> Function(int queryId) getQueryResult,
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
      final queryId = rawQueryId is num ? rawQueryId.toInt() : int.tryParse('$rawQueryId');
      if (queryId == null) {
        throw const ScriptCallException('invalid_arguments', '"queryId" must be a number.');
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
  required AIToolContext context,
  required String toolName,
  required AIPermissionAction action,
  required Map<String, Object?> params,
}) {
  return AIPermissionApprovalRequestModel(
    id: const Uuid().v4(),
    type: AIPermissionTypes.toolCall,
    action: action,
    target: toolName,
    targetLabel: _approvalTargetLabel(context, toolName, params),
    preview: _approvalPreview(params),
  );
}

String? _approvalPreview(Map<String, Object?> params) {
  final sql = _optionalParamString(params, 'sql');
  if (sql != null) return sql;
  final patch = params['patch'];
  if (patch is Map) return const JsonEncoder.withIndent('  ').convert(patch);
  if (params.isEmpty) return null;
  try {
    final encoded = const JsonEncoder.withIndent('  ').convert(params);
    return encoded.length > 4000 ? '${encoded.substring(0, 4000)}\n…' : encoded;
  } catch (_) {
    return null;
  }
}

String? _approvalTargetLabel(
  AIToolContext context,
  String toolName,
  Map<String, Object?> params,
) {
  try {
    if (toolName.startsWith('sessions_') || toolName == 'queries_run') {
      final dbSessionId = _optionalParamSessionId(params);
      if (dbSessionId != null) {
        final session = context.dbSessions.dbSessionOf(context.sessionId, dbSessionId);
        if (session != null) {
          return [session.instanceName, if (session.schema != null) session.schema!.toString()].join(' / ');
        }
      }
      if (toolName == 'sessions_open') {
        final instance = _findInstance(context.instances, params['instance']);
        return instance?.name;
      }
    }
    if (toolName.startsWith('instances_')) {
      final id = params['id'];
      if (id != null) {
        final instance = _findInstance(context.instances, id);
        if (instance != null) return instance.name;
      }
      return params['name']?.toString();
    }
  } catch (_) {}
  return null;
}

String? _optionalParamString(Map<String, Object?> params, String key) {
  final value = params[key];
  if (value == null) return null;
  final text = '$value'.trim();
  return text.isEmpty ? null : text;
}

SessionId? _optionalParamSessionId(Map<String, Object?> params) {
  final raw = params['sessionId'];
  if (raw == null) return null;
  final text = '$raw'.trim();
  if (text.isEmpty) return null;
  final parsed = int.tryParse(text);
  if (parsed == null) return null;
  return SessionId(value: parsed);
}

typedef AIToolApprovalHandler = Future<bool> Function(AIPermissionApprovalRequestModel request);

/// Runtime context injected into one tool validation/execution.
class AIToolContext {
  const AIToolContext({
    required this.sessionId,
    required this.permissions,
    required this.permissionMode,
    required this.dbSessions,
    required this.instances,
    required this.permissionRepo,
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
  AIPermissionAction get action;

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

  /// Dynamic tools such as queries_run may resolve a more specific action.
  AIPermissionAction? resolvePermissionAction(
    AIToolContext context,
    Map<String, Object?> input,
  ) => action;

  /// Whether the tool is exposed through the local MCP server.
  bool get exposeToMcp => true;

  /// Converts one successful [execute] value into a tool result envelope.
  ToolResult buildToolResult(Object? value) => ToolResult.ok(name, data: jsonEncode({'ok': true, 'value': value}));

  /// Converts one successful [execute] value into the MCP tool call payload.
  Map<String, Object?> toMcpResult(Object? value) => {'ok': true, 'value': value};

  Future<void> valid(
    AIToolContext context,
    Map<String, Object?> input,
  ) async {
    final realAction = resolvePermissionAction(context, input);
    if (realAction == null) return;
    await context.permissionRepo.authorizeTool(
      toolName: name,
      action: realAction,
      permissions: context.permissions,
      buildApprovalRequest: () => _buildApprovalRequest(
        context: context,
        toolName: name,
        action: realAction,
        params: input,
      ),
      mode: context.permissionMode,
      requestApproval: context.requestApproval,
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

AIPermissionAction _classifySqlAction(String sql, DialectType dialect) {
  try {
    final parts = splitSQL(
      dialect,
      sql,
      skipWhitespace: true,
      skipComment: true,
    ).map((chunk) => chunk.content.trim()).where((text) => text.isNotEmpty).toList();
    if (parts.isEmpty) return AIPermissionAction.query;
    var action = AIPermissionAction.query;
    for (final part in parts) {
      final parsed = parser(dialect, part);
      if (parsed.isDangerousSQL) return AIPermissionAction.delete;
      if (parsed.sqlType != SQLType.dql) {
        action = AIPermissionAction.write;
      }
    }
    return action;
  } catch (_) {
    return AIPermissionAction.delete;
  }
}

AIPermissionAction _sqlAction(
  AIDBSessionsService dbSessions,
  AISessionId sessionId,
  QueriesRunToolInputModel input,
) {
  final sql = input.sql;
  var dialect = DialectType.mysql;
  try {
    final session = dbSessions.dbSessionOf(sessionId, SessionId(value: input.sessionId));
    if (session != null) dialect = session.dbType.dialectType;
  } catch (_) {}
  return _classifySqlAction(sql, dialect);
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

Map<String, Object?> _sessionJson(AIDBSessionModel session) => {
  'sessionId': session.id.value,
  'instanceId': session.instanceId.value,
  'instance': session.instanceName,
  'dbType': session.dbType.name,
  'schema': session.schema?.toString(),
  'state': session.state.name,
  'error': session.error,
};

Map<String, Object?> _queryJson(SQLResultDetailModel query) {
  final data = query.data;
  return {
    'queryId': query.resultId.value,
    'sessionId': query.resultId.sessionId.value,
    'sql': query.query ?? '',
    'state': query.state.name,
    if (query.executeTime != null) 'executeTimeMs': query.executeTime!.inMilliseconds,
    if (query.error != null) 'error': query.error,
    if (query.errorCode != null) 'errorCode': query.errorCode,
    if (data != null) 'affectedRows': data.affectedRows.toString(),
    'columns': [
      for (final column in data?.columns ?? const <BaseQueryColumn>[])
        {'name': column.name, 'type': column.dataType().name},
    ],
    'rowCount': data?.rows.length ?? 0,
  };
}

Map<String, Object?> _sanitizedInstance(InstanceModel instance) => {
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
  'custom': instance.custom,
  'initQueries': instance.initQuerys,
  'activeSchemas': [for (final schema in instance.activeSchemas) schema.toString()],
};

AIDBSessionModel _sessionFor(AIToolContext context, int sessionId) {
  final session = context.dbSessions.dbSessionOf(context.sessionId, SessionId(value: sessionId));
  if (session == null) {
    throw ScriptCallException('session_not_found', 'Unknown database session: $sessionId');
  }
  return session;
}

List<MetaDataNode> _metadataRoots(InstanceMetadataModel metadata, String? schemaText) {
  final text = schemaText?.trim() ?? '';
  if (text.isEmpty) return metadata.metadata;
  final node = getNodeByDatabaseRef(metadata.metadata, DatabaseRef.fromString(text));
  if (node == null) return const [];
  return node.items ?? [node];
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

class SessionsListTool extends AITool {
  const SessionsListTool();

  @override
  String get name => 'sessions_list';

  @override
  String get signature => 'sessions_list()';

  @override
  String get description => 'List database sessions opened in this AI session.';

  @override
  AIPermissionAction get action => AIPermissionAction.read;

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    return {
      'sessions': [
        for (final session in context.dbSessions.dbSessionsOf(context.sessionId)) _sessionJson(session),
      ],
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
  String get description => 'Get one database session by id.';

  @override
  AIPermissionAction get action => AIPermissionAction.read;

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, SessionsGetToolInputModel.fromJson);
    final dbSessionId = SessionId(value: data.sessionId);
    final session = context.dbSessions.dbSessionOf(context.sessionId, dbSessionId);
    if (session == null) {
      throw ScriptCallException('session_not_found', 'Unknown database session: ${dbSessionId.value}');
    }
    return _sessionJson(session);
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
      'Open a database session for a saved instance in this AI session. `instance` accepts a name or id.';

  @override
  AIPermissionAction get action => AIPermissionAction.read;

  @override
  Future<void> valid(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, SessionsOpenToolInputModel.fromJson);
    await super.valid(context, input);
    _requireInstanceValue(data.instance);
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
    return _sessionJson(session);
  }
}

class SessionsCloseTool extends AITool {
  const SessionsCloseTool();

  @override
  String get name => 'sessions_close';

  @override
  String get signature => 'sessions_close(sessionId)';

  @override
  String get description => 'Close a database session.';

  @override
  AIPermissionAction get action => AIPermissionAction.read;

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, SessionsCloseToolInputModel.fromJson);
    final dbSessionId = SessionId(value: data.sessionId);
    await context.dbSessions.closeSession(context.sessionId, dbSessionId);
    return {'sessionId': dbSessionId.value, 'closed': true};
  }
}

class SessionsSetSchemaTool extends AITool {
  const SessionsSetSchemaTool();

  @override
  String get name => 'sessions_setSchema';

  @override
  String get signature => 'sessions_setSchema(sessionId, schema)';

  @override
  String get description => 'Switch the current schema/database of a database session.';

  @override
  AIPermissionAction get action => AIPermissionAction.update;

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
    final session = await context.dbSessions.setSessionSchema(
      context.sessionId,
      SessionId(value: data.sessionId),
      schema,
    );
    return _sessionJson(session);
  }
}

class SessionsListSchemasTool extends AITool {
  const SessionsListSchemasTool();

  @override
  String get name => 'sessions_listSchemas';

  @override
  String get signature => 'sessions_listSchemas(sessionId)';

  @override
  String get description => 'List schemas/databases available on the instance of a database session.';

  @override
  AIPermissionAction get action => AIPermissionAction.read;

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, SessionsListSchemasToolInputModel.fromJson);
    final session = _sessionFor(context, data.sessionId);
    final metadata = await context.instances.getMetadata(session.instanceId);
    return {
      'sessionId': session.id.value,
      'instance': session.instanceName,
      'dbType': session.dbType.name,
      'version': metadata.version,
      'schemas': [for (final schema in metadata.schemas) schema.toString()],
    };
  }
}

class SessionsListTablesTool extends AITool {
  const SessionsListTablesTool();

  @override
  String get name => 'sessions_listTables';

  @override
  String get signature => 'sessions_listTables(sessionId, {schema?})';

  @override
  String get description => 'List tables of a database session, optionally narrowed to a schema/database reference.';

  @override
  AIPermissionAction get action => AIPermissionAction.read;

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, SessionsListTablesToolInputModel.fromJson);
    final session = _sessionFor(context, data.sessionId);
    final schemaText = _optionalText(data.schema) ?? session.schema?.toString();
    final metadata = await context.instances.getMetadata(session.instanceId);
    final roots = _metadataRoots(metadata, schemaText);
    if (schemaText != null && schemaText.trim().isNotEmpty && roots.isEmpty) {
      throw ScriptCallException('schema_not_found', 'Schema not found: $schemaText');
    }
    final tables = <Map<String, Object?>>[];
    void walk(MetaDataNode node, String? database, String? schema) {
      var db = database;
      var sc = schema;
      if (node.type == MetaType.database) db = node.value;
      if (node.type == MetaType.schema) sc = node.value;
      if (node.type == MetaType.table && tables.length < 500) {
        tables.add({
          'name': node.value,
          if (db != null) 'database': db,
          if (sc != null) 'schema': sc,
        });
      }
      for (final child in node.items ?? const <MetaDataNode>[]) {
        walk(child, db, sc);
      }
    }

    for (final root in roots) {
      walk(root, null, null);
    }
    return {
      'sessionId': session.id.value,
      'schema': schemaText,
      'tableCount': tables.length,
      'tables': tables,
    };
  }
}

class SessionsListColumnsTool extends AITool {
  const SessionsListColumnsTool();

  @override
  String get name => 'sessions_listColumns';

  @override
  String get signature => 'sessions_listColumns(sessionId, table, {schema?})';

  @override
  String get description => 'List columns and data types of a table in a database session.';

  @override
  AIPermissionAction get action => AIPermissionAction.read;

  @override
  Future<void> valid(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, SessionsListColumnsToolInputModel.fromJson);
    await super.valid(context, input);
    _requireStringValue(data.table, 'table');
  }

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, SessionsListColumnsToolInputModel.fromJson);
    final session = _sessionFor(context, data.sessionId);
    final tableName = _requireStringValue(data.table, 'table');
    final schemaText = _optionalText(data.schema) ?? session.schema?.toString();
    final metadata = await context.instances.getMetadata(session.instanceId);
    final roots = _metadataRoots(metadata, schemaText);
    MetaDataNode? tableNode;
    void find(MetaDataNode node) {
      if (tableNode != null) return;
      if (node.type == MetaType.table && node.value == tableName) {
        tableNode = node;
        return;
      }
      for (final child in node.items ?? const <MetaDataNode>[]) {
        find(child);
      }
    }

    for (final root in roots) {
      find(root);
      if (tableNode != null) break;
    }
    if (tableNode == null) {
      throw ScriptCallException('table_not_found', 'Table not found: $tableName');
    }
    final columns = <Map<String, Object?>>[];
    for (final child in tableNode!.items ?? const <MetaDataNode>[]) {
      if (child.type != MetaType.column) continue;
      final dataType =
          child.props[MetaDataPropType.dataType]?.value ?? child.props[MetaDataPropType.dataTypeName]?.value ?? '';
      columns.add({'name': child.value, 'data_type': '$dataType'});
    }
    return {
      'sessionId': session.id.value,
      'table': tableName,
      'schema': schemaText,
      'columns': columns,
    };
  }
}

class QueriesRunTool extends AITool {
  const QueriesRunTool();

  @override
  String get name => 'queries_run';

  @override
  String get signature => 'queries_run({sessionId, sql})';

  @override
  String get description =>
      'Submit SQL to a database session. Returns a queryId immediately; read status/result with that id. '
      'DQL is a query capability; writes/updates modify data and dangerous SQL is destructive.';

  @override
  AIPermissionAction get action => AIPermissionAction.query;

  @override
  AIPermissionAction? resolvePermissionAction(AIToolContext context, Map<String, Object?> input) {
    final data = _decodeInput(input, QueriesRunToolInputModel.fromJson);
    return _sqlAction(context.dbSessions, context.sessionId, data);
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
    final query = context.dbSessions.runQuery(
      context.sessionId,
      SessionId(value: data.sessionId),
      sql,
    );
    return _queryJson(query);
  }
}

class QueriesStatusTool extends AITool {
  const QueriesStatusTool();

  @override
  String get name => 'queries_status';

  @override
  String get signature => 'queries_status(queryId)';

  @override
  String get description => 'Get the current state of a query.';

  @override
  AIPermissionAction get action => AIPermissionAction.read;

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, QueriesStatusToolInputModel.fromJson);
    return _queryJson(context.dbSessions.queryOf(context.sessionId, data.queryId));
  }
}

class QueriesWaitTool extends AITool {
  const QueriesWaitTool();

  @override
  String get name => 'queries_wait';

  @override
  String get signature => 'queries_wait(queryId, {timeoutMs?})';

  @override
  String get description => 'Wait until a query finishes or timeoutMs elapses; returns the query state.';

  @override
  AIPermissionAction get action => AIPermissionAction.read;

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, QueriesWaitToolInputModel.fromJson);
    return _queryJson(
      await context.dbSessions.waitQuery(
        context.sessionId,
        data.queryId,
        timeoutMs: data.timeoutMs ?? 30000,
      ),
    );
  }
}

class QueriesCancelTool extends AITool {
  const QueriesCancelTool();

  @override
  String get name => 'queries_cancel';

  @override
  String get signature => 'queries_cancel(queryId)';

  @override
  String get description => 'Cancel a queued or running query.';

  @override
  AIPermissionAction get action => AIPermissionAction.read;

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, QueriesCancelToolInputModel.fromJson);
    context.dbSessions.cancelQuery(context.sessionId, data.queryId);
    return _queryJson(context.dbSessions.queryOf(context.sessionId, data.queryId));
  }
}

class QueriesListTool extends AITool {
  const QueriesListTool();

  @override
  String get name => 'queries_list';

  @override
  String get signature => 'queries_list({sessionId?})';

  @override
  String get description => 'List queries, optionally filtered by database session.';

  @override
  AIPermissionAction get action => AIPermissionAction.read;

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, QueriesListToolInputModel.fromJson);
    final dbSessionId = data.sessionId == null ? null : SessionId(value: data.sessionId!);
    final queries = [
      for (final query in context.dbSessions.listQueries(context.sessionId, dbSessionId: dbSessionId))
        _queryJson(query),
    ];
    return {'queries': queries};
  }
}

class InstancesListTool extends AITool {
  const InstancesListTool();

  @override
  String get name => 'instances_list';

  @override
  String get signature => 'instances_list()';

  @override
  String get description => 'List saved database instances (sensitive credentials are omitted).';

  @override
  AIPermissionAction get action => AIPermissionAction.read;

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final list = context.instances.instances('', pageNumber: 1, pageSize: 200).instances;
    return {
      'instances': [for (final instance in list) _sanitizedInstance(instance)],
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
  String get description => 'Get one saved database instance by id or name (sensitive credentials are omitted).';

  @override
  AIPermissionAction get action => AIPermissionAction.read;

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, InstancesGetToolInputModel.fromJson);
    final instance = _findInstance(context.instances, data.id);
    if (instance == null) {
      throw ScriptCallException('instance_not_found', 'Database instance not found: ${data.id}');
    }
    return _sanitizedInstance(instance);
  }
}

class InstancesRefreshMetadataTool extends AITool {
  const InstancesRefreshMetadataTool();

  @override
  String get name => 'instances_refreshMetadata';

  @override
  String get signature => 'instances_refreshMetadata(id)';

  @override
  String get description => 'Refresh and return the metadata summary of a saved database instance.';

  @override
  AIPermissionAction get action => AIPermissionAction.read;

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, InstancesRefreshMetadataToolInputModel.fromJson);
    final instance = _findInstance(context.instances, data.id);
    if (instance == null) {
      throw ScriptCallException('instance_not_found', 'Database instance not found: ${data.id}');
    }
    try {
      await context.instances.refreshMetadata(instance.id);
      final metadata = await context.instances.getMetadata(instance.id);
      return {
        'instance': _sanitizedInstance(instance),
        'version': metadata.version,
        'schemas': [for (final schema in metadata.schemas) schema.toString()],
      };
    } catch (error) {
      throw ScriptCallException('metadata_failed', 'Failed to refresh metadata: $error');
    }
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
      'Create a saved database instance. Use `file` for file-based databases or `host`/`port` for network databases.';

  @override
  AIPermissionAction get action => AIPermissionAction.write;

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
        'Unknown dbType "$dbTypeText". Expected one of: ${DatabaseType.values.map((e) => e.name).join(', ')}',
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
    return _sanitizedInstance(created);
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
      'Update a saved database instance. Patch accepts name, host, port, file, user, password, desc, custom, initQueries.';

  @override
  AIPermissionAction get action => AIPermissionAction.update;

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
    return _sanitizedInstance(updated);
  }
}

class InstancesDeleteTool extends AITool {
  const InstancesDeleteTool();

  @override
  String get name => 'instances_delete';

  @override
  String get signature => 'instances_delete(id)';

  @override
  String get description => 'Delete a saved database instance and its database sessions.';

  @override
  AIPermissionAction get action => AIPermissionAction.delete;

  @override
  Future<Object?> execute(AIToolContext context, Map<String, Object?> input) async {
    final data = _decodeInput(input, InstancesDeleteToolInputModel.fromJson);
    final instance = _findInstance(context.instances, data.id);
    if (instance == null) {
      throw ScriptCallException('instance_not_found', 'Database instance not found: ${data.id}');
    }
    await context.instances.deleteInstance(instance.id);
    return {'id': instance.id.value, 'deleted': true};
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
  SessionsListSchemasTool(),
  SessionsListTablesTool(),
  SessionsListColumnsTool(),
  QueriesRunTool(),
  QueriesStatusTool(),
  QueriesWaitTool(),
  QueriesCancelTool(),
  QueriesListTool(),
  InstancesListTool(),
  InstancesGetTool(),
  InstancesRefreshMetadataTool(),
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
