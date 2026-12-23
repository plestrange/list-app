import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_service.dart';

/// Which home sections are collapsed: folder IDs, and `unfiled` for Unfiled.
/// Kept on this device only (the phone and the browser each remember their own).
abstract class CollapsedStore {
  Future<Set<String>> read();
  Future<void> write(Set<String> ids);
}

class MemoryCollapsedStore implements CollapsedStore {
  MemoryCollapsedStore([Set<String> initial = const {}]) : _ids = {...initial};

  Set<String> _ids;

  @override
  Future<Set<String>> read() async => {..._ids};

  @override
  Future<void> write(Set<String> ids) async => _ids = {...ids};
}

/// Stored under `home.collapsed.<uid>`.
class PrefsCollapsedStore implements CollapsedStore {
  PrefsCollapsedStore(String uid, [SharedPreferencesAsync? prefs])
    : _key = 'home.collapsed.$uid',
      _prefs = prefs ?? SharedPreferencesAsync();

  final String _key;
  final SharedPreferencesAsync _prefs;

  @override
  Future<Set<String>> read() async =>
      ((await _prefs.getStringList(_key)) ?? const <String>[]).toSet();

  @override
  Future<void> write(Set<String> ids) =>
      _prefs.setStringList(_key, ids.toList()..sort());
}

/// The signed-in person's store. Overridden in tests with an in-memory one.
final collapsedStoreProvider = Provider<CollapsedStore>((ref) {
  final uid =
      ref.watch(currentUserProvider.select((u) => u.value?.uid)) ??
      ref.read(authServiceProvider).current?.uid ??
      '';
  return PrefsCollapsedStore(uid);
});

class CollapsedSections extends AsyncNotifier<Set<String>> {
  @override
  Future<Set<String>> build() => ref.watch(collapsedStoreProvider).read();

  /// Collapses an expanded section or expands a collapsed one, at once on
  /// screen, then stores it.
  Future<void> toggle(String id) async {
    // Tapped before the stored set has loaded: start from it, not from
    // nothing, or the write would wipe the other collapsed sections.
    final now = {...(state.isLoading ? await future : state.value ?? {})};
    if (!now.remove(id)) now.add(id);
    state = AsyncData(now);
    await ref.read(collapsedStoreProvider).write(now);
  }
}

final collapsedSectionsProvider =
    AsyncNotifierProvider<CollapsedSections, Set<String>>(
      CollapsedSections.new,
    );
