import 'package:freezed_annotation/freezed_annotation.dart';

part 'connections.freezed.dart';

/// Shared connection primitives used by sessions and runtime resources.
/// Identifier of one live database connection managed by the app.
@freezed
abstract class ConnId with _$ConnId {
  const factory ConnId({
    required int value,
  }) = _ConnId;
}

enum SQLConnectState {
  disconnected,
  connecting,
  connected,
  executing,
  unHealth,
  failed;

  static bool isConnected(SQLConnectState? state) {
    return state != null && (state == connected || state == executing);
  }

  static bool isDisconnected(SQLConnectState? state) {
    return state == null || state == disconnected || state == failed;
  }

  static bool isIdle(SQLConnectState? state) {
    return state != null && state == connected;
  }

  static bool isBusy(SQLConnectState? state) {
    return state != null && (state == connecting || state == executing);
  }

  static bool isConnecting(SQLConnectState? state) {
    return state != null && state == connecting;
  }

  static bool isUnhealthy(SQLConnectState? state) {
    return state != null && state == unHealth;
  }
}
