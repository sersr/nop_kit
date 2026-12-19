import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_nop/change_notifier.dart';
import 'package:nop/nop.dart';

typedef DataStatusDy<T> = DataStatus<T, dynamic>;

typedef DataIdleDy<T> = DataIdle<T, dynamic>;
typedef DataSuccessDy<T> = DataSuccess<T, dynamic>;
typedef DataLoadingDy<T> = DataLoading<T, dynamic>;
typedef DataFailureDy<T> = DataFailure<T, dynamic>;

typedef StatusIdle<R> = DataIdle<Null, R>;
typedef StatusSuccess<R> = DataSuccess<Null, R>;
typedef StatusLoading<R> = DataLoading<Null, R>;
typedef StatusFailure<R> = DataFailure<Null, R>;

sealed class DataStatus<T, R> {
  DataStatus();

  T? get data;

  final date = DateTime.now();

  factory DataStatus.idle({T? initData}) = DataIdle;
  factory DataStatus.loading(T? lastData) = DataLoading;
  factory DataStatus.success(T data, [T? lastData]) = DataSuccess;
  factory DataStatus.failure(T? lastData, [R? error, StackTrace? stackTrace]) =
      DataFailure;

  DataLoading<T, R> loading();
  DataSuccess<T, R> success(T data);
  DataFailure<T, R> failure([R? error, StackTrace? stackTrace]);
}

class DataIdle<T, R> extends DataStatus<T, R> {
  DataIdle({this.initData});

  final T? initData;
  @override
  T? get data => initData;

  @override
  int get hashCode => Object.hash(DataIdle<T, R>, null);

  @override
  bool operator ==(Object other) {
    if (other is! DataIdle<T, R>) {
      return false;
    }
    return true;
  }

  @override
  DataFailure<T, R> failure([R? error, StackTrace? stackTrace]) {
    return DataFailure(initData, error, stackTrace);
  }

  @override
  DataLoading<T, R> loading() {
    return DataLoading(initData);
  }

  @override
  DataSuccess<T, R> success(T data) {
    return DataSuccess(data, initData);
  }
}

class DataLoading<T, R> extends DataStatus<T, R> {
  DataLoading(this.lastData);

  final T? lastData;

  @override
  T? get data => lastData;

  @override
  int get hashCode => Object.hash(lastData, null);

  @override
  bool operator ==(Object other) {
    if (other is! DataLoading<T, R>) {
      return false;
    }
    return true;
  }

  @override
  DataFailure<T, R> failure([R? error, StackTrace? stackTrace]) {
    return DataFailure(lastData, error, stackTrace);
  }

  @override
  DataLoading<T, R> loading() {
    return this;
  }

  @override
  DataSuccess<T, R> success(T data) {
    return DataSuccess(data, lastData);
  }
}

class DataSuccess<T, R> extends DataStatus<T, R> {
  DataSuccess(this.data, [this.lastData]);
  @override
  final T data;
  final T? lastData;

  @override
  int get hashCode => Object.hash(data, lastData);

  @override
  bool operator ==(Object other) {
    if (other is! DataSuccess<T, R>) {
      return false;
    }
    return data == other.data && lastData == other.lastData;
  }

  @override
  DataFailure<T, R> failure([R? error, StackTrace? stackTrace]) {
    return DataFailure(data, error, stackTrace);
  }

  @override
  DataLoading<T, R> loading() {
    return DataLoading(data);
  }

  @override
  DataSuccess<T, R> success(T data) {
    return DataSuccess(data, this.data);
  }
}

class DataFailure<T, R> extends DataStatus<T, R> {
  DataFailure(this.lastData, [this.error, this.stackTrace]);
  final R? error;
  final T? lastData;
  final StackTrace? stackTrace;

  @override
  T? get data => lastData;

  @override
  int get hashCode => Object.hash(error, lastData);

  @override
  bool operator ==(Object other) {
    if (other is! DataFailure<T, R>) {
      return false;
    }
    return error == other.error && lastData == other.lastData;
  }

  @override
  DataFailure<T, R> failure([R? error, StackTrace? stackTrace]) {
    return DataFailure(lastData, error, stackTrace);
  }

  @override
  DataLoading<T, R> loading() {
    return DataLoading(lastData);
  }

  @override
  DataSuccess<T, R> success(T data) {
    return DataSuccess(data, lastData);
  }
}

typedef DataCache<T, R> = ({DataStatus<T, R> lastData, int key});
typedef DataStatusScopeDy<T> = DataStatusScope<T, dynamic>;
typedef DataLoadingScope = DataStatusScope<Null, dynamic>;

class DataStatusScope<T, R> with ChangeNotifier, DataStatusMixin<T, R> {
  new _(this._data) {
    _init();
  }
  DataStatusScope.idle() : this._(.new(.idle()));
  DataStatusScope.loading([T? data]) : this._(.new(.loading(data)));
  DataStatusScope.success(T data, [T? lastData])
    : this._(.new(.success(data, lastData)));
  DataStatusScope.failure(T? data, [R? error, StackTrace? stackTrace])
    : this._(.new(.failure(data, error, stackTrace)));

