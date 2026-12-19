import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_nop/flutter_nop.dart';
import 'package:nop/nop.dart';

import 'data_status.dart';

abstract class NopLifecycleNet extends ProviderBase {
  new();

  final cancelToken = CancelToken();

  @override
  void onDispose() {
    if (!cancelToken.isCancelled) {
      cancelToken.cancel();
    }
    super.onDispose();
  }
}

final class RetryNetTask {
  RetryNetTask({
    required this.owner,
    this.state,
    required this.run,
    required this.onCancel,
  }) {
    state?.scope.keyVal.watchRef(ref);
  }
  late final Ref ref = Ref(onChanged: _listenScope);
  final RetryInterceptor owner;
  final Future<void> Function(RetryNetTask task) run;
  final void Function(RetryNetTask task) onCancel;
  final DataStatusMixinZone? state;

  Future? _retrySingle;

  void _listenScope() {
    if (_closed) return;
    if (state case (:var scope, :var key)) {
      if (!scope.isCurrent(key.value)) {
        onCancel(this);
      }
    }
  }

  Future<void> retry() async {
    if (_retrySingle case var s?) {
      await s;
    }
    if (_closed) return;
    if (_retrySingle != null) return _retrySingle;

    _retrySingle = wrapScope(() async {
      final s = run(this);

      if (state case var state?) {
        s.catchError((e, s) {
          if (_closed) return;
          state.scope.failure(e, s);
        });
      }
      s.whenComplete(() => _retrySingle = null);
      return s;
    });
  }

  Future<void> wrapScope(Future<void> Function() fn) {
    if (state case var state?) {
      return state.scope.load(fn);
    }
    return fn();
  }

  var _closed = false;
  void dispose() {
    _closed = true;
    owner.remove(this);
    ref.dispose();
  }
}

class RetryInterceptor extends Interceptor {
  RetryInterceptor({
    required this._retryClient,
    this.retryCount = 10,
    this.retryInterval = const .new(seconds: 15),
  }) {
    _sub = Connectivity().onConnectivityChanged.listen(_listenConnection);
  }

  @visibleForTesting
  RetryInterceptor.test({
    required this._retryClient,
    this.retryCount = 10,
    this.retryInterval = const .new(seconds: 15),
  });

  final Dio _retryClient;
  final int retryCount;
  final Duration retryInterval;

  Interceptors get interceptors => _retryClient.interceptors;

  StreamSubscription? _sub;

  final _tasks = <RetryNetTask>[];

  @visibleForTesting
  List<RetryNetTask> get tasks => _tasks;

  void remove(RetryNetTask task) {
    _tasks.remove(task);
  }

  void _listenConnection(List<ConnectivityResult> event) {
    if (_tasks.isNotEmpty) {
      if (event.hasConnectivity) {
        _retryStart();
      }
    }
  }

  void _retryStart() {
    final tasks = List.of(_tasks);
    for (var task in tasks) {
      task.retry();
    }
  }

  var _closed = false;
  void dispose() {
    if (_closed) return;

    _closed = true;
    _sub?.cancel();
    _sub = null;
    final tasks = List.of(_tasks);
    _tasks.clear();
    for (var task in tasks) {
      task.dispose();
    }
    _retryClient.close();
  }

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    var done = false;
    final state = DataStatusMixin.getCurrentState();

    try {
      final res = await _retryClient.fetch(options);
      done = true;
      handler.resolve(res);
      return;
    } catch (e, s) {
      if (!done) state?.scope.failure(e, s);
    }

    if (done || _closed) return;

    void complete(Response v, RetryNetTask task) {
      if (done) return;
      done = true;

      if (options.cancelToken?.cancelError case var e?) {
        task.dispose();
        handler.reject(e);
        return;
      }
      task.dispose();
      handler.resolve(v);
    }

    void completeError(RetryNetTask task, [Object? error]) {
      if (done) return;
      done = true;
      if (options.cancelToken?.cancelError case var e?) {
        task.dispose();
        handler.reject(e);
        return;
      }

      final err = DioException.requestCancelled(
        requestOptions: options,
        reason: error ?? 'cancel',
        stackTrace: StackTrace.current,
      );

      task.dispose();
      handler.reject(err);
    }

    final task = RetryNetTask(
      owner: this,
      state: state,
      run: (task) async {
        if (options.cancelToken case var c? when c.isCancelled) {
          completeError(task);
          return;
        }

        final res = await _retryClient.fetch(options);
        complete(res, task);
      },
      onCancel: (task) {
        if (options.cancelToken case var c? when c.isCancelled) {
          completeError(task);
          return;
        }
        completeError(task, 'cancel');
      },
    );

    _tasks.add(task);

    var count = retryCount;
    if (count > 0) {
      await Future<void>.delayed(retryInterval);
    }

    while (count > 0 && _tasks.contains(task)) {
      if (_closed) break;
      count -= 1;
      try {
        await task.retry();
        return;
      } catch (e) {
        Log.w('retry: ${options.uri.toString()}');
        if (count > 0) {
          await Future<void>.delayed(retryInterval);
        }
      }
    }
  }
}
