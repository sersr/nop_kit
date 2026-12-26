import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_nop/flutter_nop.dart';
import 'package:hive_ce/hive.dart';
import 'package:nop/utils.dart';

/// Converts a JSON-decoded value into the typed value exposed by a storage
/// entry and supplies its default when the key is missing.
///
/// Most entries hold a plain value (string, number, list, map) or a typed
/// object. Use [StorageTransform.new] with `Object.fromJson` for objects;
/// [StorageTransform.map] is for entries whose value is a JSON map and whose
/// values need decoding, not for the top-level object itself.
final class StorageTransform {
  final Function fn;
  final dynamic defaultValue;
  final bool binary;

  /// Custom decoder. For a complex object pass `Object.fromJson`:
  ///
  /// ```dart
  /// StorageTransform.new(Session.fromJson)
  /// ```
  const new(this.fn, [this.defaultValue]) : binary = false;

  /// Identity transform for primitives, lists and maps.
  const new base([this.defaultValue]) : fn = _base, binary = false;

  /// Raw binary transform for [Uint8List] values. Skips JSON encoding on save
  /// and JSON decoding on read; Hive stores the bytes directly.
  const new bytes([Uint8List? fallback])
    : fn = _bytes,
      defaultValue = fallback,
      binary = true;

  static StorageTransform list<E>([List<E>? defaultValue]) {
    return .new(_list<E>, defaultValue);
  }

  static List<E> Function(List list) listDy<E>(Function fn) =>
      (List list) => list.map((e) => fn(e) as E).toList();

  /// Decoder for a `Map<K, E>` value. [fn] is applied to each map value;
  /// use [StorageTransform.new] with `Object.fromJson` for a top-level object.
  static StorageTransform map<K, E>(Function fn, [Map<K, E>? defaultValue]) {
    return .new(
      (Map map) => map.map<K, E>((k, v) => MapEntry(k, fn(v))),
      defaultValue,
    );
  }

  static dynamic _base(dynamic v) => v;
  static Uint8List? _bytes(dynamic v) => v is Uint8List ? v : null;
  static List<E> _list<E>(List v) => v.cast();
}

mixin StorageMixinEnumBox on Enum {
  Box get box => Hive.box(name);
}

mixin StorageMixinHive on StorageMixin {
  Box get box;
  @override
  Future<void> delete(Object key) {
    return box.delete(_keyStr(key));
  }

  @override
  dynamic get(Object key) {
    return box.get(_keyStr(key));
  }

  @override
  Future<void> put(Object key, dynamic data) {
    return box.put(_keyStr(key), data);
  }

  String _keyStr(Object key) {
    return switch (key) {
      String v => v,
      Enum v => v.name,
      var v => v.toString(),
    };
  }
}

mixin StorageEnum<D> on Enum {
  StorageMixin get target;
  D get value => val.value;

  set value(D v) => val.value = v;

  void refresh({Object? arg}) {
    _cachedValue(arg)?.reset();
  }

  D watch(BuildContext context, {Object? arg}) {
    return _valueOf(arg).watch(context);
  }

  D read({Object? arg}) {
    return _valueOf(arg).value;
  }

  void setValue(D value, {Object? arg}) {
    _valueOf(arg).value = value;
  }

  StorageValue<D> get val => _valueOf(null);

  StorageValue<D> valArg(Object? arg) => _valueOf(arg);

  StorageValue<D> _valueOf(Object? arg) {
    final cached = _cachedValue(arg);
    if (cached != null) return cached;
    final value = StorageValue<D>.arg(this, arg);
    StorageValue._caches[(this, arg)] = WeakReference(value);
    return value;
  }

  StorageValue<D>? _cachedValue(Object? arg) {
    final key = (this, arg);
    final ref = StorageValue._caches[key];
    final cached = ref?.target;
    if (cached is StorageValue<D>) return cached;
    if (ref != null) StorageValue._caches.remove(key);
    return null;
  }

  D _getValue(Object? arg) {
    final t = _transform();
    return target._read<D>(keyArg(arg), t) ?? t.defaultValue;
  }

  Object keyArg(Object? arg) => this;

  Future<void> _saveValue(Object? arg, D? value) {
    return target._saveData(keyArg(arg), value, _transform());
  }

  StorageTransform _transform() => transform;

  StorageTransform get transform;
}

mixin StorageMixin {
  dynamic get(Object key);
  Future<void> delete(Object key);
  Future<void> put(Object key, dynamic data);

  static T? wrapSync<T>(T? Function() body) {
    try {
      return body();
    } catch (e) {
      Log.w(e);
    }
    return null;
  }

  T? _read<T>(Object key, StorageTransform transform) {
    return wrapSync(() {
      final data = get(key);
      if (data == null) {
        return null;
      }
      if (transform.binary) {
        return transform.fn(data) as T?;
      }

      return transform.fn(jsonDecode(data));
    });
  }

  Future<void> _saveData<T>(
    Object key,
    T? data, [
    StorageTransform? transform,
  ]) async {
    if (data == null) {
      return delete(key);
    }

    try {
      if (transform?.binary ?? false) {
        await put(key, data);
        return;
      }
      final jsonData = jsonEncode(data);
      await put(key, jsonData);
    } catch (e) {
      Log.e(e);
    }
  }
}

class StorageValue<D>
    with
        RefListenableMixin,
        CloseableMixin,
        ChangeNotifierRefBase<D>,
        ValueListenableRefMixin<D> {
  new arg(this.storageItem, this.arg) {
    watchRef(_ref);
  }

  late final Ref _ref = Ref(onChanged: _onChanged);

  final Object? arg;
  final StorageEnum<D> storageItem;

  static final _caches =
      <(StorageEnum, Object? arg), WeakReference<StorageValue>>{};
  late D _value = _read;
  D get _read => storageItem._getValue(arg);

  @override
  set value(D value) {
    if (_read == value) return;
    _value = value;
    notify();
  }

  Future<void>? _future;
  Future<void>? get future => _future;

  void _onChanged() {
    _future = storageItem._saveValue(arg, _value);
  }

  @override
  D readValue() {
    return _value;
  }

  void reset() {
    value = _read;
  }

  @override
  void dispose() {
    final key = (storageItem, arg);
    if (identical(StorageValue._caches[key]?.target, this)) {
      StorageValue._caches.remove(key);
    }
    _ref.dispose();
    super.dispose();
  }
}
