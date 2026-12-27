# Reactive Storage

`src/storage.dart` implements a small typed key-value storage layer on top of
Hive. It provides:

- `StorageTransform` for converting decoded JSON data into typed values.
- `StorageMixin` / `StorageMixinHive` / `StorageMixinEnumBox` for accessing a
  Hive box through an `Enum`.
- `StorageEnum` for declaring typed storage entries on an `Enum`.
- `StorageValue` for lazy loading, reactive changes and persistence.

The design goal is that application code declares storage fields as enum values
and never calls `Hive.box(...)` directly.

## Layers

```text
StorageEnum (enum entry, key + transform + target)
    |
    +-- StorageValue (cached typed value, reactive, persists on set)
            |
            +-- StorageMixin (_read / _saveData, JSON codec)
                    |
                    +-- StorageMixinHive / StorageMixinEnumBox (Hive box)
```

## `StorageMixin`

`StorageMixin` defines the low-level storage contract:

```dart
mixin StorageMixin {
  dynamic get(Object key);
  Future<void> delete(Object key);
  Future<void> put(Object key, dynamic data);
}
```

It also provides the internal read/write helpers used by `StorageEnum`:

- `_read<T>(key, transform)`
  - Reads the raw value from the box.
  - Returns `null` when the key is missing.
  - For normal transforms, runs `jsonDecode` on the stored JSON string, then
    passes the decoded value to `transform.fn`. For binary transforms
    (`StorageTransform.bytes()`), passes the stored raw value straight to
    `transform.fn`.
  - Exceptions are caught and logged with `Log.w`; `null` is returned.
- `_saveData<T>(key, data, [transform])`
  - When `data == null`, deletes the key instead of storing `null`.
  - For normal transforms, calls `jsonEncode(data)` and writes the resulting
    string through `put`. For binary transforms, writes `data` directly.
  - Exceptions are caught and logged with `Log.e`.

Consequences:

- Normal stored values are JSON strings in Hive; binary entries store raw bytes.
- A normal value type must be JSON-encodable. Maps, lists, primitives and
  classes with a `toJson()` method work. A top-level complex object uses
  `StorageTransform.new(Object.fromJson)`, while `StorageTransform.map` is for a
  value that is itself a `Map`. Raw `Uint8List` requires
  `StorageTransform.bytes()`.
- For a normal transform, `transform.fn` receives the result of `jsonDecode`,
  not the raw JSON string. For an object model, use `fromJson` as the transform
  function.
- The transform is only applied on read. On write, `jsonEncode` is called on the
  typed value directly, which is why the model must provide `toJson()`.

### Hive-backed mixins

`StorageMixinEnumBox` provides `box` by opening `Hive.box(name)` where `name` is
the enum entry name:

```dart
enum Hives with StorageMixin, StorageMixinEnumBox, StorageMixinHive {
  global,
  users;
}
```

`StorageMixinHive` implements `get`, `put` and `delete` and converts keys to
strings:

| Key type | Hive key |
| --- | --- |
| `String` | used as-is |
| `Enum` | `key.name` |
| anything else | `key.toString()` |

The Hive boxes must be opened before any `StorageEnum` is read. In `my_tg`,
`Hives.init()` initializes Hive, opens both boxes and also prepares the session
encryption key.

## `StorageTransform`

`StorageTransform` pairs a decoder function with a fallback value. The generic
type `D` of a `StorageEnum` entry is usually a plain value or a typed model:

- A plain value (string, number, list, map) uses `.base(...)` or `.list(...)`.
- A complex object uses `.new(Object.fromJson)` — the stored JSON is decoded
  into a `Map`, then `fromJson` returns the typed object. On save, `toJson()` is
  called by `jsonEncode`.
- `.map(fn, ...)` is for entries whose stored value **is a `Map`** and whose
  map values need decoding; it is not for a top-level object.

```dart
final class StorageTransform {
  final Function fn;
  final dynamic defaultValue;
  final bool binary;

  const new(this.fn, [this.defaultValue]);
  const new base([this.defaultValue]) : fn = _base;
  const new bytes([Uint8List? fallback]);

  static StorageTransform list<E>([List<E>? defaultValue]);
  static List<E> Function(List list) listDy<E>(Function fn);
  static StorageTransform map<K, E>(Function fn, [Map<K, E>? defaultValue]);
}
```

