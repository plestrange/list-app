import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/home/collapsed_sections.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

ProviderContainer _container(CollapsedStore store) => ProviderContainer(
  overrides: [collapsedStoreProvider.overrideWithValue(store)],
);

void main() {
  test('toggle collapses then expands, and writes each time', () async {
    final store = MemoryCollapsedStore();
    final c = _container(store);
    addTearDown(c.dispose);
    expect(await c.read(collapsedSectionsProvider.future), <String>{});

    await c.read(collapsedSectionsProvider.notifier).toggle('f');
    expect(c.read(collapsedSectionsProvider).value, {'f'});
    expect(await store.read(), {'f'});

    await c.read(collapsedSectionsProvider.notifier).toggle('f');
    expect(c.read(collapsedSectionsProvider).value, <String>{});
    expect(await store.read(), <String>{});
  });

  test('starts from what the store holds', () async {
    final c = _container(MemoryCollapsedStore({'unfiled'}));
    addTearDown(c.dispose);
    expect(await c.read(collapsedSectionsProvider.future), {'unfiled'});
  });

  test('PrefsCollapsedStore round-trips per uid', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    await PrefsCollapsedStore('a').write({'f', 'unfiled'});
    expect(await PrefsCollapsedStore('a').read(), {'f', 'unfiled'});
    expect(await PrefsCollapsedStore('b').read(), <String>{});
  });
}
