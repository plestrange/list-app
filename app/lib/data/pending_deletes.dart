import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'firestore.dart';

/// Writes the app has issued that the server hasn't confirmed yet, where no query
/// can show it: deletes (a locally deleted document drops out of every query result
/// at once, so `hasPendingWrites` misses it) and every write under a shopping list
/// (nothing watches all lists' items at once).
class PendingDeletes {
  /// [startupSync] is `waitForPendingWrites()` called at startup: it completes only
  /// once online and everything queued before this run (deletes included, which
  /// this memory-only count can't know about) is acknowledged. Until then, [any]
  /// is true.
  PendingDeletes({Future<void>? startupSync}) {
    if (startupSync != null) track(startupSync);
  }

  var _count = 0;
  final _changes = StreamController<bool>.broadcast();

  /// Whether any tracked write is unconfirmed.
  bool get any => _count > 0;

  /// Emits whenever [any] changes.
  Stream<bool> get changes => _changes.stream;

  /// Follows [write] (a Firestore write's Future, which completes when the server
  /// confirms it or fails) and returns without waiting for it. A failure is logged.
  void track(Future<void> write) {
    _set(_count + 1);
    unawaited(
      write
          .catchError((Object e) => debugPrint('Write failed: $e'))
          .whenComplete(() => _set(_count - 1)),
    );
  }

  void _set(int next) {
    final before = any;
    _count = next;
    if (any != before) _changes.add(any);
  }
}

/// Shared by the repositories.
final pendingDeletesProvider = Provider<PendingDeletes>(
  (ref) => PendingDeletes(
    startupSync: ref.watch(firestoreProvider).waitForPendingWrites(),
  ),
);
