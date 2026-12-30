import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'provider.dart';

/// Loads a stored chat picture when a multimodal request is encoded.
typedef ImageBytesReader = Future<Uint8List?> Function(String id);

/// An OpenAI-compatible chat-completions provider.
///
/// Works against OpenAI, DeepSeek, OpenRouter, Ollama, Opencode and any other
/// host that speaks the same `/chat/completions` shape.
class OpenAiCompatibleProvider extends LlmProvider {
  OpenAiCompatibleProvider({
    required this.apiKey,
    this.baseUrl = 'https://api.openai.com/v1',
    this.model = 'gpt-4o-mini',
    this.name = 'openai',
    this.vision = false,
    this.contextWindowTokens = LlmUsage.contextWindowTokens,
    Map<String, String> headers = const {},
    this.readImage,
    http.Client? client,
  }) : headers = _resolveHeaders(baseUrl, headers),
       _client = client ?? http.Client(),
       _ownsClient = client == null;

  static const String _openCodeGoBasePrefix = 'https://opencode.ai/inference/go/openai';
  static const String _openCodeGoModelsUrl = 'https://opencode.ai/inference/go/v1/models';
  static int _openCodeSessionCounter = 0;

  static bool _isOpenCodeGoBaseUrl(String baseUrl) {
    return baseUrl.trim().toLowerCase().startsWith(_openCodeGoBasePrefix);
  }

  static Map<String, String> _resolveHeaders(String baseUrl, Map<String, String> headers) {
    if (!_isOpenCodeGoBaseUrl(baseUrl) || headers.containsKey('x-opencode-session')) {
      return headers;
    }
    final value = 'ses_${DateTime.now().microsecondsSinceEpoch}_${_openCodeSessionCounter++}';
    return {...headers, 'x-opencode-session': value};
  }

  @override
  final String name;

  final String apiKey;
  final String baseUrl;
  final String model;

  /// When false, pictures stay out of the request body.
  final bool vision;

  @override
  final int contextWindowTokens;
  final Map<String, String> headers;
  final ImageBytesReader? readImage;
  final http.Client _client;
  final bool _ownsClient;

  Uri _endpoint(String suffix) {
    final trimmed = baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    if (trimmed.endsWith('/chat/completions') && suffix == 'chat/completions') {
      return Uri.parse(trimmed);
    }
    if (trimmed.endsWith('/models') && suffix == 'models') {
      return Uri.parse(trimmed);
    }
    return Uri.parse('$trimmed/$suffix');
  }

  @override
  Stream<LlmEvent> complete(LlmRequest request) async* {
    final uri = _endpoint('chat/completions');
    final stream = request.stream;
    final List<Map<String, Object?>> messages;
    try {
      messages = [for (final message in request.messages) await _encodeMessage(message)];
    } catch (error) {
      yield LlmError('Could not encode the model request: $error');
      return;
    }
    final body = <String, Object?>{
      'model': request.model ?? model,
      'messages': messages,
      'stream': stream,
      if (stream) 'stream_options': {'include_usage': true},
      if (request.tools.isNotEmpty) 'tools': [for (final tool in request.tools) tool.toJson()],
      if (request.temperature != null) 'temperature': request.temperature,
      if (request.maxTokens != null) 'max_tokens': request.maxTokens,
    };

    http.StreamedResponse response;
    try {
      final httpRequest = http.Request('POST', uri)
        ..headers.addAll({
          'content-type': 'application/json',
          'authorization': 'Bearer $apiKey',
          if (stream) 'accept': 'text/event-stream',
          ...headers,
        })
        ..body = jsonEncode(body);
      response = await _client.send(httpRequest);
    } catch (error) {
      yield LlmError('Could not reach the model: $error');
      return;
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final raw = await response.stream.bytesToString();
      yield LlmError('The model returned HTTP ${response.statusCode}: ${_brief(raw)}');
      return;
    }

    final contentType = response.headers['content-type'] ?? '';
    if (stream && contentType.contains('event-stream')) {
      yield* _readSse(response);
      return;
    }

    final raw = await response.stream.bytesToString();
    yield* _readJson(raw);
  }

