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