| Factory | Purpose |
| --- | --- |
| `.new(fn, [defaultValue])` | Custom decoder; for complex objects pass `Object.fromJson` |
| `.base([defaultValue])` | Identity transform for primitives, lists or maps |
| `.bytes([fallback])` | Raw binary transform for `Uint8List`; skips JSON encoding/decoding |
| `.list<E>([defaultValue])` | Casts a decoded list to `List<E>` |
| `.listDy<E>(fn)` | Maps each list element through `fn` |
| `.map<K, E>(fn, [defaultValue])` | For a `Map` value: decodes every map value through `fn` |

When the key does not exist or decoding fails, `StorageEnum` returns
`transform.defaultValue`. If no default is supplied, that value is `null`.

Examples:

```dart
// Primitive
StorageTransform.base('');

// Complex object: D is Session?, stored JSON is decoded into Session
StorageTransform.new(Session.fromJson);

// Map entry whose values are typed objects: D is Map<String, Session>
StorageTransform.map<String, Session>(Session.fromJson);

// Raw bytes stored directly in Hive
StorageTransform.bytes();

// List of strings with an empty default
StorageTransform.list<String>(<String>[]);
```

## `StorageEnum`

`StorageEnum<D>` is a mixin for an `Enum` that declares typed storage entries:

```dart
mixin StorageEnum<D> on Enum {
  StorageMixin get target;
  Object keyArg(Object? arg) => this;
  StorageTransform get transform;

  D get value;
  set value(D v);

  StorageValue<D> get val;
  StorageValue<D> valArg(Object? arg);

  D watch(BuildContext context, {Object? arg});
  D read({Object? arg});
  void setValue(D value, {Object? arg});
  void refresh({Object? arg});
}
```

Required implementations:

- `target`: which `StorageMixin` (usually `Hives.global` or `Hives.users`)
  stores the entry.
- `transform`: how to decode the stored value and what the default is.
- `keyArg(arg)`: optional; computes the Hive key. The default is the enum value
  itself, which `StorageMixinHive` turns into `enumValue.name`. Override it for
  readable keys or dynamic arguments.

### Fixed key vs. argument key

A storage entry is either a single value or a family of values selected by an
argument:

```dart
enum Global<T> with StorageEnum<T> {
  locale<String?>(),
  appearance<Map<String, dynamic>?>(),
  // ...

  @override
  StorageMixin get target => Hives.global;

  @override
  Object keyArg(Object? arg) {
    return switch (this) {
      .locale => 'locale',
      .appearance => 'appearance',
    };
  }
}
```

For a parameterized entry, include the argument in the key:

```dart
enum GlobalUser<T, A> with StorageEnum<T> {
  updateState<UpdateState?, int>();

  @override
  StorageMixin get target => Hives.users;

  @override
  Object keyArg(Object? arg) => 'update_state_$arg';
}
```

Then:

```dart
final state = GlobalUser.updateState.valArg(clientId).value;
GlobalUser.updateState.setValue(nextState, arg: clientId);
```

Arguments must be stable and should not collide after string conversion. Passing
`null` selects the unparameterized entry.

### API summary

| API | Behaviour |
| --- | --- |
| `item.value` / `item.value = v` | Read/write the default (`arg == null`) `StorageValue` |
| `item.val` | `StorageValue<D>` for `arg == null` |
| `item.valArg(arg)` | `StorageValue<D>` for the given argument |
| `item.watch(context, {arg})` | Returns the value and subscribes the widget to changes |
| `item.read({arg})` | Returns the current cached value |
| `item.setValue(value, {arg})` | Assigns `StorageValue.value` for the given argument |
| `item.refresh({arg})` | Calls `reset()` on the cached `StorageValue`, if one exists |
| `item.keyArg(arg)` | Builds the key; `StorageMixinHive` converts it to a string |
| `item.transform` | `StorageTransform` used on read and default fallback |

Notes:

- `.value` reads the cached value from `StorageValue`; it does not re-read Hive
  on every access.
- In widget builds, `flutter_nop` auto-holds `.value` reads, so plain reads in
  `build` subscribe to changes. Outside a build there is no subscription unless
  `watch(context)` is used. Inside a build `read()` also uses `.value`, so it is
  not a guaranteed non-subscribing operation.
