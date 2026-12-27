import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lists/data/household_repository.dart';
import 'package:lists/data/membership.dart';

import '../fake_auth.dart';
import '../folders/helpers.dart';
import '../shopping/helpers.dart';

/// The household's stores with no signal.
class _Offline extends HouseholdRepository {
  _Offline(super.db);

  @override
  Future<List<Store>> fetchStores(String hid) =>
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
}

void main() {
  late FakeFirebaseFirestore db;
  setUp(() async {
    db = await memberDb();
    await seedStore(db, 's1', 'Costco', 1024);
    await seedStore(db, 's2', 'Safeway', 2048);
  });

  Future<Map<String, Map<String, Object?>>> stores() async => {
    for (final d in (await db.collection('households/home/stores').get()).docs)
      d.id: d.data(),
  };

  Future<void> openStores(WidgetTester t) async {
    await pumpHome(t, db);
    await open(t, '/stores');
  }

  Future<void> saveName(WidgetTester t, String name, String action) async {
    await t.enterText(find.byType(TextField), name);
    await t.tap(find.widgetWithText(FilledButton, action));
    await t.pumpAndSettle();
  }

  Future<void> addStore(WidgetTester t, String name) async {
    await t.tap(find.text('Add a store'));
    await t.pumpAndSettle();
    await saveName(t, name, 'Create');
  }

  Future<void> rename(WidgetTester t, String from, String to) async {
    await t.tap(find.text(from));
    await t.pumpAndSettle();
    await saveName(t, to, 'Save');
  }

  testWidgets("the list's menu opens the stores, in order", (t) async {
    await seedList(db);
    await pumpHome(t, db);
    await open(t, '/list/groceries');
    await t.tap(find.byTooltip('List menu'));
    await t.pumpAndSettle();
    await t.tap(find.text('Stores'));
    await t.pumpAndSettle();
    expect(topOf(t, 'Costco'), lessThan(topOf(t, 'Safeway')));
  });

  testWidgets('adds a store at the end', (t) async {
    await openStores(t);
    await addStore(t, ' Target ');
    final made = (await stores()).values.last;
    expect(made['name'], 'Target');
    expect(made['position'], 3072);
    expect(topOf(t, 'Safeway'), lessThan(topOf(t, 'Target')));
  });

  testWidgets('a name already there adds nothing', (t) async {
    await openStores(t);
    await addStore(t, 'costco ');
    expect(await stores(), hasLength(2));
    expect(find.text('Costco is already there'), findsOneWidget);
  });

  testWidgets('renames a store', (t) async {
    await openStores(t);
    await rename(t, 'Safeway', 'Vons');
    expect((await stores())['s2']!['name'], 'Vons');
    expect(find.text('Vons'), findsOneWidget);
  });

  testWidgets("renaming to another store's name changes nothing", (t) async {
    await openStores(t);
    await rename(t, 'Safeway', 'COSTCO');
    expect((await stores())['s2']!['name'], 'Safeway');
    expect(find.text('Costco is already there'), findsOneWidget);
  });

  testWidgets("a store's own name can change its capitals", (t) async {
    await openStores(t);
    await rename(t, 'Costco', 'COSTCO');
    expect((await stores())['s1']!['name'], 'COSTCO');
  });

  testWidgets('deletes a store, with Undo', (t) async {
    await openStores(t);
    await t.tap(find.byTooltip('Delete Costco'));
    await t.pumpAndSettle();
    expect((await stores()).keys, ['s2']);
    expect(find.text('Costco'), findsNothing);
    expect(find.text('Deleted Costco'), findsOneWidget);

    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect((await stores()).keys, containsAll(['s1', 's2']));
    expect(topOf(t, 'Costco'), lessThan(topOf(t, 'Safeway')));
  });

  testWidgets('dragging a store changes its position only', (t) async {
    await openStores(t);
    await t.timedDrag(
      find.byTooltip('Reorder').last,
      const Offset(0, -90),
      const Duration(milliseconds: 500),
    );
    await t.pumpAndSettle();
    final now = await stores();
    expect(now['s2']!['position'], lessThan(1024));
    expect(now['s1']!['position'], 1024);
    expect(topOf(t, 'Safeway'), lessThan(topOf(t, 'Costco')));
  });

  testWidgets('no stores yet', (t) async {
    db = await memberDb();
    await openStores(t);
    expect(find.text('No stores yet'), findsOneWidget);
    expect(find.text('Add a store'), findsOneWidget);
  });

  testWidgets('without a household it says so', (t) async {
    await db.doc('members/$uid').set({'name': 'Test'});
    await openStores(t);
    expect(
      find.text('Stores need a household, set up in the Firebase console'),
      findsOneWidget,
    );
    expect(find.text('Add a store'), findsNothing);
  });

  group('with an empty offline cache', () {
    final none = storesProvider.overrideWith((ref) => Stream.value(const []));

    testWidgets('a store the server has is found', (t) async {
      await pumpApp(t, signedIn(), db: db, overrides: [none]);
      await open(t, '/stores');
      await addStore(t, 'costco');
      expect(await stores(), hasLength(2));
    });

    testWidgets('a new store goes after those the server has', (t) async {
      await pumpApp(t, signedIn(), db: db, overrides: [none]);
      await open(t, '/stores');
      await addStore(t, 'Target');
      expect((await stores()).values.last['position'], 3072);
    });

    testWidgets('and no signal, no store is made', (t) async {
      await pumpApp(
        t,
        signedIn(),
        db: db,
        overrides: [
          none,
          householdRepositoryProvider.overrideWithValue(_Offline(db)),
        ],
      );
      await open(t, '/stores');
      await addStore(t, 'Target');
      expect(await stores(), hasLength(2));
      expect(
        find.text("Couldn't check your stores. Try again when you're online"),
        findsOneWidget,
      );
    });
  });

  group('before the stores are known', () {
    late StreamController<List<Store>> stores;
    setUp(() => stores = StreamController<List<Store>>());
    tearDown(() => unawaited(stores.close()));

    Future<void> openSlow(WidgetTester t) async {
      await pumpApp(
        t,
        signedIn(),
        db: db,
        overrides: [
          storesProvider.overrideWith(
            (ref) =>
                ref.watch(householdIdProvider.select((h) => h.value)) == null
                ? Stream.value(const [])
                : stores.stream,
          ),
        ],
      );
      GoRouter.of(t.element(find.byType(Scaffold).first))
          .push('/stores')
          .ignore();
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    void waits() {
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('No stores yet'), findsNothing);
      expect(find.text('Add a store'), findsNothing);
    }

    testWidgets('it waits', (t) async {
      await openSlow(t);
      waits();
      stores.add(const []);
      await t.pumpAndSettle();
      expect(find.text('No stores yet'), findsOneWidget);
      expect(find.text('Add a store'), findsOneWidget);
    });

    testWidgets('it waits when the household is added while open', (t) async {
      await db.doc('members/$uid').set({'name': 'Test'});
      await openSlow(t);
      expect(find.textContaining('Stores need a household'), findsOneWidget);
      await db.doc('members/$uid').update({'householdId': 'home'});
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      waits();
    });

    testWidgets("it says when they can't be loaded", (t) async {
      stores.addError(Exception('refused'));
      await openSlow(t);
      expect(find.text("Couldn't load your stores"), findsOneWidget);
      expect(find.text('Add a store'), findsNothing);
    });
  });
}
