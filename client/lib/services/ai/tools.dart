import 'dart:convert';

import 'package:ai_agent/ai_agent.dart';
import 'package:client/models/ai_chat.dart';
import 'package:client/models/ai_chat_tools.dart';
import 'package:js_sandbox/js_sandbox.dart';
import 'package:dynamic_widget/dynamic_widget.dart';

/// Chat-side tool id for interactive questions.
const askToolId = 'ask';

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
    final question = AskQuestionModel.fromJson(Map<String, dynamic>.from(decoded));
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

/// Builds the business-owned `ask` tool so the agent loop can register it like any other tool.
AgentTool buildAskTool({required AskQuestionHandler askQuestion}) {
  return AgentTool(
    definition: askLlmTool,
    risk: ToolRisk.readOnly,
    validator: (argumentsJson) => parseAskQuestion(argumentsJson) != null,
    execute: (argumentsJson) async {
      final question = parseAskQuestion(argumentsJson);
      if (question == null) {
        const output = AskToolOutputModel(
          status: ToolResultStatus.failed,
          error: 'ask needs a question and 2–6 options ({id, label}).',
        );
        return AgentToolResult(
          result: ToolResult.failed(askToolId, data: jsonEncode(output.toJson())),
        );
      }
      final payload = await askQuestion(question);
      final output = payload.copyWith(question: question.question);
      return AgentToolResult(
        result: ToolResult(
          kind: askToolId,
          status: output.status,
          data: jsonEncode(output.toJson()),
        ),
      );
    },
  );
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

RunScriptToolInputModel? decodeRunScriptInput(String argumentsJson) {
  try {
    final decoded = jsonDecode(argumentsJson);
    if (decoded is! Map) return null;
    return RunScriptToolInputModel.fromJson(Map<String, dynamic>.from(decoded));
  } catch (_) {
    return null;
  }
}

AgentToolResult encodeRunScriptToolResult(String source, ScriptRunResult result) {
  if (result.ok) {
    final output = RunScriptToolOutputModel(
      status: ToolResultStatus.ok,
      source: source,
      value: result.value,
      summary: 'Script completed',
    );
    return AgentToolResult(
      result: ToolResult.ok(runScriptToolName, data: jsonEncode(output.toJson())),
    );
  }
  final error = result.error ?? '';
  final errorCode = result.errorCode ?? '';
  final output = RunScriptToolOutputModel(
    status: result.cancelled ? ToolResultStatus.cancelled : ToolResultStatus.failed,
    source: source,
    error: error,
    errorCode: errorCode.isEmpty ? null : errorCode,
  );
  return AgentToolResult(
    result: ToolResult(kind: runScriptToolName, status: output.status, data: jsonEncode(output.toJson())),
  );
}

const String runScriptToolName = 'run_script';

const String runScriptToolDescription = '''
Execute a JavaScript snippet in an isolated QuickJS sandbox for in-memory computation over one or more tables.
The sandbox has no file system, network, Node APIs or database access. Inside the script, call await getQueryResult(queryId)
to load the rows and columns of a completed query as an in-memory table; combine, filter or aggregate multiple tables in memory.
Return only a small JSON-safe summary; query results stay in the session and can be loaded by queryId.
''';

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

AgentTool buildRunScriptTool({
  required String apiDocumentation,
  required Future<ScriptRunResult> Function(String source) runScript,
}) {
  return AgentTool(
    definition: buildRunScriptLlmTool(apiDocumentation),
    risk: ToolRisk.readOnly,
    validator: (argumentsJson) {
      final input = decodeRunScriptInput(argumentsJson);
      return input != null && input.source.trim().isNotEmpty;
    },
    execute: (argumentsJson) async {
      final input = decodeRunScriptInput(argumentsJson);
      if (input == null) {
        const output = RunScriptToolOutputModel(
          status: ToolResultStatus.failed,
          error: 'Invalid arguments JSON.',
          errorCode: 'invalid_arguments',
        );
        return AgentToolResult(
          result: ToolResult.failed(runScriptToolName, data: jsonEncode(output.toJson())),
        );
      }
      if (input.source.trim().isEmpty) {
        final output = RunScriptToolOutputModel(
          status: ToolResultStatus.failed,
          source: input.source,
          error: 'Script source is empty.',
          errorCode: 'invalid_arguments',
        );
        return AgentToolResult(
          result: ToolResult.failed(runScriptToolName, data: jsonEncode(output.toJson())),
        );
      }
      final result = await runScript(input.source);
      return encodeRunScriptToolResult(input.source, result);
    },
  );
}

AgentTool buildSandboxTool({
  required AIChatToolDescriptorModel descriptor,
  required Future<Object?> Function(String name, Map<String, Object?> params) invoke,
  Future<void> Function(Map<String, Object?> params)? permissionCheck,
}) {
  return AgentTool(
    definition: LlmTool(
      name: descriptor.name,
      description: '${descriptor.signature} — ${descriptor.description}',
      parameters: const {
        'type': 'object',
        'properties': <String, Object?>{},
        'additionalProperties': true,
      },
    ),
    risk: ToolRisk.readOnly,
    execute: (argumentsJson) async {
      final params = decodeToolArgs(argumentsJson) ?? const <String, Object?>{};
      try {
        if (permissionCheck != null) {
          await permissionCheck(params);
        }
        final value = await invoke(descriptor.name, params);
        return AgentToolResult(
          result: ToolResult.ok(descriptor.name, data: jsonEncode({'ok': true, 'value': value})),
        );
      } on ScriptCallException catch (error) {
        final data = jsonEncode({
          'ok': false,
          'error': error.message,
          'errorCode': error.code,
          if (error.data != null) 'data': error.data,
        });
        return AgentToolResult(result: ToolResult.failed(descriptor.name, data: data));
      } catch (error) {
        final data = jsonEncode({
          'ok': false,
          'error': '$error',
          'errorCode': 'tool_failed',
        });
        return AgentToolResult(result: ToolResult.failed(descriptor.name, data: data));
      }
    },
  );
}

const String showWidgetToolName = 'show_widget';
const int kAIChatWidgetMaxPayloadBytes = 256 * 1024;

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

AgentTool buildShowWidgetTool({
  required ShowWidgetToolInputModel Function(Map<String, Object?> args) normalizeInput,
}) {
  return AgentTool(
    definition: buildShowWidgetLlmTool(),
    risk: ToolRisk.readOnly,
    execute: (argumentsJson) async {
      final args = decodeToolArgs(argumentsJson);
      if (args == null) {
        const output = ShowWidgetToolOutputModel(
          status: ToolResultStatus.failed,
          error: 'Invalid arguments JSON.',
          errorCode: 'invalid_arguments',
        );
        return AgentToolResult(
          result: ToolResult.failed(showWidgetToolName, data: jsonEncode(output.toJson())),
        );
      }
      try {
        final input = normalizeInput(args);
        final meta = <String, Object?>{
          'widgetId': input.widgetId,
          if (input.title != null && input.title!.isNotEmpty) 'title': input.title,
          'root': input.root,
        };
        final output = ShowWidgetToolOutputModel(
          status: ToolResultStatus.ok,
          widgetId: input.widgetId,
          title: input.title,
          widget: meta,
          summary: 'Widget rendered',
        );
        return AgentToolResult(
          result: ToolResult.ok(showWidgetToolName, data: jsonEncode(output.toJson())),
        );
      } on DynamicWidgetValidationException catch (error) {
        final output = ShowWidgetToolOutputModel(
          status: ToolResultStatus.failed,
          error: error.message,
          errorCode: 'invalid_widget_spec',
          path: error.path,
        );
        return AgentToolResult(
          result: ToolResult.failed(showWidgetToolName, data: jsonEncode(output.toJson())),
        );
      } catch (error) {
        final output = ShowWidgetToolOutputModel(
          status: ToolResultStatus.failed,
          error: '$error',
          errorCode: 'show_widget_failed',
        );
        return AgentToolResult(
          result: ToolResult.failed(showWidgetToolName, data: jsonEncode(output.toJson())),
        );
      }
    },
  );
}
