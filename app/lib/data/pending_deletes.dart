import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'firestore.dart';

/// Deletes the app has issued that the server hasn't confirmed yet. A locally
/// deleted document drops out of every query result at once, so a query's
/// `hasPendingWrites` can't show its pending delete; this does.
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

  /// Whether any tracked delete is unconfirmed.
  bool get any => _count > 0;

  /// Emits whenever [any] changes.
  Stream<bool> get changes => _changes.stream;

  /// Follows [delete] (a `delete()` call's Future, which completes when the server
  /// confirms it or fails) and returns without waiting for it. A failure is logged.
  void track(Future<void> delete) {
    _set(_count + 1);
    unawaited(
      delete
          .catchError((Object e) => debugPrint('Delete failed: $e'))
          .whenComplete(() => _set(_count - 1)),
    );
  }

  void _set(int next) {
    final before = any;
    _count = next;
    if (any != before) _changes.add(any);
  }
}

/// Shared by the repositories that delete documents.
final pendingDeletesProvider = Provider<PendingDeletes>(
  (ref) => PendingDeletes(
    startupSync: ref.watch(firestoreProvider).waitForPendingWrites(),
  ),
);
