import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_service.dart';
import '../data/household_repository.dart';
import '../data/shopping_models.dart';

/// The [tags] whose stores exist, in the stores' order. The rest are ignored: their
/// stores were deleted, or this phone hasn't heard of them yet.
List<Store> taggedStores(List<String> tags, List<Store> stores) => [
  for (final s in stores)
    if (tags.contains(s.id)) s,
];

/// Whether an item with [tags] shows when the list is filtered to [storeId] (null =
/// All): when it's tagged with that store, or with none that exists.
bool showsAt(String? storeId, List<String> tags, List<Store> stores) {
  if (storeId == null) return true;
  final tagged = taggedStores(tags, stores);
  return tagged.isEmpty || tagged.any((s) => s.id == storeId);
}

/// The stores that get a chip on a list: those tagged on anything ever added to it
/// (owner, 2026-12-25), in the stores' order.
List<Store> storesUsed(
  List<Store> stores,
  List<ShoppingEntry> entries,
  List<RememberedItem> remembered,
) => taggedStores([
  for (final e in entries) ...e.storeIds,
  for (final r in remembered) ...r.storeIds,
], stores);

/// The store [picked] names; null for All, or for one that is gone. Not ready while
/// the pick loads, nor while a store is picked and the [stores] have neither loaded
/// nor failed: with none cached, a poor signal can keep them for seconds, and what is
/// done meanwhile would miss the store. With none picked nothing waits for them.
({bool ready, Store? store}) pickedStore(
  AsyncValue<String?> picked,
  AsyncValue<List<Store>> stores,
) {
  final id = picked.value;
  Store? store;
  for (final s in stores.value ?? const <Store>[]) {
    if (s.id == id) store = s;
  }
  return (
    ready:
        picked.hasValue && (id == null || stores.hasValue || stores.hasError),
    store: store,
  );
}

/// The store each list is filtered to. Kept on this device only.
abstract class FilterStore {
  Future<String?> read(String listId);

  /// Null [storeId] means All.
  Future<void> write(String listId, String? storeId);
}

class MemoryFilterStore implements FilterStore {
  MemoryFilterStore([Map<String, String> initial = const {}])
    : _ids = {...initial};

  final Map<String, String> _ids;

  @override
  Future<String?> read(String listId) async => _ids[listId];

  @override
  Future<void> write(String listId, String? storeId) async =>
      storeId == null ? _ids.remove(listId) : _ids[listId] = storeId;
}

/// Stored under `list.store.<uid>.<listId>`.
class PrefsFilterStore implements FilterStore {
  PrefsFilterStore(this._uid, [SharedPreferencesAsync? prefs])
    : _prefs = prefs ?? SharedPreferencesAsync();

  final String _uid;
  final SharedPreferencesAsync _prefs;

  String _key(String listId) => 'list.store.$_uid.$listId';

  @override
  Future<String?> read(String listId) => _prefs.getString(_key(listId));

  @override
  Future<void> write(String listId, String? storeId) => storeId == null
      ? _prefs.remove(_key(listId))
      : _prefs.setString(_key(listId), storeId);
}

/// The signed-in person's. Overridden in tests with an in-memory one.
final filterStoreProvider = Provider<FilterStore>((ref) {
  final uid =
      ref.watch(currentUserProvider.select((u) => u.value?.uid)) ??
      ref.read(authServiceProvider).current?.uid ??
      '';
  return PrefsFilterStore(uid);
});

class StoreFilter extends AsyncNotifier<String?> {
  StoreFilter(this.listId);

  final String listId;

  @override
  Future<String?> build() async {
    try {
      return await ref.watch(filterStoreProvider).read(listId);
    } on Object catch (e) {
      debugPrint('Could not read the store filter: $e');
      return null;
    }
  }

  /// Filters the list to [storeId] (null = All), at once on screen, then stores it.
  void pick(String? storeId) {
    state = AsyncData(storeId);
    unawaited(
      ref
          .read(filterStoreProvider)
          .write(listId, storeId)
          .catchError(
            (Object e) => debugPrint('Could not store the store filter: $e'),
          ),
    );
  }
}

/// The ID of the store picked on a list, as stored: that store may be gone, which
/// shows as All until it is back. Null = All.
final storeFilterProvider = AsyncNotifierProvider.autoDispose
    .family<StoreFilter, String?, String>(StoreFilter.new);
