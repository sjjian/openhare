import 'package:client/models/sessions.dart';
import 'package:client/services/sessions/session_drawer.dart';
import 'package:db_driver/db_driver.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestValue extends BaseQueryValue {
  final String? value;

  _TestValue({this.value});

  @override
  String? getString() => value;

  @override
  List<int> getBytes() => const [];
}

class _TestColumn extends BaseQueryColumn {
  @override
  String get name => 'name';

  @override
  DataType dataType() => DataType.char;
}

void main() {
  test('session drawer switches between metadata detail and SQL result detail', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    const sessionId = SessionId(value: 1);
    final provider = sessionDrawerServicesProvider(sessionId);
    final services = container.read(provider.notifier);

    expect(container.read(provider).detailMode, DrawerDetailMode.metadata);
    expect(container.read(provider).isRightPageOpen, isTrue);

    final value = _TestValue(value: 'hello');
    final column = _TestColumn();
    services.showSQLResult(result: value, column: column);
    expect(container.read(provider).detailMode, DrawerDetailMode.sqlResult);
    expect(container.read(provider).sqlResult, same(value));
    expect(container.read(provider).sqlColumn, same(column));

    services.hideRightPage();
    expect(container.read(provider).isRightPageOpen, isFalse);
    services.showSQLResult(result: value, column: column);
    expect(container.read(provider).isRightPageOpen, isTrue);

    services.showMetadataDetail();
    expect(container.read(provider).detailMode, DrawerDetailMode.metadata);
    expect(container.read(provider).sqlResult, isNull);
    expect(container.read(provider).sqlColumn, isNull);

    services.clearSqlResult();
    expect(container.read(provider).detailMode, DrawerDetailMode.metadata);
    expect(container.read(provider).sqlResult, isNull);
    expect(container.read(provider).sqlColumn, isNull);
  });
}
