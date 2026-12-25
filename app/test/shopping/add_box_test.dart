import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/shopping/add_box.dart';
import 'package:lists/shopping/item_key.dart';

import '../fake_auth.dart';
import '../folders/helpers.dart';
import 'helpers.dart';

void main() {
  late FakeFirebaseFirestore db;
  setUp(() async {
    db = await memberDb();
    await seedList(db);
  });

  final box = find.byKey(AddBox.fieldKey);

  Future<void> openList(WidgetTester t) async {
    await pumpHome(t, db);
    await open(t, '/list/groceries');
  }

  Future<void> type(WidgetTester t, String text) async {
    await t.enterText(box, text);
    await t.pumpAndSettle();
  }

  Future<void> add(WidgetTester t, String text) async {
    await type(t, text);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
  }

  Future<List<Map<String, Object?>>> entries() async => [
    for (final d in (await entriesOf(db).get()).docs) d.data(),
  ];

  String boxText(WidgetTester t) => t.widget<TextField>(box).controller!.text;

  testWidgets('Enter adds what was typed, in its alphabetical place', (
    t,
  ) async {
    await seedEntry(db, 'eggs', aisleId: 'dairy');
    await seedEntry(db, 'yogurt', aisleId: 'dairy');
    await openList(t);
    await add(t, ' milk ');

    expect(boxText(t), '');
    expect(t.testTextInput.isVisible, isTrue);
    expect(topOf(t, 'eggs'), lessThan(topOf(t, 'milk')));
    expect(topOf(t, 'milk'), lessThan(topOf(t, 'yogurt')));
    final made = (await entries()).singleWhere((e) => e['name'] == 'milk');
    expect(made['aisleId'], 'dairy');
    expect(made['addedBy'], uid);
  });

  testWidgets('the Add button adds too', (t) async {
    await openList(t);
    await type(t, 'screws');
    await t.tap(find.byTooltip('Add'));
    await t.pumpAndSettle();
    expect(topOf(t, 'Other'), lessThan(topOf(t, 'screws')));
  });

  testWidgets('blank adds nothing', (t) async {
    await openList(t);
    await add(t, '   ');
    expect(await entries(), isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('suggestions show their aisle and what is on the list', (
    t,
  ) async {
    await seedEntry(db, 'onions', aisleId: 'produce');
    await openList(t);
    await type(t, 'on');
    ListTile tile(String name) =>
        t.widget(find.widgetWithText(ListTile, name).first);
    expect((tile('onions').subtitle! as Text).data, 'Produce');
    expect((tile('onion powder').subtitle! as Text).data, 'Pantry');
    expect(find.text('On list'), findsOneWidget);
  });

  testWidgets('tapping a suggestion adds it and is ready for the next', (
    t,
  ) async {
    await openList(t);
    await type(t, 'mil');
    await t.tap(find.text('milk'));
    await t.pumpAndSettle();
    expect((await entries()).single['name'], 'milk');
    expect(boxText(t), '');
    expect(t.testTextInput.isVisible, isTrue);
    expect(find.text('Dairy & eggs'), findsOneWidget);
  });

  testWidgets('something still on the list is not added twice', (t) async {
    await seedEntry(db, 'Onions', aisleId: 'produce');
    await openList(t);
    await add(t, 'onion');
    expect(find.text('Onions is already on the list'), findsOneWidget);
    expect(await entries(), hasLength(1));

    await type(t, 'oni');
    await t.tap(find.text('onions'));
    await t.pumpAndSettle();
    expect(await entries(), hasLength(1));
    expect(boxText(t), '');
    // The message goes by itself.
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    expect(find.text('Onions is already on the list'), findsNothing);
  });

  testWidgets('something just checked off is added again', (t) async {
    await seedEntry(
      db,
      'milk',
      checkedAt: DateTime.now().subtract(const Duration(minutes: 1)),
    );
    await openList(t);
    await add(t, 'milk');
    expect(await entries(), hasLength(2));
    expect(find.text('milk'), findsOneWidget);
  });

  testWidgets('pepper is the spice and peppers the vegetable', (t) async {
    await openList(t);
    await add(t, 'pepper');
    await add(t, 'peppers');
    expect(topOf(t, 'Produce'), lessThan(topOf(t, 'peppers')));
    expect(topOf(t, 'peppers'), lessThan(topOf(t, 'Pantry')));
    expect(topOf(t, 'Pantry'), lessThan(topOf(t, 'pepper')));
    final remembered = await db
        .collection('pages/groceries/rememberedItems')
        .get();
    expect(remembered.docs, hasLength(2));
  });

  testWidgets('a remembered choice of Other beats the rules', (t) async {
    await db.doc('pages/groceries/rememberedItems/${itemKey('milk')}').set({
      'name': 'milk',
      'aisleId': '',
      'lastUsed': Timestamp.now(),
    });
    await openList(t);
    await add(t, 'milk');
    expect((await entries()).single['aisleId'], '');
  });

  testWidgets('without the aisle rules items go to Other', (t) async {
    await pumpApp(t, signedIn(), db: db, aisleRules: false);
    await open(t, '/list/groceries');
    await add(t, 'milk');
    expect(find.text('Other'), findsOneWidget);
    expect(find.text('milk'), findsOneWidget);
  });

  testWidgets('suggestions fit above a phone keyboard', (t) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    t.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(t.view.reset);
    for (var i = 0; i < 10; i++) {
      await db.doc('pages/groceries/rememberedItems/i-rag $i').set({
        'name': 'rag $i',
        'lastUsed': Timestamp.now(),
      });
    }
    await openList(t);
    await type(t, 'rag');
    expect(t.takeException(), isNull);
  });

  group('with stores', () {
    setUp(() async {
      await seedStore(db, 's1', 'Costco', 1024);
      await seedStore(db, 's2', 'Safeway', 2048);
      // Gives Costco its chip.
      await seedEntry(db, 'milk', aisleId: 'dairy', storeIds: ['s1']);
    });

    Future<void> openAt(WidgetTester t, String store) async {
      await openList(t);
      await t.tap(storeChip(store));
      await t.pumpAndSettle();
    }

    Future<List<Object?>> tagsOf(String name) async => [
      for (final e in await entries())
        if (e['name'] == name) e['storeIds'],
    ];

    testWidgets("adding while filtered tags the item, and it's remembered", (
      t,
    ) async {
      await openAt(t, 'Costco');
      await add(t, 'yogurt');
      expect(await tagsOf('yogurt'), [
        ['s1'],
      ]);
      expect(find.text('yogurt'), findsOneWidget);
      final item = await db
          .doc('pages/groceries/rememberedItems/${itemKey('yogurt')}')
          .get();
      expect(item['storeIds'], ['s1']);
    });

    testWidgets('a remembered item keeps its tags and gains the store', (
      t,
    ) async {
      await seedRemembered(db, 'yogurt', storeIds: ['s2']);
      await openAt(t, 'Costco');
      await add(t, 'yogurt');
      expect(await tagsOf('yogurt'), [
        ['s2', 's1'],
      ]);
    });

    testWidgets('under All, a remembered item gets its tags back', (t) async {
      await seedRemembered(db, 'yogurt', storeIds: ['s2']);
      await openList(t);
      await add(t, 'yogurt');
      expect(await tagsOf('yogurt'), [
        ['s2'],
      ]);
    });

    testWidgets('an item hidden by the filter gains the store instead of a '
        'second entry', (t) async {
      await seedEntry(db, 'bread', storeIds: ['s2']);
      await openAt(t, 'Costco');
      expect(find.text('bread'), findsNothing);
      await add(t, 'Bread');
      expect(await entries(), hasLength(2));
      expect(await tagsOf('bread'), [
        ['s2', 's1'],
      ]);
      expect(find.text('bread'), findsOneWidget);
      expect(
        find.text('bread was already on the list, now also for Costco'),
        findsOneWidget,
      );
    });

    testWidgets('an item already showing is left alone', (t) async {
      await seedEntry(db, 'eggs', aisleId: 'dairy');
      await openAt(t, 'Costco');
      await add(t, 'eggs');
      expect(await tagsOf('eggs'), [null]);
      expect(find.text('eggs is already on the list'), findsOneWidget);
    });

    testWidgets('with the same item on the list twice, one of them showing, '
        'nothing changes', (t) async {
      await seedEntry(db, 'Bread', storeIds: ['s2']);
      await seedEntry(db, 'bread', storeIds: ['s1']);
      await openAt(t, 'Costco');
      await add(t, 'bread');
      expect(await tagsOf('Bread'), [
        ['s2'],
      ]);
      expect(find.text('bread is already on the list'), findsOneWidget);
    });

    testWidgets('suggestions show their stores', (t) async {
      await seedRemembered(
        db,
        'yogurt',
        aisleId: 'dairy',
        storeIds: ['gone', 's2'],
      );
      await openList(t);
      await type(t, 'yog');
      expect(find.text('Dairy & eggs · Safeway'), findsOneWidget);
    });

    testWidgets('the box says which store it adds for', (t) async {
      await openList(t);
      expect(find.text('Add an item'), findsOneWidget);
      await t.tap(storeChip('Costco'));
      await t.pumpAndSettle();
      expect(find.text('Add an item for Costco'), findsOneWidget);
    });
  });
}
