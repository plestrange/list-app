import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/home/home_tab.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Answers its read only when [stored] completes.
class _GatedStore extends MemoryTabStore {
  final stored = Completer<String?>();

  @override
  Future<String?> read() => stored.future;
}

ProviderContainer _container(TabStore store) {
  final c = ProviderContainer(
    overrides: [tabStoreProvider.overrideWithValue(store)],
    retry: (_, _) => null,
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('parse: an unknown or missing tab is Everything', () {
    expect(HomeTab.parse('lists'), HomeTab.lists);
    expect(HomeTab.parse('recipes'), HomeTab.everything);
    expect(HomeTab.parse(null), HomeTab.everything);
  });

  test('starts from the stored tab, and stores the one picked', () async {
    final store = MemoryTabStore('notes');
    final c = _container(store);
    expect(await c.read(homeTabProvider.future), HomeTab.notes);
    await c.read(homeTabProvider.notifier).pick(HomeTab.lists);
    expect(c.read(homeTabProvider).value, HomeTab.lists);
    expect(await store.read(), 'lists');
  });

  test('a tab picked before the stored one has loaded wins', () async {
    final store = _GatedStore();
    final c = _container(store);
    c.listen(homeTabProvider, (_, _) {});
    unawaited(c.read(homeTabProvider.notifier).pick(HomeTab.lists));
    expect(c.read(homeTabProvider).value, HomeTab.lists);
    store.stored.complete('notes');
    await pumpEventQueue();
    expect(c.read(homeTabProvider).value, HomeTab.lists);
    expect(store.name, 'lists');
  });

  test('a failed read gives Everything', () async {
    final store = _GatedStore();
    final c = _container(store);
    final tab = c.read(homeTabProvider.future);
    store.stored.completeError(StateError('no storage'));
    expect(await tab, HomeTab.everything);
  });

  test('PrefsTabStore round-trips per uid', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    await PrefsTabStore('a').write('lists');
    expect(await PrefsTabStore('a').read(), 'lists');
    expect(await PrefsTabStore('b').read(), isNull);
  });
}
