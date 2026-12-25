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

class _SlowFilterStore extends MemoryFilterStore {
  final saved = Completer<String?>();

  @override
  Future<String?> read(String listId) => saved.future;
}

void main() {
  late FakeFirebaseFirestore db;
  setUp(() async {
    db = await memberDb();
    await seedList(db);
    await seedStore(db, 's1', 'Costco', 1024);
    await seedStore(db, 's2', 'Safeway', 2048);
    await seedStore(db, 's3', 'Target', 3072);
    await seedEntry(db, 'milk', aisleId: 'dairy', storeIds: ['s1']);
    await seedEntry(db, 'bread', storeIds: ['s2']);
    await seedEntry(db, 'eggs', aisleId: 'dairy');
  });

  Future<void> openList(WidgetTester t, {FilterStore? filter}) async {
    await pumpApp(t, signedIn(), db: db, filter: filter);
    await open(t, '/list/groceries');
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  void shows(List<String> names) {
    for (final name in ['milk', 'bread', 'eggs']) {
      expect(
        find.text(name),
        names.contains(name) ? findsOneWidget : findsNothing,
        reason: name,
      );
    }
  }

  testWidgets('one tap filters: tagged and untagged items', (t) async {
    await openList(t);
    shows(['milk', 'bread', 'eggs']);
    await tap(t, storeChip('Costco'));
    shows(['milk', 'eggs']);
    await tap(t, storeChip('All'));
    shows(['milk', 'bread', 'eggs']);
  });

  testWidgets('chips are All, the stores used here, then + Store', (t) async {
    await openList(t);
    expect(storeChip('Target'), findsNothing);
    final lefts = [
      for (final label in ['All', 'Costco', 'Safeway', '+ Store'])
        t.getTopLeft(find.widgetWithText(RawChip, label)).dx,
    ];
    expect(lefts, [...lefts]..sort());
  });

  testWidgets('a remembered item gives its store a chip', (t) async {
    await seedRemembered(db, 'soap', storeIds: ['s3']);
    await openList(t);
    expect(storeChip('Target'), findsOneWidget);
  });

  testWidgets('+ Store filters to another store and gives it a chip', (
    t,
  ) async {
    await openList(t);
    await tap(t, find.text('+ Store'));
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Costco'),
      ),
      findsNothing,
    );
    await tap(t, find.text('Target'));
    expect(chipSelected(t, 'Target'), isTrue);
    shows(['eggs']);
  });

  testWidgets('+ Store can make a new store and filter to it', (t) async {
    await openList(t);
    await tap(t, find.text('+ Store'));
    await tap(t, find.text('New store…'));
    await t.enterText(find.byType(TextField).last, 'Aldi');
    await tap(t, find.text('Create'));
    expect(chipSelected(t, 'Aldi'), isTrue);
    shows(['eggs']);
  });

  testWidgets('the filter is still set when the list is reopened', (t) async {
    await seedList(db, id: 'other', title: 'Other list');
    await openList(t);
    await tap(t, storeChip('Costco'));
    final router = GoRouter.of(t.element(find.byType(AddBox)));
    router.pop();
    await t.pumpAndSettle();
    await open(t, '/list/groceries');
    expect(chipSelected(t, 'Costco'), isTrue);
    shows(['milk', 'eggs']);
    router.pop();
    await t.pumpAndSettle();
    await open(t, '/list/other');
    expect(chipSelected(t, 'All'), isTrue);
  });

  testWidgets('under All, items show their stores after the note', (t) async {
    await seedEntry(
      db,
      'milk',
      aisleId: 'dairy',
      note: '2%',
      storeIds: ['s1', 's2', 'gone'],
    );
    await openList(t);
    expect(find.text('2% · Costco, Safeway'), findsOneWidget);
    await tap(t, storeChip('Costco'));
    expect(find.text('2%'), findsOneWidget);
  });

  testWidgets('nothing to buy at the chosen store says which', (t) async {
    await entriesOf(db).doc('milk').delete();
    await entriesOf(db).doc('eggs').delete();
    await seedRemembered(db, 'milk', storeIds: ['s1']);
    await openList(t);
    await tap(t, storeChip('Costco'));
    expect(find.text('Nothing to buy at Costco'), findsOneWidget);
  });

  testWidgets('deleting the chosen store shows everything; Undo brings the '
      'filter back', (t) async {
    await openList(t);
    await tap(t, storeChip('Costco'));
    await db.doc('households/home/stores/s1').delete();
    await t.pumpAndSettle();
    expect(chipSelected(t, 'All'), isTrue);
    shows(['milk', 'bread', 'eggs']);
    // What's added meanwhile gets no tag.
    await t.enterText(find.byKey(AddBox.fieldKey), 'soap');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    final soap = (await entriesOf(
      db,
    ).get()).docs.singleWhere((d) => d['name'] == 'soap');
    expect(soap.data().containsKey('storeIds'), isFalse);
    await seedStore(db, 's1', 'Costco', 1024);
    await t.pumpAndSettle();
    expect(chipSelected(t, 'Costco'), isTrue);
    shows(['milk', 'eggs']);
  });

  testWidgets('the list waits for the saved filter', (t) async {
    final filter = _SlowFilterStore();
    await pumpApp(t, signedIn(), db: db, filter: filter);
    GoRouter.of(t.element(find.byType(Scaffold).first))
        .push('/list/groceries')
        .ignore();
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(AddBox), findsNothing);
    filter.saved.complete('s1');
    await t.pumpAndSettle();
    expect(find.byType(AddBox), findsOneWidget);
    expect(chipSelected(t, 'Costco'), isTrue);
  });

  group('while the stores load', () {
    late StreamController<List<Store>> stores;
    setUp(() => stores = StreamController<List<Store>>());
    tearDown(() => unawaited(stores.close()));

    Future<void> openWith(WidgetTester t, {FilterStore? filter}) async {
      await pumpApp(
        t,
        signedIn(),
        db: db,
        filter: filter,
        overrides: [storesProvider.overrideWith((ref) => stores.stream)],
      );
      GoRouter.of(t.element(find.byType(Scaffold).first))
          .push('/list/groceries')
          .ignore();
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    const costco = Store(
      id: 's1',
      name: 'Costco',
      position: 1,
      createdAt: null,
    );

    testWidgets('a filtered list waits, so nothing is added untagged', (
      t,
    ) async {
      await openWith(t, filter: MemoryFilterStore({'groceries': 's1'}));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(AddBox), findsNothing);
      stores.add([costco]);
      await t.pumpAndSettle();
      expect(find.byType(AddBox), findsOneWidget);
      expect(chipSelected(t, 'Costco'), isTrue);
    });

    testWidgets('+ Store waits, so no store is made twice', (t) async {
      await openWith(t);
      ActionChip chip() => t.widget(find.widgetWithText(ActionChip, '+ Store'));
      expect(chip().onPressed, isNull);
      stores.add([costco]);
      await t.pumpAndSettle();
      expect(chip().onPressed, isNotNull);
    });

    testWidgets('an unfiltered list does not wait', (t) async {
      await openWith(t);
      expect(find.byType(AddBox), findsOneWidget);
      shows(['milk', 'bread', 'eggs']);
    });

    for (final filter in [null, 's1']) {
      testWidgets("the list opens if they can't load (filter: $filter)", (
        t,
      ) async {
        stores.addError(Exception('refused'));
        await openWith(t, filter: MemoryFilterStore({'groceries': ?filter}));
        expect(find.byType(AddBox), findsOneWidget);
        shows(['milk', 'bread', 'eggs']);
      });
    }
  });

  testWidgets('checking off the last item keeps the chip and the filter', (
    t,
  ) async {
    await entriesOf(db).doc('bread').delete();
    await entriesOf(db).doc('eggs').delete();
    await openList(t);
    await tap(t, storeChip('Costco'));
    await tap(t, find.bySemanticsLabel('Check off milk'));
    shows([]);
    expect(chipSelected(t, 'Costco'), isTrue);
    await tap(t, find.text('Undo'));
    shows(['milk']);
    expect(chipSelected(t, 'Costco'), isTrue);
  });

  testWidgets('without a household there are no chips', (t) async {
    await db.doc('members/$uid').set({'name': 'Test'});
    await openList(t);
    shows(['milk', 'bread', 'eggs']);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('+ Store'), findsNothing);
  });
}
