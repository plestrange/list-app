import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/auth/auth_service.dart';
import 'package:lists/data/firestore.dart';
import 'package:lists/data/household_repository.dart';
import 'package:lists/data/membership.dart';
import 'package:lists/data/pending_deletes.dart';
import 'package:lists/data/positions.dart';

import '../fake_auth.dart';

const hid = 'home';
const _stores = 'households/$hid/stores';

void main() {
  late FakeFirebaseFirestore db;
  late PendingDeletes pending;
  late HouseholdRepository repo;

  setUp(() {
    db = FakeFirebaseFirestore();
    pending = PendingDeletes();
    repo = HouseholdRepository(db, pending: pending);
  });

  Future<Map<String, Object?>?> data(String path) async {
    await pumpEventQueue();
    return (await db.doc(path).get()).data();
  }

  test('join creates the household, repeats, and keeps the other '
      'member', () async {
    await repo.join(hid, 'u1');
    await repo.join(hid, 'u1');
    await repo.join(hid, 'u2');
    final d = (await data('households/$hid'))!;
    expect(d.keys.toSet(), {'memberUids', 'updatedAt'});
    expect(d['memberUids'], ['u1', 'u2']);
  });

  test("createStore writes exactly the rules' fields, trimmed", () async {
    final id = repo.createStore(hid, '  Costco ', position: 1024);
    final d = (await data('$_stores/$id'))!;
    expect(d.keys.toSet(), {'name', 'position', 'createdAt', 'updatedAt'});
    expect((d['name'], d['position']), ('Costco', 1024));
  });

  test('a blank store name throws ArgumentError and writes nothing', () async {
    await db.doc('$_stores/s').set({'name': 'Aldi'});
    expect(() => repo.createStore(hid, '  ', position: 1), throwsArgumentError);
    expect(() => repo.renameStore(hid, 's', ' '), throwsArgumentError);
    await pumpEventQueue();
    final docs = (await db.collection(_stores).get()).docs;
    expect(docs.single.data(), {'name': 'Aldi'});
  });

  test('renameStore and setStorePosition change their field only', () async {
    final id = repo.createStore(hid, 'Costco', position: 1024);
    final before = (await data('$_stores/$id'))!;
    repo.renameStore(hid, id, ' Aldi ');
    var d = (await data('$_stores/$id'))!;
    expect((d['name'], d['position']), ('Aldi', 1024));
    repo.setStorePosition(hid, id, 512);
    d = (await data('$_stores/$id'))!;
    expect((d['name'], d['position']), ('Aldi', 512));
    expect(d['createdAt'], before['createdAt']);
    expect(d.keys.toSet(), before.keys.toSet());
  });

  test('stores come in position order, ties by ID', () async {
    for (final (id, at) in [('c', 2.0), ('b', 1.0), ('a', 2.0)]) {
      await db.doc('$_stores/$id').set({'name': id, 'position': at});
    }
    expect(
      [for (final s in await repo.watchStores(hid).first) s.id],
      ['b', 'a', 'c'],
    );
  });

  test('fetchStores gives the stores in order', () async {
    for (final (id, at) in [('c', 2.0), ('b', 1.0), ('a', 2.0)]) {
      await db.doc('$_stores/$id').set({'name': id, 'position': at});
    }
    expect(
      [for (final s in await repo.fetchStores(hid)) s.id],
      ['b', 'a', 'c'],
    );
  });

  test('a store with missing or mistyped fields still reads', () async {
    await db.doc('$_stores/a').set({});
    await db.doc('$_stores/b').set({
      'name': 7,
      'position': 'x',
      'createdAt': 'x',
    });
    for (final s in await repo.watchStores(hid).first) {
      expect((s.name, s.position, s.createdAt), ('', positionGap, null));
    }
  });

  test('deleteStore then restoreStore gives back the same store', () async {
    await db.doc('$_stores/s').set({
      'name': 'Costco',
      'position': 2048,
      'createdAt': Timestamp.fromDate(DateTime(2026, 1, 2)),
      'updatedAt': Timestamp.fromDate(DateTime(2026, 1, 2)),
    });
    final before = (await data('$_stores/s'))!;
    final store = (await repo.watchStores(hid).first).single;
    repo.deleteStore(hid, 's');
    expect(await data('$_stores/s'), isNull);
    repo.restoreStore(hid, store);
    final after = (await data('$_stores/s'))!;
    expect(after..remove('updatedAt'), before..remove('updatedAt'));
  });

  test("store writes don't wait, and count as pending", () async {
    final id = repo.createStore(hid, 'Costco', position: 1);
    expect(id, isNotEmpty);
    expect(pending.any, isTrue);
    await pumpEventQueue();
    expect(pending.any, isFalse);
    final store = (await repo.watchStores(hid).first).single;
    for (final write in [
      () => repo.renameStore(hid, id, 'Aldi'),
      () => repo.setStorePosition(hid, id, 2),
      () => repo.deleteStore(hid, id),
      () => repo.restoreStore(hid, store),
    ]) {
      write();
      expect(pending.any, isTrue);
      await pumpEventQueue();
      expect(pending.any, isFalse);
    }
  });

  test('an unusable householdId means no household', () async {
    final member = db.doc('members/u1');
    await member.set({'name': 'Pat'});
    expect(await watchHouseholdId(db, 'u1').first, isNull);
    for (final bad in [
      '',
      '  ',
      7,
      'a/b',
      '.',
      '..',
      ' home',
      'home ',
      'home\n',
    ]) {
      await member.set({'householdId': bad});
      expect(await watchHouseholdId(db, 'u1').first, isNull, reason: '$bad');
    }
    await member.set({'householdId': 'home'});
    expect(await watchHouseholdId(db, 'u1').first, 'home');
  });

  test("storesProvider has the household's stores, and none without a "
      'household', () async {
    await db.doc('$_stores/s').set({'name': 'Costco', 'position': 1});
    await db.doc('members/u1').set({'name': 'Pat'});
    final container = ProviderContainer(
      overrides: [
        authServiceProvider.overrideWithValue(
          FakeAuth(user: FakeAuth.signedInUser),
        ),
        firestoreProvider.overrideWithValue(db),
        pendingDeletesProvider.overrideWithValue(pending),
      ],
    );
    addTearDown(container.dispose);
    container.listen(storesProvider, (_, _) {});
    List<String>? names() =>
        container.read(storesProvider).value?.map((s) => s.name).toList();
    await pumpEventQueue();
    expect(names(), isEmpty);
    await db.doc('members/u1').update({'householdId': hid});
    await pumpEventQueue();
    expect(names(), ['Costco']);
  });

  group('watchOthers', () {
    late List<List<(String, String)>> seen;

    /// Records what watchOthers says to u1 from now on.
    void watch() {
      seen = [];
      final sub = repo
          .watchOthers(hid, 'u1')
          .listen(
            (people) => seen.add([for (final p in people) (p.uid, p.name)]),
          );
      addTearDown(sub.cancel);
    }

    Future<void> joined(List<Object?> uids) =>
        db.doc('households/$hid').set({'memberUids': uids});

    test('gives everyone who joined but me, with their names', () async {
      await joined(['u1', 'u2']);
      await db.doc('users/u1').set({'name': 'Pat', 'email': 'p@x'});
      await db.doc('users/u2').set({'name': 'Sam', 'email': 's@x'});
      watch();
      await pumpEventQueue();
      expect(seen, [
        [('u2', 'Sam')],
      ]);
    });

    test('comes in uid order, whatever order they joined in', () async {
      await joined(['u3', 'u1', 'u2']);
      await db.doc('users/u2').set({'name': 'Sam'});
      await db.doc('users/u3').set({'name': 'Kim'});
      watch();
      await pumpEventQueue();
      expect(seen.last, [('u2', 'Sam'), ('u3', 'Kim')]);
    });

    test(
      'a person who joins or changes name shows without a restart',
      () async {
        await joined(['u1']);
        watch();
        await pumpEventQueue();
        expect(seen.last, isEmpty);
        await db.doc('users/u2').set({'name': 'Sam'});
        await joined(['u1', 'u2']);
        await pumpEventQueue();
        expect(seen.last, [('u2', 'Sam')]);
        await db.doc('users/u2').update({'name': 'Samantha'});
        await pumpEventQueue();
        expect(seen.last, [('u2', 'Samantha')]);
      },
    );

    test('a person taken out goes, and is no longer listened to', () async {
      await joined(['u1', 'u2']);
      await db.doc('users/u2').set({'name': 'Sam'});
      watch();
      await pumpEventQueue();
      await joined(['u1']);
      await pumpEventQueue();
      expect(seen.last, isEmpty);
      final count = seen.length;
      await db.doc('users/u2').update({'name': 'Samantha'});
      await pumpEventQueue();
      expect(seen.length, count);
    });

    test('a missing or blank name falls back to the email, then to '
        'Someone', () async {
      await joined(['u1', 'u2']);
      watch();
      await pumpEventQueue();
      expect(seen.last, [('u2', 'Someone')]);
      for (final (user, name) in [
        ({'name': '', 'email': 's@x'}, 's@x'),
        ({'name': '  ', 'email': 's@x'}, 's@x'),
        ({'email': 's@x'}, 's@x'),
        ({'name': 7, 'email': ' '}, 'Someone'),
      ]) {
        await db.doc('users/u2').set(user);
        await pumpEventQueue();
        expect(seen.last, [('u2', name)], reason: '$user');
      }
    });

    test('is empty when nobody has joined, and skips an entry that is no '
        'uid', () async {
      watch();
      await pumpEventQueue();
      expect(seen.last, isEmpty);
      await joined(['u1', '', 7, null]);
      await pumpEventQueue();
      expect(seen.last, isEmpty);
    });
  });

  test("one person whose document can't be read doesn't hide the "
      'rest', () async {
    final names = {
      'u2': StreamController<String>(),
      'u3': StreamController<String>(),
    };
    final uids = StreamController<Set<String>>();
    final seen = <List<(String, String)>>[];
    final sub = peopleFrom(
      uids.stream,
      (uid) => names[uid]!.stream,
    ).listen((people) => seen.add([for (final p in people) (p.uid, p.name)]));
    uids.add({'u2', 'u3'});
    names['u3']!.add('Kim');
    await pumpEventQueue();
    expect(seen, isEmpty, reason: "u2's name is still on its way");
    names['u2']!.addError(Exception('refused'));
    await pumpEventQueue();
    expect(seen, [
      [('u2', 'Someone'), ('u3', 'Kim')],
    ]);
    await sub.cancel();
    expect(uids.hasListener, isFalse);
    expect(names.values.any((c) => c.hasListener), isFalse);
  });

  test('someone whose name the rules refuse is no longer in the household, and '
      'is left out', () async {
    final names = {
      'u2': StreamController<String>(),
      'u3': StreamController<String>(),
    };
    final seen = <List<String>>[];
    final sub = peopleFrom(
      Stream.value({'u2', 'u3'}),
      (uid) => names[uid]!.stream,
    ).listen((people) => seen.add([for (final p in people) p.name]));
    final refused = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'permission-denied',
    );
    names['u2']!.addError(refused);
    names['u3']!.add('Kim');
    await pumpEventQueue();
    expect(seen.last, ['Kim']);
    names['u3']!.addError(refused);
    await pumpEventQueue();
    expect(seen.last, isEmpty, reason: 'also once the name was known');
    await sub.cancel();
  });

  test('nameOf is the name, or Someone when not among them', () {
    const others = [Person(uid: 'u2', name: 'Sam')];
    expect(nameOf(others, 'u2'), 'Sam');
    expect(nameOf(others, 'u3'), 'Someone');
    expect(nameOf(const [], 'u2'), 'Someone');
  });

  test('othersProvider is empty without a household', () async {
    await db.doc('households/$hid').set({
      'memberUids': ['u1', 'u2'],
    });
    await db.doc('users/u2').set({'name': 'Sam'});
    await db.doc('members/u1').set({'name': 'Pat'});
    final container = ProviderContainer(
      overrides: [
        authServiceProvider.overrideWithValue(
          FakeAuth(user: FakeAuth.signedInUser),
        ),
        firestoreProvider.overrideWithValue(db),
        pendingDeletesProvider.overrideWithValue(pending),
      ],
    );
    addTearDown(container.dispose);
    container.listen(othersProvider, (_, _) {});
    List<String>? names() =>
        container.read(othersProvider).value?.map((p) => p.name).toList();
    await pumpEventQueue();
    expect(names(), isEmpty);
    await db.doc('members/u1').update({'householdId': hid});
    await pumpEventQueue();
    expect(names(), ['Sam']);
  });

  test('a members document missing from the offline cache only says '
      'nothing', () async {
    const found = (exists: true, fromCache: true, householdId: 'home');
    Future<List<String?>> ids({required bool fromCache}) => householdIdsFrom(
      Stream.fromIterable([
        (exists: false, fromCache: fromCache, householdId: null),
        found,
      ]),
    ).toList();
    expect(await ids(fromCache: true), ['home']);
    expect(await ids(fromCache: false), [null, 'home']);
  });

  group('storesProvider, from the household ID', () {
    late StreamController<String?> ids;
    late ProviderContainer container;
    setUp(() {
      ids = StreamController<String?>();
      container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          householdIdProvider.overrideWith((ref) => ids.stream),
          firestoreProvider.overrideWithValue(db),
          pendingDeletesProvider.overrideWithValue(pending),
        ],
      );
      addTearDown(ids.close);
      addTearDown(container.dispose);
      container.listen(storesProvider, (_, _) {});
    });

    test('is loading until the household is known', () async {
      await pumpEventQueue();
      expect(container.read(storesProvider).isLoading, isTrue);
      expect(container.read(storesProvider).hasValue, isFalse);
      ids.add(null);
      await pumpEventQueue();
      expect(container.read(storesProvider).value, isEmpty);
    });

    test("has no stores when the household can't be read", () async {
      ids.addError(Exception('refused'));
      await pumpEventQueue();
      expect(container.read(storesProvider).value, isEmpty);
    });
  });
}
