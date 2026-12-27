import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lists/data/household_repository.dart';
import 'package:lists/shopping/add_box.dart';
import 'package:lists/shopping/store_filter.dart';

import '../fake_auth.dart';
import '../folders/helpers.dart';
import 'helpers.dart';

void main() {
  late FakeFirebaseFirestore db;
  setUp(() async {
    db = await memberDb();
    await seedList(db);
  });

  Future<Map<String, Map<String, Object?>>> aisles() async => {
    for (final d in (await db.collection('pages/groceries/aisles').get()).docs)
      d.id: d.data(),
  };
  Future<Map<String, Object?>> page() async =>
      (await db.doc('pages/groceries').get()).data()!;

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  /// The Aisles screen, over the list it was opened from.
  Future<void> openAisles(WidgetTester t, {FilterStore? filter}) async {
    await pumpApp(t, signedIn(), db: db, filter: filter);
    await open(t, '/list/groceries');
    await tap(t, find.byTooltip('List menu'));
    await tap(t, find.text('Aisles'));
  }

  Future<void> back(WidgetTester t) => tap(t, find.byType(BackButton));

  Future<void> saveName(WidgetTester t, String name, String action) async {
    await t.enterText(find.byType(TextField).last, name);
    await tap(t, find.widgetWithText(FilledButton, action));
  }

  Future<void> addAisle(WidgetTester t, String name) async {
    await tap(t, find.text('Add an aisle'));
    await saveName(t, name, 'Create');
  }

  Future<void> rename(WidgetTester t, String from, String to) async {
    await tap(t, find.text(from));
    await saveName(t, to, 'Save');
  }

  /// Drags the last aisle above all the others.
  Future<void> dragLastToTop(WidgetTester t) async {
    await t.timedDrag(
      find.byTooltip('Reorder').last,
      const Offset(0, -300),
      const Duration(milliseconds: 500),
    );
    await t.pumpAndSettle();
  }

  /// [names] are on screen in this order.
  void inOrder(WidgetTester t, List<String> names) {
    final tops = [for (final n in names) topOf(t, n)];
    expect(tops, [...tops]..sort(), reason: '$names');
  }

  testWidgets("the list's menu opens the aisles, in order", (t) async {
    await openAisles(t);
    inOrder(t, ['Produce', 'Dairy & eggs', 'Pantry']);
    expect(find.text('Other'), findsNothing);
  });

  testWidgets('adds an aisle at the end', (t) async {
    await openAisles(t);
    await addAisle(t, 'Lumber');
    inOrder(t, ['Produce', 'Dairy & eggs', 'Pantry', 'Lumber']);
    expect(await aisles(), hasLength(4));
  });

  for (final (typed, shown) in [('pantry ', 'Pantry'), ('other', 'Other')]) {
    testWidgets('"$typed" is already there and adds nothing', (t) async {
      await openAisles(t);
      await addAisle(t, typed);
      expect(await aisles(), hasLength(3));
      expect(find.text('$shown is already there'), findsOneWidget);
    });
  }

  testWidgets('a starter aisle added again gets its rules back', (t) async {
    await openAisles(t);
    await tap(t, find.byTooltip('Delete Pantry'));
    await addAisle(t, 'Pantry');
    await back(t);
    await t.enterText(find.byKey(AddBox.fieldKey), 'rice');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('Pantry'), findsOneWidget);
    expect(find.text('Other'), findsNothing);
  });

  testWidgets('renames an aisle, keeping its rule', (t) async {
    await openAisles(t);
    await rename(t, 'Produce', 'Veg');
    final a = (await aisles())['produce']!;
    expect((a['name'], a['ruleAisle']), ('Veg', 'produce'));
  });

  for (final (typed, shown) in [('PANTRY', 'Pantry'), ('Other', 'Other')]) {
    testWidgets('renaming to $typed changes nothing', (t) async {
      await openAisles(t);
      await rename(t, 'Produce', typed);
      expect((await aisles())['produce']!['name'], 'Produce');
      expect(find.text('$shown is already there'), findsOneWidget);
    });
  }

  testWidgets("an aisle's own name can change its capitals", (t) async {
    await openAisles(t);
    await rename(t, 'Produce', 'PRODUCE');
    expect((await aisles())['produce']!['name'], 'PRODUCE');
  });

  testWidgets('deleting says how many items are now in Other', (t) async {
    await seedEntry(db, 'milk', aisleId: 'dairy');
    await seedEntry(db, 'eggs', aisleId: 'dairy');
    await seedEntry(db, 'butter', aisleId: 'dairy', checkedAt: DateTime.now());
    await seedEntry(db, 'apples', aisleId: 'produce');
    await openAisles(t);
    await tap(t, find.byTooltip('Delete Dairy & eggs'));
    expect(
      find.text('Deleted Dairy & eggs. 2 items are now in Other'),
      findsOneWidget,
    );
    await tap(t, find.byTooltip('Delete Produce'));
    expect(
      find.text('Deleted Produce. 1 item is now in Other'),
      findsOneWidget,
    );
    await tap(t, find.byTooltip('Delete Pantry'));
    expect(find.text('Deleted Pantry'), findsOneWidget);
    expect(find.text('No aisles yet'), findsOneWidget);
  });

  testWidgets('Undo after dragging brings the aisle back in its place', (
    t,
  ) async {
    await seedEntry(db, 'milk', aisleId: 'dairy');
    await openAisles(t);
    await tap(t, find.byTooltip('Delete Dairy & eggs'));
    await dragLastToTop(t);
    await tap(t, find.text('Undo'));
    inOrder(t, ['Pantry', 'Dairy & eggs', 'Produce']);
    await back(t);
    inOrder(t, ['Dairy & eggs', 'milk']);
    expect(find.text('Other'), findsNothing);
  });

  /// The showing bar's Undo, to tap even after the bar has gone.
  VoidCallback undoOf(WidgetTester t) =>
      t.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed;

  testWidgets('Undo when the name is taken again moves the items there', (
    t,
  ) async {
    await seedEntry(db, 'milk', aisleId: 'dairy', note: '2%');
    await seedEntry(db, 'butter', aisleId: 'dairy', checkedAt: DateTime.now());
    await openAisles(t);
    await tap(t, find.byTooltip('Delete Dairy & eggs'));
    final undo = undoOf(t);
    await addAisle(t, 'dairy & eggs');
    undo();
    await t.pumpAndSettle();

    final now = await aisles();
    expect(now, hasLength(3));
    final added = now.entries.singleWhere(
      (a) => a.value['name'] == 'dairy & eggs',
    );
    final milk = (await entriesOf(db).doc('milk').get()).data()!;
    expect((milk['aisleId'], milk['note']), (added.key, '2%'));
    final butter = (await entriesOf(db).doc('butter').get()).data()!;
    expect(butter['aisleId'], 'dairy');
    final remembered = await db
        .collection('pages/groceries/rememberedItems')
        .get();
    expect(remembered.docs, isEmpty);
  });

  testWidgets(
    'Undo when another aisle was renamed to it moves the items there',
    (t) async {
      await seedEntry(db, 'rice', aisleId: 'pantry');
      await openAisles(t);
      await tap(t, find.byTooltip('Delete Pantry'));
      final undo = undoOf(t);
      await rename(t, 'Produce', 'Pantry');
      undo();
      await t.pumpAndSettle();

      expect((await aisles()).keys, unorderedEquals(['produce', 'dairy']));
      final rice = (await entriesOf(db).doc('rice').get()).data()!;
      expect(rice['aisleId'], 'produce');
    },
  );

  testWidgets("dragging changes the list's order, and the list follows", (
    t,
  ) async {
    await seedEntry(db, 'apples', aisleId: 'produce');
    await seedEntry(db, 'rice', aisleId: 'pantry');
    await openAisles(t);
    await dragLastToTop(t);
    expect((await page())['defaultAisleOrder'], ['pantry', 'produce', 'dairy']);
    await back(t);
    inOrder(t, ['Pantry', 'rice', 'Produce', 'apples']);
  });

  testWidgets('a list with no aisles says so', (t) async {
    db = await memberDb();
    await seedList(db, aisles: const []);
    await openAisles(t);
    expect(find.text('No aisles yet'), findsOneWidget);
    expect(find.text('Add an aisle'), findsOneWidget);
  });

  testWidgets('a list that is gone says List not found', (t) async {
    await pumpHome(t, db);
    await open(t, '/list/nope/aisles');
    expect(find.text('List not found'), findsOneWidget);
    expect(find.text('Add an aisle'), findsNothing);
  });

  group('with stores', () {
    setUp(() async {
      await seedStore(db, 's1', 'Costco', 1024);
      await seedStore(db, 's2', 'Safeway', 2048);
      await seedEntry(db, 'apples', aisleId: 'produce', storeIds: ['s1']);
      await seedEntry(db, 'rice', aisleId: 'pantry', storeIds: ['s1', 's2']);
    });

    const listOrder = "The list's order, for All and stores without their own";
    const following =
        "Same as the list's order. Drag to change it for Costco only";
    const own = "Costco's own order";
    const reset = "Use the list's order";
    FilterStore costco() => MemoryFilterStore({'groceries': 's1'});

    Future<void> giveCostcoItsOwn() => db.doc('pages/groceries').update({
      'storeAisleOrders.s1': ['pantry', 'produce', 'dairy'],
    });

    testWidgets('it opens on All when the list is not filtered', (t) async {
      await openAisles(t);
      expect(chipSelected(t, 'All'), isTrue);
      expect(find.text(listOrder), findsOneWidget);
      expect(find.text(reset), findsNothing);
    });

    testWidgets('it opens on the store the list is filtered to', (t) async {
      await openAisles(t, filter: costco());
      expect(chipSelected(t, 'Costco'), isTrue);
    });

    testWidgets('the first drag gives the store its own order', (t) async {
      await openAisles(t, filter: costco());
      expect(find.text(following), findsOneWidget);
      expect(find.text(reset), findsNothing);
      await dragLastToTop(t);
      final p = await page();
      expect(p['storeAisleOrders'], {
        's1': ['pantry', 'produce', 'dairy'],
      });
      expect(p['defaultAisleOrder'], ['produce', 'dairy', 'pantry']);
      expect(find.text(own), findsOneWidget);
      await tap(t, storeChip('Safeway'));
      inOrder(t, ['Produce', 'Dairy & eggs', 'Pantry']);
    });

    testWidgets("the list shows the store's order when filtered to it", (
      t,
    ) async {
      await openAisles(t, filter: costco());
      await dragLastToTop(t);
      await back(t);
      inOrder(t, ['Pantry', 'rice', 'Produce', 'apples']);
      await tap(t, storeChip('All'));
      inOrder(t, ['Produce', 'apples', 'Pantry', 'rice']);
    });

    testWidgets("changing the list's order moves only stores that follow it", (
      t,
    ) async {
      await db.doc('pages/groceries').update({
        'storeAisleOrders.s1': ['dairy', 'produce', 'pantry'],
      });
      await openAisles(t);
      await dragLastToTop(t);
      await tap(t, storeChip('Safeway'));
      inOrder(t, ['Pantry', 'Produce', 'Dairy & eggs']);
      await tap(t, storeChip('Costco'));
      inOrder(t, ['Dairy & eggs', 'Produce', 'Pantry']);
    });

    testWidgets("Use the list's order, with Undo", (t) async {
      await giveCostcoItsOwn();
      await openAisles(t, filter: costco());
      inOrder(t, ['Pantry', 'Produce', 'Dairy & eggs']);
      await tap(t, find.text(reset));
      expect((await page())['storeAisleOrders'], isEmpty);
      inOrder(t, ['Produce', 'Dairy & eggs', 'Pantry']);
      expect(find.text("Costco now uses the list's order"), findsOneWidget);
      await tap(t, find.text('Undo'));
      expect((await page())['storeAisleOrders'], {
        's1': ['pantry', 'produce', 'dairy'],
      });
    });

    testWidgets("a new aisle comes last in a store's own order", (t) async {
      await giveCostcoItsOwn();
      await openAisles(t, filter: costco());
      await addAisle(t, 'Bakery');
      inOrder(t, ['Pantry', 'Produce', 'Dairy & eggs', 'Bakery']);
    });

    testWidgets("choosing a chip here leaves the list's filter alone", (
      t,
    ) async {
      await openAisles(t, filter: costco());
      await tap(t, storeChip('Safeway'));
      expect(chipSelected(t, 'Safeway'), isTrue);
      await tap(t, storeChip('All'));
      expect(chipSelected(t, 'All'), isTrue);
      await back(t);
      expect(chipSelected(t, 'Costco'), isTrue);
    });

    testWidgets('it waits for the saved filter and its store', (t) async {
      final stores = StreamController<List<Store>>();
      addTearDown(() => unawaited(stores.close()));
      await pumpApp(
        t,
        signedIn(),
        db: db,
        filter: costco(),
        overrides: [storesProvider.overrideWith((ref) => stores.stream)],
      );
      GoRouter.of(t.element(find.byType(Scaffold).first))
          .push('/list/groceries/aisles')
          .ignore();
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byTooltip('Reorder'), findsNothing);
      stores.add(const [
        Store(id: 's1', name: 'Costco', position: 1, createdAt: null),
      ]);
      await t.pumpAndSettle();
      expect(find.byTooltip('Reorder'), findsNWidgets(3));
      expect(chipSelected(t, 'Costco'), isTrue);
    });

    testWidgets('it works when the stores fail to load', (t) async {
      await pumpApp(
        t,
        signedIn(),
        db: db,
        filter: costco(),
        overrides: [
          storesProvider.overrideWith(
            (ref) => Stream<List<Store>>.error(Exception('refused')),
          ),
        ],
      );
      await open(t, '/list/groceries/aisles');
      await dragLastToTop(t);
      expect((await page())['defaultAisleOrder'], [
        'pantry',
        'produce',
        'dairy',
      ]);
      expect(find.text(listOrder), findsNothing);
    });

    testWidgets('the store showing is deleted: it goes to All', (t) async {
      await openAisles(t, filter: costco());
      await db.doc('households/home/stores/s1').delete();
      await t.pumpAndSettle();
      expect(chipSelected(t, 'All'), isTrue);
      expect(find.text(listOrder), findsOneWidget);
      await dragLastToTop(t);
      final p = await page();
      expect(p['defaultAisleOrder'], ['pantry', 'produce', 'dairy']);
      expect(p.containsKey('storeAisleOrders'), isFalse);
    });

    testWidgets('without a household nothing is said about stores', (t) async {
      await db.doc('members/$uid').set({'name': 'Test'});
      await openAisles(t);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text(listOrder), findsNothing);
      await dragLastToTop(t);
      inOrder(t, ['Pantry', 'Produce', 'Dairy & eggs']);
    });
  });
}