  void _init() {
    _data.watchRef(_ref);
  }

  @override
  void dispose() {
    _ref.dispose();
    _data.dispose();
    super.dispose();
  }

  final AV<DataStatus<T, R>> _data;

  @override
  DataStatus<T, R> get scope => _data.value;

  /// The state node itself, read by the explicit model's `watch(context)` / `hold(ref)`.
  AV<DataStatus<T, R>> get raw => _data;
  DataStatus<T, R> watch(BuildContext context) => _data.watch(context);

  late final Ref _ref = Ref(onChanged: notifyListeners);

  @override
  void updateData(DataStatus<T, R> data) {
    _data.value = data;
  }
}

final class _Type<T>;

typedef DataStatusMixinZone<T> = ({
  DataStatusMixin<T, dynamic> scope,
  ValueNotifierRef<int> key,
});

mixin DataStatusMixin<T, R> {
  DataStatus<T, R> get scope;

  void updateData(DataStatus<T, R> data);

  DataCache<T, R> idle(T? data) {
    final lastData = scope;
    updateData(.idle(initData: data));
    return (lastData: lastData, key: _keyState);
  }

  final _key = 0.val;

  AV<int> get keyVal => _key;

  bool isCurrent(int? k) {
    return _key.value == k;
  }

  bool restore(DataCache<T, R> cache) {
    if (cache.key != _key.value) return false;
    updateData(cache.lastData);
    return true;
  }

  DataCache<T, R> loading() {
    final lastData = scope;
    updateData(lastData.loading());

    return (lastData: lastData, key: _keyState);
  }

  DataCache<T, R> success(T data) {
    final lastData = scope;
    updateData(lastData.success(data));

    return (lastData: lastData, key: _keyState);
  }

  int get _keyState {
    final state = getCurrentState<T>();
    final newKey = _key.value + 1;

    if (identical(state?.scope, this)) {
      state?.key.value = newKey;
    }
    _key.value = newKey;
    return newKey;
  }

  DataCache<T, R> failure([R? error, StackTrace? stackTrace]) {
    final lastData = scope;
    updateData(lastData.failure(error, stackTrace));
    return (lastData: lastData, key: _keyState);
  }

  static DataStatusScopeDy<T>? getCurrent<T>() {
    if (Zone.current[_Type<T>] case (DataStatusScopeDy<T> v, int key) value) {
      return value.$1;
    }
    return null;
  }

  static DataStatusMixinZone<T>? getCurrentState<T>() {
    if (Zone.current[_Type<T>] case DataStatusMixinZone<T> value) {
      return value;
    }
    return null;
  }

  static DataCache<T, dynamic>? succ<T>(T data) {
    return getCurrent<T>()?.success(data);
  }

  static DataCache<T, dynamic>? fail<T>(dynamic error) {
    return getCurrent<T>()?.failure(error);
  }

  Future<D> load<D>(Future<D> Function() task) {
    DataStatusMixinZone<T>? state = getCurrentState<T>();

    final cache = loading();
    if (identical(state?.scope, this)) {
      return task()..whenComplete(() {
        if (restore(cache)) {
          assert(Log.w("warning: data unchanged."));
        }
      });
    }

    state = (scope: this, key: cache.key.val);

    return runZoned(() {
      return task()..whenComplete(() {
        if (restore(cache)) {
          assert(Log.w("warning: data unchanged."));
        }
      });
    }, zoneValues: {_Type<T>: state});
  }
}

class NotifierRefAsyncScope<T, R>
    with
        RefListenableMixin,
        RefNodeMixin<Ref>,
        CloseableMixin,
        NotifierRefMixin,
        ChangeNotifierRefBase<DataStatus<T, R>>,
        DataStatusMixin<T, R> {
  new(this._builder);
  final Future<T> Function(Ref ref) _builder;

  Future<void>? _future;
  Future<void>? get future => _future;

  Future<void> _run() async {
    try {
      final res = await _builder(childRef);
      success(res);
    } catch (e, s) {
      if (e case R e) {
        failure(e, s);
      } else {
        failure();
      }
    }
  }

  var _scheduled = false;
  @override
  void handleInvalidated() {
    if (_scheduled) return;
    _scheduled = true;

    scheduleMicrotask(() {
      _scheduled = false;
      load(_run);
    });
  }

  DataStatus<T, R>? _data;
  @override
  DataStatus<T, R> get scope {
    if (_data case var d?) {
      return d;
    }
    final d = _data = .idle();
    handleInvalidated();
    return d;
  }

  @override
  void updateData(DataStatus<T, R> data) {
    if (data == _data) return;
    _data = data;
    invalidateDependents();
  }

  @override
  void refresh() {
    handleInvalidated();
  }

  @override
  DataStatus<T, R> readValue() => scope;
}