  /// Requests the model ids advertised by the endpoint's `/models` route.
  Uri _modelsUri() {
    if (_isOpenCodeGoBaseUrl(baseUrl)) {
      return Uri.parse(_openCodeGoModelsUrl);
    }
    return _endpoint('models');
  }

  Future<List<String>> fetchModels() async {
    final uri = _modelsUri();
    http.Response response;
    try {
      response = await _client.get(
        uri,
        headers: {
          if (apiKey.trim().isNotEmpty) 'authorization': 'Bearer ${apiKey.trim()}',
          ...headers,
        },
      );
    } catch (error) {
      throw LlmException('Could not reach the model: $error');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw LlmException('The model returned HTTP ${response.statusCode}: ${_brief(response.body)}');
    }
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const LlmException('The model returned a response that was not JSON');
    }
    if (decoded is! Map) {
      throw const LlmException('The model returned a malformed model list');
    }
    final data = decoded['data'];
    if (data is! List) {
      throw const LlmException('The model returned no model list');
    }
    final ids = <String>{};
    for (final item in data) {
      if (item is! Map) continue;
      final api = item['api'];
      if (api is Map && !api.containsKey('chat-completions')) {
        continue;
      }
      final type = item['type'];
      if (type is String &&
          const {'embedding', 'image', 'audio', 'video', 'decision', 'moderation', 'rerank'}.contains(type)) {
        continue;
      }
      final id = item['id'];
      if (id is String && id.trim().isNotEmpty) {
        ids.add(id.trim());
      }
    }
    return ids.toList()..sort();
  }

  /// A read-only check that the endpoint accepts this key.
  Future<void> probe() async {
    await fetchModels();
  }

  Stream<LlmEvent> _readSse(http.StreamedResponse response) async* {
    final pending = <_StreamingToolCall>[];
    var finish = 'stop';
    var sawToolDelta = false;
    LlmUsage? usage;
    await for (final line in response.stream.transform(utf8.decoder).transform(const LineSplitter())) {
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      if (data.isEmpty || data == '[DONE]') continue;
      Object? decoded;
      try {
        decoded = jsonDecode(data);
      } on FormatException {
        continue;
      }
      if (decoded is! Map) continue;
      final event = _asMap(decoded);
      final seen = _usageOf(event);
      if (seen != null) usage = seen;
      final choices = event['choices'];
      if (choices is! List || choices.isEmpty) continue;
      final choiceRaw = choices.first;
      if (choiceRaw is! Map) continue;
      final choice = _asMap(choiceRaw);
      final reason = choice['finish_reason'];
      if (reason is String && reason.isNotEmpty) finish = reason;
      final delta = choice['delta'];
      if (delta is! Map) continue;
      final piece = _asMap(delta);
      for (final text in _reasoningPieces(piece)) {
        yield LlmReasoningDelta(text);
      }
      for (final text in _textPieces(piece)) {
        yield LlmTextDelta(text);
      }
      final toolCallsRaw = piece['tool_calls'];
      if (toolCallsRaw is List && toolCallsRaw.isNotEmpty) {
        sawToolDelta = true;
        for (final item in toolCallsRaw) {
          if (item is Map) _applyToolCallDelta(_asMap(item), pending);
        }
      }
    }

    final calls = [
      for (var i = 0; i < pending.length; i++)
        if (pending[i].name.isNotEmpty)
          LlmToolCall(
            id: pending[i].id.isNotEmpty ? pending[i].id : 'call_$i',
            name: pending[i].name,
            arguments: _argumentsString(pending[i].argumentsJson),
          ),
    ];
    if (calls.isNotEmpty || (sawToolDelta && finish == 'stop')) {
      if (calls.isNotEmpty) yield LlmToolCalls(calls);
      if (sawToolDelta && calls.isEmpty) finish = 'tool_calls';
    }
    if (usage != null) recordUsage(usage);
    yield LlmFinished(finishReason: finish, usage: usage);
  }

  Stream<LlmEvent> _readJson(String raw) async* {
    Map<String, Object?> decoded;
    try {
      decoded = jsonDecode(raw) as Map<String, Object?>;
    } on FormatException {
      yield const LlmError('The model returned a response that was not JSON');
      return;
    }

    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) {
      yield const LlmError('The model returned no choices');
      return;
    }
    final choice = choices.first;
    if (choice is! Map) {
      yield const LlmError('The model returned a malformed choice');
      return;
    }
    final message = choice['message'];
    if (message is! Map) {
      yield const LlmError('The model returned a malformed message');
      return;
    }

    final piece = _asMap(message);
    for (final text in _reasoningPieces(piece)) {
      yield LlmReasoningDelta(text);
    }
    for (final text in _textPieces(piece)) {
      yield LlmTextDelta(text);
    }

    final rawCalls = message['tool_calls'];
    if (rawCalls is List && rawCalls.isNotEmpty) {
      final calls = <LlmToolCall>[];
      for (final rawCall in rawCalls) {
        if (rawCall is! Map) continue;
        final function = rawCall['function'];
        if (function is! Map) continue;
        final name = function['name'] as String? ?? '';
        if (name.isEmpty) continue;
        calls.add(
          LlmToolCall(
            id: rawCall['id'] as String? ?? 'call_${calls.length}',
            name: name,
            arguments: _argumentsString(function['arguments']),
          ),
        );
      }
      if (calls.isNotEmpty) yield LlmToolCalls(calls);
    }

    final usage = _usageOf(decoded);
    if (usage != null) recordUsage(usage);
    yield LlmFinished(finishReason: choice['finish_reason'] as String? ?? 'stop', usage: usage);
  }

  static void _applyToolCallDelta(Map<String, Object?> item, List<_StreamingToolCall> pending) {
    final index = _toolCallIndex(item['index'], pending, item);
    while (pending.length <= index) {
      pending.add(_StreamingToolCall());
    }
    final slot = pending[index];
    final id = item['id'] as String?;
    if (id != null && id.isNotEmpty) slot.id = id;
    final function = item['function'];
    if (function is! Map) return;
    final fn = _asMap(function);
    final name = fn['name'] as String?;
    if (name != null && name.isNotEmpty) slot.name = name;
    final args = fn['arguments'];
    if (args is String) {
      slot.argumentsJson += args;
    } else if (args is Map) {
      slot.argumentsJson = jsonEncode(_asMap(args));
    }
  }

  static int _toolCallIndex(Object? indexRaw, List<_StreamingToolCall> pending, Map<String, Object?> item) {
    if (indexRaw is int) return indexRaw;
    if (indexRaw is num) return indexRaw.toInt();
    if (indexRaw is String) {
      final parsed = int.tryParse(indexRaw.trim());
      if (parsed != null) return parsed;
    }
    if (pending.isEmpty) return 0;
    final id = item['id'] as String?;
    final function = item['function'];
    final name = function is Map ? function['name'] as String? : null;
    final last = pending.last;
    final newId = id != null && id.isNotEmpty && id != last.id;
    final newName = name != null && name.isNotEmpty && last.name.isNotEmpty && name != last.name;
    if (newId || newName) return pending.length;
    return pending.length - 1;
  }

  Future<List<Map<String, Object?>>> _imageParts(LlmMessage message) async {
    if (!vision || message.images.isEmpty) return const [];
    final read = readImage;
    final parts = <Map<String, Object?>>[];
    for (final image in message.images) {
      final bytes = image.hasBytes ? image.bytes : (read == null ? null : await read(image.id));
      if (bytes == null || bytes.isEmpty) continue;
      parts.add({
        'type': 'image_url',
        'image_url': {'url': 'data:${image.mime};base64,${base64Encode(bytes)}'},
      });
    }
    return parts;
  }

  Future<Map<String, Object?>> _encodeMessage(LlmMessage message) async {
    final encoded = <String, Object?>{'role': message.role.name};
    if (message.role == LlmRole.tool) {
      encoded['tool_call_id'] = message.toolCallId;
      encoded['content'] = message.content;
      if (message.name != null) encoded['name'] = message.name;
      return encoded;
    }
    final parts = await _imageParts(message);
    if (parts.isNotEmpty) {
      encoded['content'] = [
        if (message.content.isNotEmpty) {'type': 'text', 'text': message.content},
        ...parts,
      ];
    } else if (message.content.isNotEmpty) {
      encoded['content'] = message.content;
    }
    if (message.role == LlmRole.assistant && message.reasoningContent != null && message.reasoningContent!.isNotEmpty) {
      encoded['reasoning_content'] = message.reasoningContent;
    }
    if (message.toolCalls.isNotEmpty) {
      encoded['tool_calls'] = [
        for (final call in message.toolCalls)
          {
            'id': call.id,
            'type': 'function',
            'function': {'name': call.name, 'arguments': call.arguments},
          },
      ];
    }
    return encoded;
  }

  static String _argumentsString(Object? raw) {
    if (raw is String) {
      final text = raw.trim();
      return text.isEmpty ? '{}' : text;
    }
    if (raw is Map) {
      return jsonEncode({for (final entry in raw.entries) '${entry.key}': entry.value});
    }
    return '{}';
  }

  static Map<String, Object?> _asMap(Map<dynamic, dynamic> raw) => {
    for (final entry in raw.entries) '${entry.key}': entry.value,
  };

  static LlmUsage? _usageOf(Map<String, Object?> event) {
    final raw = event['usage'];
    if (raw is! Map) return null;
    final map = _asMap(raw);
    int read(String key) {
      final value = map[key];
      if (value is int) return value;
      if (value is num) return value.toInt();
      return 0;
    }

    final prompt = read('prompt_tokens');
    final completion = read('completion_tokens');
    final total = read('total_tokens');
    if (prompt == 0 && completion == 0 && total == 0) return null;
    return LlmUsage(
      promptTokens: prompt,
      completionTokens: completion,
      totalTokens: total == 0 ? prompt + completion : total,
    );
  }

  static Iterable<String> _reasoningPieces(Map<String, Object?> piece) sync* {
    for (final key in const ['reasoning_content', 'reasoning', 'thinking']) {
      final value = piece[key];
      if (value is String && value.isNotEmpty) yield value;
    }
    final content = piece['content'];
    if (content is! List) return;
    for (final part in content) {
      if (part is! Map) continue;
      final map = _asMap(part);
      final type = '${map['type'] ?? ''}';
      if (type != 'thinking' && type != 'reasoning') continue;
      final text = map['text'] ?? map['thinking'] ?? map['reasoning'];
      if (text is String && text.isNotEmpty) yield text;
    }
  }

  static Iterable<String> _textPieces(Map<String, Object?> piece) sync* {
    final content = piece['content'];
    if (content is String && content.isNotEmpty) {
      yield content;
      return;
    }
    if (content is! List) return;
    for (final part in content) {
      if (part is! Map) continue;
      final map = _asMap(part);
      final type = '${map['type'] ?? 'text'}';
      if (type != 'text' && type != 'output_text') continue;
      final text = map['text'];
      if (text is String && text.isNotEmpty) yield text;
    }
  }

  static String _brief(String body) {
    final trimmed = body.trim();
    if (trimmed.length <= 240) return trimmed;
    return '${trimmed.substring(0, 240)}…';
  }

  @override
  void dispose() {
    if (_ownsClient) _client.close();
  }
}

class _StreamingToolCall {
  String id = '';
  String name = '';
  String argumentsJson = '';
}
