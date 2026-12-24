import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/retry_refused.dart';

final _refused = FirebaseException(
  plugin: 'cloud_firestore',
  code: 'permission-denied',
);

void main() {
  late List<StreamController<int>> opened;
  late Completer<void> settled;
  late List<Object> seen;
  late StreamSubscription<int> sub;

  setUp(() {
    opened = [];
    settled = Completer<void>();
    seen = [];
    sub = retryRefused<int>(
      () {
        final c = StreamController<int>();
        opened.add(c);
        return c.stream;
      },
      () => settled.future,
    ).listen(seen.add, onError: seen.add, onDone: () => seen.add('done'));
  });
  tearDown(() => sub.cancel());

  test('a refused stream opens again once pending writes have landed, and '
      'only data is seen', () async {
    opened[0].add(1);
    opened[0].addError(_refused);
    await opened[0].close();
    await pumpEventQueue();
    expect(opened, hasLength(1));
    settled.complete();
    await pumpEventQueue();
    expect(opened, hasLength(2));
    opened[1].add(2);
    await pumpEventQueue();
    expect(seen, [1, 2]);
  });

  test('refused again after that, the error is passed on and it stays '
      'closed', () async {
    settled.complete();
    opened[0].addError(_refused);
    await pumpEventQueue();
    // The cache answers first, then the server refuses.
    opened[1].add(1);
    opened[1].addError(_refused);
    await pumpEventQueue();
    expect(opened, hasLength(2));
    expect(seen, [1, _refused]);
  });

  test('any other error is passed on without a retry', () async {
    settled.complete();
    final other = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'unavailable',
    );
    opened[0].addError(other);
    await pumpEventQueue();
    expect(opened, hasLength(1));
    expect(seen, [other]);
  });

  test('cancelled while waiting, it never opens again', () async {
    opened[0].addError(_refused);
    await pumpEventQueue();
    await sub.cancel();
    settled.complete();
    await pumpEventQueue();
    expect(opened, hasLength(1));
  });

  test('when waiting for pending writes fails, the refusal is passed '
      'on', () async {
    opened[0].addError(_refused);
    await pumpEventQueue();
    settled.completeError(StateError('signed out'));
    await pumpEventQueue();
    expect(opened, hasLength(1));
    expect(seen, [_refused]);
  });
}
