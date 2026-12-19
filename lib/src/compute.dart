import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

Future<T> isolateRun<T>(FutureOr<T> Function() task) {
  if (kDebugMode) {
    return Future.value(task());
  }
  return Isolate.run(task);
}
