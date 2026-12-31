import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nop_kit/nop_kit.dart';

void main() {
  test('retries a failed request and resolves the original response', () async {
    var failed = false;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (!failed) {
        failed = true;
        request.response.statusCode = 500;
      } else {
        request.response.write('ok');
      }
      await request.response.close();
    });

    final retry = RetryInterceptor.test(
      retryClient: Dio(),
      retryInterval: const Duration(milliseconds: 20),
    );
    final dio = Dio()..interceptors.add(retry);
    final status = DataStatusScope<Object?, dynamic>.idle();

    try {
      final res = await status.load(() async {
        final res = await dio.get<String>('http://127.0.0.1:${server.port}/');
        status.success(res.data);
        return res;
      });

      expect(res.data, 'ok');
      expect(status.scope, isA<DataSuccess<Object?, dynamic>>());
      expect(status.scope.data, 'ok');
    } finally {
      retry.dispose();
      await server.close(force: true);
    }
  });
}
