import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether the reordering tip was dismissed. Kept on this device only, whoever
/// is signed in.
abstract class TipStore {
  Future<bool> seen();
  Future<void> markSeen();
}

class MemoryTipStore implements TipStore {
  MemoryTipStore({this.wasSeen = false});

  bool wasSeen;

  @override
  Future<bool> seen() async => wasSeen;

  @override
  Future<void> markSeen() async => wasSeen = true;
}

/// Stored under `tip.reorder`.
class PrefsTipStore implements TipStore {
  PrefsTipStore([SharedPreferencesAsync? prefs])
    : _prefs = prefs ?? SharedPreferencesAsync();

  static const _key = 'tip.reorder';
  final SharedPreferencesAsync _prefs;

  @override
  Future<bool> seen() async => await _prefs.getBool(_key) ?? false;

  @override
  Future<void> markSeen() => _prefs.setBool(_key, true);
}

final tipStoreProvider = Provider<TipStore>((ref) => PrefsTipStore());

/// Whether to show the tip: not until the store has answered, and never when it
/// can't, or it would come back on every start.
class ReorderTipNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    try {
      return !await ref.watch(tipStoreProvider).seen();
    } on Object catch (e) {
      debugPrint('Could not read whether the tip was seen: $e');
      return false;
    }
  }

  Future<void> dismiss() async {
    state = const AsyncData(false);
    try {
      await ref.read(tipStoreProvider).markSeen();
    } on Object catch (e) {
      debugPrint('Could not store that the tip was seen: $e');
    }
  }
}

final reorderTipProvider = AsyncNotifierProvider<ReorderTipNotifier, bool>(
  ReorderTipNotifier.new,
);

/// Says that notes and folders can be moved, until Got it is tapped.
class ReorderTip extends ConsumerWidget {
  const ReorderTip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Material(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Hold a note or a folder heading to move it',
                  style: TextStyle(color: scheme.onPrimaryContainer),
                ),
              ),
              TextButton(
                onPressed: () =>
                    unawaited(ref.read(reorderTipProvider.notifier).dismiss()),
                child: const Text('Got it'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
