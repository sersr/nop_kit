# State and Async Status

`nop_kit` is built on `flutter_nop`, which provides the reactive state nodes
(`.val`). Use the smallest tool that matches the job:

| Need | Use |
| --- | --- |
| A single value, flag, counter, string, list or map | `.val` (`AV<T>` / `ValueListenableRef<T>`) |
| Multiple fields that change independently inside one provider | Several `.val` nodes |
| An async request with `idle / loading / success / failure` and retained last data | `DataStatusScope<T, R>` (usually `DataStatusScopeDy<T>`) |

Do **not** create custom sealed state classes or parallel `isLoading` / `error`
/ `info` fields for an async request. `DataStatusScope` already models that
lifecycle.

> `.val` is provided by `flutter_nop`. Applications normally import both:

```dart
import 'package:flutter_nop/flutter_nop.dart';
import 'package:nop_kit/nop_kit.dart';
```

## Single Values With `.val`

Create a reactive node from any value:

```dart
final loading = false.val;                    // AV<bool>
final count = 0.val;                          // AV<int>
final name = ''.val;                          // AV<String>
final items = <String>[].val.aList;           // AList<String>
final scores = <String, int>{}.val.aMap;      // AMap<String, int>
final optional = 'x'.valN;                    // AV<String?>
```

Read and mutate it through `.value` (or the list/map methods):

```dart
loading.value = true;
count.value++;
items.add('new item');
scores['Ada'] = 1;
```

### Reading `.val` in widgets

Inside an `.ns` builder, a plain `.value` read subscribes that element:

```dart
final loading = false.val;

Widget build(BuildContext context) {
  return (() => TextButton(
        onPressed: () => loading.value = !loading.value,
        child: Text(loading.value ? 'Loading' : 'Idle'),
      )).ns;
}
```

In a normal `StatelessWidget` / `State.build`, or when the read is outside an
`.ns` builder, call `watch(context)`:

```dart
@override
Widget build(BuildContext context) {
  final isLoading = loading.watch(context);
  return Text(isLoading ? 'Loading' : 'Idle');
}
```

Inside a `ProviderBase`, read other nodes with `watchProvider(this)` (for
providers) or `watchRef(ref)` (for derived nodes). Use `read(context)` /
`.readValue()` when you only need the current value without subscribing.

### Derived values

Wrap a builder that receives its own `Ref`:

```dart
final first = 'Ada'.val;
final last = 'Lovelace'.val;

late final fullName = ((Ref ref) {
  return '${first.watchRef(ref)} ${last.watchRef(ref)}';
}).val;
```

## Async Requests With `DataStatusScope`

`DataStatusScope<T, R>` is a `ChangeNotifier` whose value is a sealed
`DataStatus<T, R>` union (`DataStatusScopeDy<T>` is `DataStatusScope<T, dynamic>`):

- `DataIdle` — request has not started.
- `DataLoading(lastData)` — request is in flight; `.data` returns `lastData`.
- `DataSuccess(data)` — request succeeded.
- `DataFailure(lastData, error)` — request failed; `.data` returns `lastData`
  and `.error` carries the failure value.

Declare one scope per async resource on a controller:

```dart
class UserController extends ProviderBase {
  final users = DataStatusScopeDy<List<User>>.idle();

  Future<void> loadUsers() {
    return users.load(() async {
      try {
        final data = await api.fetchUsers();
        users.success(data);
      } catch (error, stackTrace) {
        Log.e('loadUsers error: $error\n$stackTrace');
        users.failure('Could not load users.');
      }
    });
  }
}
```

### `load(...)`

`scope.load(task)`:

1. Calls `loading()` and keeps the previous status as `lastData`.
2. Runs `task()` in a zone carrying a key for this load.
3. If another load or status update has replaced the key before `task`
   finishes, the stale completion is ignored instead of overwriting newer state.

Inside the task, publish the result explicitly with `success(...)` or
`failure(...)` (or let it stay loading on early returns). Keep the previous
data visible by relying on `lastData`, not by clearing the list first.

### Reading `DataStatusScope` in widgets

Pattern-match on the status so loading, error and empty states are explicit.
Inside an `.ns` builder, or when the controller is already watched, read
`.scope`; outside of that use `watch(context)`:

```dart
Widget build(BuildContext context) {
  final controller = UserController.provider.watch(context);
  final status = controller.users.scope;
  return switch (status) {
    DataIdleDy() || DataLoadingDy() => const CircularProgressIndicator(),
    DataSuccessDy(data: final users) => UserList(users: users),
    DataFailureDy(:final error) => ErrorView(message: '$error'),
  };
}
```

### Updating from methods other than `load`

`success`, `failure`, `loading` and `idle` can also be called directly. They
return a cache token that can be restored with `restore(cache)` if needed:

```dart
// Keep the previous error visible while retrying.
final cache = users.loading();
// ... or clear a failed request entirely:
users.idle(null);
```

Use `.failure(message)` for user-facing failures when `R` is `String`, and use
`.success(data)` for successful payloads. If a step only needs to know that it
completed, a `DataStatusScopeDy<Object?>` with `success(null)` is sufficient.

## Choosing Between `.val` and `DataStatusScope`

- Use `.val` for plain controller/page state: selected tab, cooldown counter,
  text input state, cached local preference, a list of items.
- Use `DataStatusScope` when the UI must distinguish loading, success, failure
  and retained previous data for an asynchronous operation.
- Do not mix both for the same async action. For example, a login controller
  should not have `isSendingCode = false.val` plus `error = ''.val`; it should
  expose `codeRequest = DataStatusScopeDy<String>.idle()` and let the UI derive
  busy/error/data from its `DataStatus`.