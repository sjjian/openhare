// ignore_for_file: invalid_annotation_target

import 'dart:async';

import 'package:freezed_annotation/freezed_annotation.dart';

part 'protocol.freezed.dart';
part 'protocol.g.dart';

/// The method names the host sends into the script worker.
abstract final class WorkerMethod {
  static const String open = 'script/open';
  static const String eval = 'script/eval';
  static const String close = 'script/close';
  static const String cancel = 'script/cancel';
  static const String ping = 'worker/ping';
  static const String shutdown = 'worker/shutdown';
}

/// Standard JSON-RPC 2.0 error codes plus the ones this host adds.
abstract final class RpcErrorCode {
  static const int parseError = -32700;
  static const int invalidRequest = -32600;
  static const int methodNotFound = -32601;
  static const int invalidParams = -32602;
  static const int internalError = -32603;
  static const int cancelled = -32800;
  static const int timeout = -32801;
  static const int scriptError = -32000;
  static const int permissionDenied = -32001;
  static const int workerDead = -32002;
}

/// A host-call error with an application string code, surfaced to JS as
/// `error.code` and to Dart as [ScriptCallException].
class ScriptCallException implements Exception {
  const ScriptCallException(this.code, this.message, {this.data});

  final String code;
  final String message;
  final Object? data;

  @override
  String toString() => 'ScriptCallException($code: $message)';
}

@freezed
@JsonSerializable(explicitToJson: true)
class RpcRequest with _$RpcRequest {
  const RpcRequest({required this.method, this.params = const {}, this.id});

  const RpcRequest.notification(this.method, [this.params = const {}])
    : id = null;

  @override
  @JsonKey(fromJson: _rpcMethodFromJson)
  final String method;

  @override
  @JsonKey(
    fromJson: _rpcParamsFromJson,
    toJson: _rpcParamsToJson,
    includeIfNull: false,
  )
  final Map<String, Object?> params;

  @override
  @JsonKey(fromJson: _rpcIdFromJson, includeIfNull: false)
  final int? id;

  @JsonKey(name: 'jsonrpc', includeFromJson: false, includeToJson: true)
  String get jsonrpc => '2.0';

  @JsonKey(includeFromJson: false, includeToJson: false)
  bool get isNotification => id == null;

  factory RpcRequest.fromJson(Map<String, dynamic> json) =>
      _$RpcRequestFromJson(json);

  Map<String, Object?> toJson() => _$RpcRequestToJson(this);
}

@freezed
@JsonSerializable(explicitToJson: true)
class RpcError with _$RpcError {
  const RpcError(this.code, this.message, {this.data});

  @override
  @JsonKey(fromJson: _rpcErrorCodeFromJson)
  final int code;

  @override
  @JsonKey(fromJson: _rpcErrorMessageFromJson)
  final String message;

  @override
  @JsonKey(includeIfNull: false)
  final Object? data;

  factory RpcError.fromJson(Map<String, dynamic> json) =>
      _$RpcErrorFromJson(json);

  Map<String, Object?> toJson() => _$RpcErrorToJson(this);
}

@freezed
@JsonSerializable(explicitToJson: true, constructor: '_fromJson')
class RpcResponse with _$RpcResponse {
  const RpcResponse.success(this.id, this.result) : error = null;
  const RpcResponse.failure(this.id, RpcError this.error) : result = null;

  const RpcResponse._fromJson({required this.id, this.result, this.error});

  @override
  @JsonKey(fromJson: _rpcResponseIdFromJson)
  final int id;

  @override
  @JsonKey(includeIfNull: false)
  final Object? result;

  @override
  @JsonKey(includeIfNull: false, fromJson: _rpcResponseErrorFromJson)
  final RpcError? error;

  @JsonKey(name: 'jsonrpc', includeFromJson: false, includeToJson: true)
  String get jsonrpc => '2.0';

  @JsonKey(includeFromJson: false, includeToJson: false)
  bool get isError => error != null;

  factory RpcResponse.fromJson(Map<String, dynamic> json) =>
      _$RpcResponseFromJson(json);

  Map<String, Object?> toJson() => _$RpcResponseToJson(this);
}

String _rpcMethodFromJson(Object? raw) {
  if (raw is! String) {
    throw const RpcException(RpcErrorCode.invalidRequest, 'missing "method"');
  }
  return raw;
}

Map<String, Object?> _rpcParamsFromJson(Object? raw) {
  if (raw == null) return const {};
  if (raw is! Map || !raw.keys.every((key) => key is String)) {
    throw const RpcException(
      RpcErrorCode.invalidRequest,
      '"params" must be an object',
    );
  }
  return Map<String, Object?>.from(raw);
}

Map<String, Object?>? _rpcParamsToJson(Map<String, Object?> params) =>
    params.isEmpty ? null : params;

