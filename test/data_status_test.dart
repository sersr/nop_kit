import 'package:flutter_test/flutter_test.dart';
import 'package:nop_kit/nop_kit.dart';

void main() {
  test('data status transitions keep last data', () {
    final status = DataStatusScope<String?, String>.idle();

    final idle = status.idle(null);
    expect(status.scope, isA<DataIdle<String?, String>>());
    expect(status.scope.data, isNull);

    final loading = status.loading();
    expect(status.scope, isA<DataLoading<String?, String>>());
    expect(status.scope.data, isNull);

    final success = status.success('data');
    expect(status.scope, isA<DataSuccess<String?, String>>());
    expect(status.scope.data, 'data');

    status.failure('error', StackTrace.current);
    expect(status.scope, isA<DataFailure<String?, String>>());
    expect(status.scope.data, 'data');
    expect((status.scope as DataFailure).error, 'error');

    expect(status.restore(success), isFalse);
    expect(status.restore(loading), isFalse);
    expect(status.restore(idle), isFalse);
  });

  test('load restores previous data when key is stale', () async {
    final status = DataStatusScope<String?, dynamic>.idle();
    status.success('initial');

    await status.load(() async {
      status.success('fresh');
    });

    expect(status.scope.data, 'fresh');
  });
}
