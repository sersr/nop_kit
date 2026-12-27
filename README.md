# nop_kit

Reusable Flutter infrastructure built on [flutter_nop](https://github.com/sersr/flutter_nop) and [nop](https://github.com/sersr/nop).

## Modules

- **State and data status** (`src/data_status.dart`, [guide](docs/state.md)): `.val` single-value nodes from `flutter_nop`, `DataStatus<T, R>` (`idle` / `loading` / `success` / `failure`), `DataStatusScope`, `DataStatusMixin` for zone-scoped loading keys, and `NotifierRefAsyncScope`.
- **Reactive storage** (`src/storage.dart`, [guide](docs/storage.md)): `StorageEnum`, `StorageMixin`, `StorageMixinHive`, `StorageMixinEnumBox`, and `StorageValue` for JSON-backed reactive values over Hive boxes.
- **Net retry** (`src/net.dart`): `RetryInterceptor`, `RetryNetTask`, and `NopLifecycleNet` — retries failed dio requests until connectivity recovers, tied to `flutter_nop` lifecycle and data status.
- **Screen adapter** (`src/screen_adapter.dart`): `ScreenAdapterBinding`, `ScreenPixelRatio`, `ScreenPixelRatioSize`, and `MyFlutterBinding` for scaling device pixel ratio from a design size.
- **Compute** (`src/compute.dart`): `isolateRun` runs a task in an isolate in release mode and directly in debug mode.

## Install

```yaml
dependencies:
  nop_kit:
    git:
      url: https://github.com/sersr/nop_kit.git
```

```dart
import 'package:nop_kit/nop_kit.dart';
```

## Usage

### State (.val and DataStatusScope)

See [docs/state.md](docs/state.md) for the full guide: when to use `.val` for a
single value, how to read it in widgets, and how to model async
`idle / loading / success / failure` state with `DataStatusScope`.

```dart
// Single value
final enabled = false.val;
enabled.value = true;

// Async request state
final users = DataStatusScopeDy<List<User>>.idle();

Future<void> loadUsers() {
  return users.load(() async {
    final data = await api.loadUsers();
    users.success(data);
  });
}
```

### Reactive storage

```dart
enum Settings with StorageEnum<String>, StorageMixinEnumBox {
  lastProfile;

  @override
  StorageMixin get target => Hives.settings; // any StorageMixinHive implementation

  @override
  StorageTransform get transform => const StorageTransform.base('');
}

String name = Settings.lastProfile.watch(context);
Settings.lastProfile.setValue('default');
```

### Retry interceptor

```dart
final dio = Dio();
final retry = RetryInterceptor(retryClient: Dio());
dio.interceptors.add(retry);
```

### Screen adapter

```dart
void main() {
  final binding = MyFlutterBinding.ensureInitialized();
  binding.screenPixelRatio = const ScreenPixelRatioSize();
  runApp(const App());
}
```

## License

MIT