- `item.refresh()` is intended to reload a cached value from Hive; see
  [Known limitations](#known-limitations) for the current `reset()` behaviour.

## `StorageValue`

`StorageValue<D>` is the reactive node behind every enum entry and argument.

### Identity and caching

`StorageEnum._valueOf(arg)` caches `StorageValue` instances in a static map keyed
by `(enumEntry, arg)` using `WeakReference`. Therefore:

- Repeated `.val` / `.valArg(arg)` calls return the same live instance while
  something strongly references it.
- If no one holds the instance, it can be garbage-collected; the next access
  creates a new instance that reads from Hive again.
- Manual `dispose()` removes the cache entry when it still points to this
  instance and disposes its `Ref`.

### Lazy load

The first read of `_value` calls `storageItem._getValue(arg)`, which reads from
Hive, decodes via `transform`, and falls back to `transform.defaultValue`.
Subsequent reads return the cached value.

### Writes and notifications

`StorageValue.value = next`:

1. Compares `next` with the value currently stored in Hive (`_read`).
2. If equal, returns without notifying or saving.
3. Otherwise updates the in-memory value and calls `notify()` to invalidate
   dependents (widgets or refs watching the value).
4. A `Ref(onChanged: _onChanged)` schedules persistence:
   `storageItem._saveValue(arg, _value)`.
5. The pending write future is available through `value.future`.

Writing `null` deletes the Hive key; the next read returns the transform's
default value.

Writes are fire-and-forget from the setter's perspective. Await
`StorageValue.future` when ordering is important, for example before closing
the app or in a test.

### Reading and watching

| API | Meaning |
| --- | --- |
| `value` (getter) | Returns `readValue()` and auto-subscribes when read inside a widget build |
| `value = v` (setter) | Updates, notifies and persists as described above |
| `readValue()` | Returns the cached value without registering a dependency |
| `watchRef(ref)` / `watch(context)` | Reads the value and records a dependency |
| `read({arg})` / `watch(context, {arg})` | Enum-level shortcuts |
| `reset()` | Intended to reload from Hive |
| `dispose()` | Removes the weak cache entry and disposes the ref |

Because `StorageValue` extends `ChangeNotifierRefBase` and
`ValueListenableRefMixin`, its notifications flow through the `flutter_nop`
ref/scope system rather than through a separate listener list.

### Example

```dart
enum Hives with StorageMixin, StorageMixinEnumBox, StorageMixinHive {
  global,
}

enum Prefs<T> with StorageEnum<T> {
  themeMode<String>();

  @override
  StorageMixin get target => Hives.global;

  @override
  Object keyArg(Object? arg) => 'theme_mode';

  @override
  StorageTransform get transform =>
      const StorageTransform.base('system');
}

// In build: reads and subscribes.
final mode = Prefs.themeMode.watch(context);

// In a callback: update and persist.
Prefs.themeMode.value = 'dark';

// With an argument.
final userTheme = Prefs.themeMode.valArg(userId);
userTheme.value = 'light';
await userTheme.future;
```

## Known Limitations

- **Binary values require `.bytes()`.** `_read` and `_saveData` use JSON for
  normal transforms. `StorageTransform.bytes()` marks the transform as binary
  and passes `Uint8List` directly to/from Hive without JSON or base64.
- **Errors are swallowed.** Corrupt JSON or a failed Hive write is logged and
  treated as missing data; callers cannot observe the failure unless they check
  `Log`.
- **`reset()` / `refresh()` does not reload a changed value.**
  `reset()` is implemented as `value = _read`. The setter immediately returns
  when the new value equals `_read`, which is true by construction, so the
  cached `_value` is not replaced. External changes made directly to the box or
  to another instance are therefore not picked up by `refresh()`; use
  `StorageValue` writes or create a new instance (for example after it is
  collected or disposed) to re-read.
- **Setter equality is checked against storage.** The early-return compares the
  incoming value to the value read from Hive, not to the previously cached
  in-memory value.
- **Hive lifecycle is external.** `StorageMixinEnumBox.box` calls
  `Hive.box(name)`, which requires `Hive.init` and `Hive.openBox` to have
  completed. Initialize storage (for example `Hives.init`) before reading any
  `StorageEnum` entry.
- **Values are cached per instance.** Reading a value does not hit Hive after
  the first read. Mutating a stored map/list in place without assigning a new
  value through `StorageValue.value` will neither notify dependents nor persist.