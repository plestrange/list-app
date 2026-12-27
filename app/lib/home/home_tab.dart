import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_service.dart';
import '../data/models.dart';

/// Home's tabs. Each shows the same folders, holding only its kind of page.
enum HomeTab {
  everything('Everything'),
  notes('Notes'),
  lists('Lists');

  const HomeTab(this.label);

  final String label;

  bool shows(PageKind kind) => switch (this) {
    everything => true,
    notes => kind == PageKind.note,
    lists => kind == PageKind.shopping,
  };

  /// The tab stored as [name]; Everything when there is none, or a later build
  /// stored one this build doesn't have.
  static HomeTab parse(String? name) =>
      values.firstWhere((t) => t.name == name, orElse: () => everything);
}

/// The tab last used, by its enum name. Kept on this device only.
abstract class TabStore {
  Future<String?> read();
  Future<void> write(String name);
}

class MemoryTabStore implements TabStore {
  MemoryTabStore([this.name]);

  String? name;

  @override
  Future<String?> read() async => name;

  @override
  Future<void> write(String name) async => this.name = name;
}

/// Stored under `home.tab.<uid>`.
class PrefsTabStore implements TabStore {
  PrefsTabStore(String uid, [SharedPreferencesAsync? prefs])
    : _key = 'home.tab.$uid',
      _prefs = prefs ?? SharedPreferencesAsync();

  final String _key;
  final SharedPreferencesAsync _prefs;

  @override
  Future<String?> read() => _prefs.getString(_key);

  @override
  Future<void> write(String name) => _prefs.setString(_key, name);
}

/// The signed-in person's store. Overridden in tests with an in-memory one.
final tabStoreProvider = Provider<TabStore>((ref) {
  final uid =
      ref.watch(currentUserProvider.select((u) => u.value?.uid)) ??
      ref.read(authServiceProvider).current?.uid ??
      '';
  return PrefsTabStore(uid);
});

class HomeTabNotifier extends AsyncNotifier<HomeTab> {
  /// Picked here, which wins over a stored tab that is still being read.
  HomeTab? _picked;

  @override
  Future<HomeTab> build() async {
    _picked = null;
    final store = ref.watch(tabStoreProvider);
    String? stored;
    try {
      stored = await store.read();
    } on Object catch (e) {
      debugPrint('Could not read the last tab: $e');
    }
    return _picked ?? HomeTab.parse(stored);
  }

  /// Shows [tab] at once, then stores it.
  Future<void> pick(HomeTab tab) async {
    _picked = tab;
    state = AsyncData(tab);
    try {
      await ref.read(tabStoreProvider).write(tab.name);
    } on Object catch (e) {
      debugPrint('Could not store the tab: $e');
    }
  }
}

final homeTabProvider = AsyncNotifierProvider<HomeTabNotifier, HomeTab>(
  HomeTabNotifier.new,
);
