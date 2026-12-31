import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The theme picked in home's Account menu; [ThemeMode.system] follows the
/// device. Kept on this device only, whoever is signed in.
abstract class ThemeStore {
  Future<ThemeMode> read();
  Future<void> write(ThemeMode mode);
}

class MemoryThemeStore implements ThemeStore {
  MemoryThemeStore([this.mode = ThemeMode.system]);

  ThemeMode mode;

  @override
  Future<ThemeMode> read() async => mode;

  @override
  Future<void> write(ThemeMode mode) async => this.mode = mode;
}

/// Stored under `theme`, by its enum name.
class PrefsThemeStore implements ThemeStore {
  PrefsThemeStore([SharedPreferencesAsync? prefs])
    : _prefs = prefs ?? SharedPreferencesAsync();

  static const _key = 'theme';
  final SharedPreferencesAsync _prefs;

  /// Auto when there is none, or a later build stored one this build doesn't
  /// have.
  @override
  Future<ThemeMode> read() async {
    final name = await _prefs.getString(_key);
    return ThemeMode.values.firstWhere(
      (m) => m.name == name,
      orElse: () => ThemeMode.system,
    );
  }

  @override
  Future<void> write(ThemeMode mode) => _prefs.setString(_key, mode.name);
}

/// The choice to start the app with: Auto if it can't be read.
Future<ThemeMode> readThemeAtStart(ThemeStore store) async {
  try {
    return await store.read();
  } on Object catch (e) {
    debugPrint('Could not read the theme: $e');
    return ThemeMode.system;
  }
}

final themeStoreProvider = Provider<ThemeStore>((ref) => PrefsThemeStore());

/// What was stored when the app started. `main` reads it before the first frame,
/// so the app never opens in one theme and switches to the other.
final startThemeProvider = Provider<ThemeMode>(
  (ref) => throw UnimplementedError('overridden in main'),
);

class ThemeChoice extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ref.watch(startThemeProvider);

  /// Applies [mode] at once, then stores it.
  Future<void> pick(ThemeMode mode) async {
    state = mode;
    try {
      await ref.read(themeStoreProvider).write(mode);
    } on Object catch (e) {
      debugPrint('Could not store the theme: $e');
    }
  }
}

final themeChoiceProvider = NotifierProvider<ThemeChoice, ThemeMode>(
  ThemeChoice.new,
);

/// The Account menu's row of Auto, Light and Dark. An entry of its own rather
/// than a [PopupMenuItem], which would close the menu on a tap and merge the
/// three into one button for screen readers.
class ThemeMenuEntry extends PopupMenuEntry<void> {
  const ThemeMenuEntry({super.key});

  @override
  double get height => kMinInteractiveDimension + 8;

  @override
  bool represents(void value) => false;

  @override
  State<ThemeMenuEntry> createState() => _ThemeMenuEntryState();
}

class _ThemeMenuEntryState extends State<ThemeMenuEntry> {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    // Large text shrinks to the menu's width instead of overflowing it.
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Consumer(
        builder: (context, ref, _) => SegmentedButton<ThemeMode>(
          showSelectedIcon: false,
          // The app's usual selected fill is too faint on a white menu to be the
          // only sign of which is picked.
          style: SegmentedButton.styleFrom(
            selectedBackgroundColor: Theme.of(context).colorScheme.primary,
            selectedForegroundColor: Theme.of(context).colorScheme.onPrimary,
          ),
          segments: const [
            ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
            ButtonSegment(
              value: ThemeMode.light,
              icon: Icon(Icons.light_mode_outlined),
              label: Text('Light'),
            ),
            ButtonSegment(
              value: ThemeMode.dark,
              icon: Icon(Icons.dark_mode_outlined),
              label: Text('Dark'),
            ),
          ],
          selected: {ref.watch(themeChoiceProvider)},
          onSelectionChanged: (picked) => unawaited(
            ref.read(themeChoiceProvider.notifier).pick(picked.single),
          ),
        ),
      ),
    ),
  );
}
