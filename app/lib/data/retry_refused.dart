import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

/// [open]'s stream, opened once more if the server refuses it.
///
/// A list made a moment ago (or offline) may not have reached the server when the
/// app starts listening under it. The rules look the list's page up, so the server
/// refuses, and a refused Firestore listener is finished for good. So on a
/// permission-denied this waits for [settled] (`waitForPendingWrites`: everything
/// queued has landed) and opens again. If that is refused too, the list is gone or
/// not ours, and the error is passed on. Any other error is passed on at once.
Stream<T> retryRefused<T>(
  Stream<T> Function() open,
  Future<void> Function() settled,
) {
  late final StreamController<T> controller;
  StreamSubscription<T>? subscription;
  var retried = false;
  var cancelled = false;

  void listen() {
    // Set when this opening has been refused and a retry is on its way: its own
    // end is then not the end of ours.
    var refused = false;
    subscription = open().listen(
      controller.add,
      onError: (Object e, StackTrace st) async {
        if (retried ||
            e is! FirebaseException ||
            e.code != 'permission-denied') {
          controller.addError(e, st);
          return;
        }
        retried = refused = true;
        try {
          await settled();
        } on Object {
          if (!cancelled) controller.addError(e, st);
          return;
        }
        if (cancelled) return;
        await subscription?.cancel();
        if (!cancelled) listen();
      },
      onDone: () {
        if (!refused) unawaited(controller.close());
      },
    );
  }

  controller = StreamController<T>(
    onListen: listen,
    onCancel: () async {
      cancelled = true;
      await subscription?.cancel();
    },
  );
  return controller.stream;
}
