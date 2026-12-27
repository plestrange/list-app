import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/household_repository.dart';
import 'package:lists/data/shopping_models.dart';
import 'package:lists/shopping/store_filter.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

Store _store(String id, double position) =>
    Store(id: id, name: id, position: position, createdAt: null);

ShoppingEntry _entry(List<String> storeIds, {bool checked = false}) =>
    ShoppingEntry(
      id: 'e',
      name: 'e',
      aisleId: '',
      note: '',
      checked: checked,
      checkedAt: null,
      position: 0,
      addedBy: '',
      checkedBy: '',
      createdAt: null,
      storeIds: storeIds,
    );

RememberedItem _item(List<String> storeIds) => RememberedItem(
  key: 'k',
  name: 'k',
  aisleId: null,
  lastUsed: null,
  storeIds: storeIds,
);

class _Unreadable extends MemoryFilterStore {
  @override
  Future<String?> read(String listId) async => throw Exception('no disk');
}

void main() {
  final stores = [_store('s1', 1), _store('s2', 2)];
  List<String> ids(List<Store> stores) => [for (final s in stores) s.id];

  group('showsAt', () {
    for (final (filter, tags, shows) in <(String?, List<String>, bool)>[
      (null, ['s2'], true),
      ('s1', [], true),
      ('s1', ['s1', 's2'], true),
      ('s1', ['s2'], false),
      ('s1', ['gone'], true),
      ('s1', ['gone', 's2'], false),
    ]) {
      test('filter $filter, tags $tags: $shows', () {
        expect(showsAt(filter, tags, stores), shows);
      });
    }
  });

  test(
    "taggedStores leaves out deleted stores and keeps the stores' order",
    () {
      expect(ids(taggedStores(['s2', 'gone', 's1'], stores)), ['s1', 's2']);
    },
  );

  test("storesUsed counts checked entries and remembered items, and keeps the "
      "stores' order", () {
    expect(
      ids(
        storesUsed(
          stores,
          [
            _entry(['s2'], checked: true),
          ],
          [
            _item(['gone', 's1']),
          ],
        ),
      ),
      ['s1', 's2'],
    );
    expect(storesUsed(stores, [_entry([])], [_item([])]), isEmpty);
  });

  test('each list remembers its own store, per person', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final mine = PrefsFilterStore('u1');
    await mine.write('a', 's1');
    expect(await mine.read('a'), 's1');
    expect(await SharedPreferencesAsync().getString('list.store.u1.a'), 's1');
    expect(await mine.read('b'), isNull);
    expect(await PrefsFilterStore('u2').read('a'), isNull);
    await mine.write('a', null);
    expect(await mine.read('a'), isNull);
  });

  ProviderContainer containerWith(FilterStore store) {
    final c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [filterStoreProvider.overrideWithValue(store)],
    );
    addTearDown(c.dispose);
    c.listen(storeFilterProvider('a'), (_, _) {});
    return c;
  }

  test('pick changes the filter at once and stores it', () async {
    final store = MemoryFilterStore({'a': 's1'});
    final c = containerWith(store);
    expect(await c.read(storeFilterProvider('a').future), 's1');
    c.read(storeFilterProvider('a').notifier).pick('s2');
    expect(c.read(storeFilterProvider('a')).value, 's2');
    await pumpEventQueue();
    expect(await store.read('a'), 's2');
    c.read(storeFilterProvider('a').notifier).pick(null);
    await pumpEventQueue();
    expect(await store.read('a'), isNull);
  });

  test("a filter that can't be read means All", () async {
    final c = containerWith(_Unreadable());
    await pumpEventQueue();
    expect(c.read(storeFilterProvider('a')), const AsyncData<String?>(null));
  });

  test('pickedStore', () {
    const loading = AsyncLoading<List<Store>>();
    const s1 = Store(id: 's1', name: 'Costco', position: 1, createdAt: null);
    const loaded = AsyncData([
      s1,
      Store(id: 's2', name: 'Safeway', position: 2, createdAt: null),
    ]);
    final failed = AsyncError<List<Store>>(Exception(), StackTrace.empty);
    for (final (picked, stores, ready, store) in [
      (const AsyncLoading<String?>(), loaded, false, null),
      (const AsyncData<String?>(null), loading, true, null),
      (const AsyncData<String?>('s1'), loading, false, null),
      (const AsyncData<String?>('s1'), failed, true, null),
      (const AsyncData<String?>('s1'), loaded, true, s1),
      (const AsyncData<String?>('gone'), loaded, true, null),
    ]) {
      final got = pickedStore(picked, stores);
      expect(
        (got.ready, got.store?.id),
        (ready, store?.id),
        reason: '$picked $stores',
      );
    }
  });
}