int? _rpcIdFromJson(Object? raw) {
  if (raw == null) return null;
  if (raw is! num) {
    throw const RpcException(
      RpcErrorCode.invalidRequest,
      '"id" must be a number',
    );
  }
  return raw.toInt();
}

int _rpcErrorCodeFromJson(Object? raw) =>
    raw is num ? raw.toInt() : RpcErrorCode.internalError;

String _rpcErrorMessageFromJson(Object? raw) =>
    raw is String ? raw : 'Unknown error';

int _rpcResponseIdFromJson(Object? raw) => raw is num ? raw.toInt() : -1;

RpcError? _rpcResponseErrorFromJson(Object? raw) {
  if (raw is! Map) return null;
  return RpcError.fromJson(Map<String, dynamic>.from(raw));
}

@freezed
abstract class ScriptHostError with _$ScriptHostError {
  @JsonSerializable(explicitToJson: true)
  const factory ScriptHostError({
    required String code,
    required String message,
    @JsonKey(includeIfNull: false) Object? data,
  }) = _ScriptHostError;

  factory ScriptHostError.fromJson(Map<String, dynamic> json) =>
      _$ScriptHostErrorFromJson(json);
}

@freezed
abstract class ScriptHostReply with _$ScriptHostReply {
  @JsonSerializable(explicitToJson: true)
  const factory ScriptHostReply({
    @JsonKey(includeIfNull: true) Object? result,
    @JsonKey(includeIfNull: false) ScriptHostError? error,
  }) = _ScriptHostReply;

  factory ScriptHostReply.fromJson(Map<String, dynamic> json) =>
      _$ScriptHostReplyFromJson(json);
}

class RpcException implements Exception {
  const RpcException(this.code, this.message, {this.data});

  final int code;
  final String message;
  final Object? data;

  RpcError toError() => RpcError(code, message, data: data);

  @override
  String toString() => 'RpcException($code: $message)';
}

typedef RpcHandler = Future<Object?> Function(RpcRequest request);

/// A bidirectional JSON-RPC endpoint over an abstract message sink.
class RpcPeer {
  RpcPeer({required this.send, required this.handle});

  final void Function(Map<String, Object?> message) send;
  final RpcHandler handle;

  int _nextId = 1;
  final Map<int, Completer<Object?>> _pending = {};
  bool _closed = false;

  bool get isClosed => _closed;
  int get pendingCount => _pending.length;

  Future<Object?> request(
    String method, {
    Map<String, Object?> params = const {},
    Duration? timeout,
  }) {
    if (_closed) {
      throw const RpcException(
        RpcErrorCode.workerDead,
        'the script worker is not running',
      );
    }
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    send(RpcRequest(method: method, params: params, id: id).toJson());
    if (timeout == null) return completer.future;
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        notify(r'$/cancelRequest', {'id': id});
        throw RpcException(
          RpcErrorCode.timeout,
          '$method did not answer within ${timeout.inMilliseconds}ms',
        );
      },
    );
  }

  void notify(String method, [Map<String, Object?> params = const {}]) {
    if (_closed) return;
    send(RpcRequest.notification(method, params).toJson());
  }

  Future<void> accept(Map<String, Object?> message) async {
    if (message.containsKey('method')) {
      await _serve(message);
      return;
    }
    final response = RpcResponse.fromJson(message);
    final completer = _pending.remove(response.id);
    if (completer == null || completer.isCompleted) return;
    if (response.isError) {
      final error = response.error!;
      completer.completeError(
        RpcException(error.code, error.message, data: error.data),
      );
    } else {
      completer.complete(response.result);
    }
  }

  Future<void> _serve(Map<String, Object?> message) async {
    final RpcRequest request;
    try {
      request = RpcRequest.fromJson(message);
    } on RpcException catch (error) {
      final id = message['id'];
      if (id is num)
        send(RpcResponse.failure(id.toInt(), error.toError()).toJson());
      return;
    }
    try {
      final result = await handle(request);
      if (!request.isNotification && !_closed) {
        send(RpcResponse.success(request.id!, result).toJson());
      }
    } on RpcException catch (error) {
      if (!request.isNotification && !_closed) {
        send(RpcResponse.failure(request.id!, error.toError()).toJson());
      }
    } catch (error, stack) {
      if (!request.isNotification && !_closed) {
        send(
          RpcResponse.failure(
            request.id!,
            RpcError(
              RpcErrorCode.internalError,
              '$error',
              data: {'stack': '$stack'},
            ),
          ).toJson(),
        );
      }
    }
  }

  void close([RpcError? reason]) {
    if (_closed) return;
    _closed = true;
    final error =
        reason ??
        const RpcError(RpcErrorCode.workerDead, 'the connection was closed');
    final pending = List.of(_pending.values);
    _pending.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(
          RpcException(error.code, error.message, data: error.data),
        );
      }
    }
  }
}
