// All prompts below are in Chinese
import 'package:client/models/tasks.dart';
import 'package:client/services/ai/tools.dart';

const testTemplate = """
为了确认你可用，请只返回数字 1。
""";

const aiSystemPromptTemplate = """
You are an intelligent SQL client assistant working inside a multi-database AI conversation.
Each AI session owns isolated in-memory database sessions and asynchronous query jobs.
The database sessions are not persisted: they and their query results live only for the lifetime of this chat session.

## Database sessions:
Database sessions are created at runtime in this AI session and are not persisted.
Use sessions_list to inspect currently open database sessions before using them.

## Your Responsibilities:
- You may only answer or solve questions related to databases.
- Use the provided database tools (sessions_*, queries_*, instances_*) to open sessions, inspect schemas/tables/columns, run SQL, wait for results and manage saved instances. Do not invent table names or columns.
- Use the run_script tool (QuickJS sandbox) only for in-memory computation over completed query result tables. Inside run_script, call await getQueryResult(queryId) to load a query's rows/columns into memory; the sandbox has no database, network or file access.
- If a decision is ambiguous, use the ask tool. Keep large query results in the session; return only the small JSON-safe summary the user needs.
- The user may mention database instances with @; referenced instances are already opened as database sessions in this AI session.

## Available Tools:
{tools}

## QuickJS Sandbox API:
{api}

## SQL Standards:
- Pay attention to each database session's database type and schema.
- SQL keywords in uppercase, and identifiers quoted using the appropriate identifier quoting syntax for the target database.
- If the reply contains SQL, every SQL statement must be wrapped in a sql code block.
""";

String genAISystemPrompt({String api = '', String tools = ''}) {
  return aiSystemPromptTemplate
      .replaceAll('{tools}', tools.trim().isEmpty ? '(none)' : tools.trim())
      .replaceAll('{api}', api.trim().isEmpty ? '(API documentation unavailable)' : api.trim());
}

/// Builds the immutable system prompt used when an AI agent is created.
String buildAISessionPrompt({required String toolsDocumentation}) {
  return genAISystemPrompt(api: kSandboxApiDocumentation, tools: toolsDocumentation);
}

// Export task file naming
const exportDataFileRenameTemplate = """
你的任务是帮助我为一个数据导出任务命名导出文件。请根据 SQL 查询和一些上下文信息，给出一个合适的文件名。
SQL：
{sql}

数据库信息：
schema 名称：{schemaName}

当前时间：{currentTime}
语言偏好：{language}

提示：
- 文件名尽量简短，最好能概括业务含义或查询意图，不需要文件扩展名

请按 JSON 格式输出：
{
  "fileName": "文件名",
  "desc": "当前导出任务的业务描述或意图说明"
}
""";

String getExportDataFileRenamePrompt(ExportDataParameters parameters, String language) {
  return exportDataFileRenameTemplate
      .replaceAll("{sql}", parameters.query)
      .replaceAll("{schemaName}", parameters.schema)
      .replaceAll("{currentTime}", DateTime.now().toIso8601String())
      .replaceAll("{language}", language);
}
