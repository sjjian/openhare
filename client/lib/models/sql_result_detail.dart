import 'package:client/models/sessions.dart';
import 'package:db_driver/db_driver.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'sql_result_detail.freezed.dart';

@freezed
abstract class SQLResultDetailModel with _$SQLResultDetailModel {
  const factory SQLResultDetailModel({
    required ResultId resultId,
    required SQLExecuteState state,
    String? queryId,
    String? query,
    Duration? executeTime,
    String? error,
    String? errorCode,
    BaseQueryResult? data,
    ConnId? connId,
    @Default(false) bool canKill, // 该连接是否支持服务端 kill query；不支持时 UI 不展示「取消」按钮。
  }) = _SQLResultDetailModel;
}
