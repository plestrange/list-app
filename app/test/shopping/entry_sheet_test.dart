import 'package:cloud_firestore/cloud_firestore.dart' show FieldValue;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart' show FilterChip, TextField;
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/shopping/add_box.dart';
import 'package:lists/shopping/entry_sheet.dart';
import 'package:lists/shopping/item_key.dart';

import '../folders/helpers.dart';
import '../sharing/helpers.dart';
import 'helpers.dart';

void main() {
  late FakeFirebaseFirestore db;
  setUp(() async {
    db = await memberDb();
    await seedList(db);
    await seedEntry(db, 'milk', aisleId: 'dairy', note: '2 gallons');
  });

  Future<void> openSheet(WidgetTester t, [String name = 'milk']) async {
    await pumpHome(t, db);
    await open(t, '/list/groceries');
    await t.tap(find.text(name));
    await t.pumpAndSettle();
  }

  Future<void> done(WidgetTester t) async {
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
  }

  Future<void> pickAisle(WidgetTester t, String aisle) async {
    await t.tap(find.byKey(EntrySheet.aisleFieldKey));
    await t.pumpAndSettle();
    await t.tap(find.text(aisle).last);
    await t.pumpAndSettle();
  }

  Future<Map<String, Object?>> milk() async =>
      (await entriesOf(db).doc('milk').get()).data()!;

  Future<Map<String, Object?>?> remembered(String name) async =>
      (await db.doc('pages/groceries/rememberedItems/${itemKey(name)}').get())
          .data();

  testWidgets('edits the name and the note', (t) async {
    await openSheet(t);
    await t.enterText(find.byKey(EntrySheet.nameFieldKey), 'oat milk');
    await t.enterText(find.byKey(EntrySheet.noteFieldKey), 'unsweetened');
    await done(t);
    expect(find.text('oat milk'), findsOneWidget);
    expect(find.text('unsweetened'), findsOneWidget);
    expect((await remembered('oat milk'))!.containsKey('aisleId'), isFalse);
  });

  testWidgets('another item opened while the sheet slides away is its own', (
    t,
  ) async {
    await seedEntry(db, 'eggs', aisleId: 'dairy');
    await openSheet(t);
    await t.enterText(find.byKey(EntrySheet.nameFieldKey), 'oat milk');
    await t.tap(find.text('Done'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(find.text('eggs'));
    await t.pumpAndSettle();
    expect(find.byType(EntrySheet), findsOneWidget);
    expect(
      t.widget<TextField>(find.byKey(EntrySheet.nameFieldKey)).controller!.text,
      'eggs',
    );
    await done(t);
    expect((await milk())['name'], 'oat milk');
    expect((await entriesOf(db).doc('eggs').get())['name'], 'eggs');
  });

  testWidgets('swiping the sheet away keeps the edit', (t) async {
    await openSheet(t);
    await t.enterText(find.byKey(EntrySheet.noteFieldKey), 'organic');
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(find.byType(EntrySheet), findsNothing);
    expect(find.text('organic'), findsOneWidget);
  });

  testWidgets('an edit is saved when the app goes to the background', (
    t,
  ) async {
    void to(AppLifecycleState state) =>
        t.binding.handleAppLifecycleStateChanged(state);
    addTearDown(() => to(AppLifecycleState.resumed));
    await openSheet(t);
    await t.enterText(find.byKey(EntrySheet.noteFieldKey), 'the blue one');
    to(AppLifecycleState.inactive);
    to(AppLifecycleState.hidden);
    to(AppLifecycleState.paused);
    await t.pump();
    expect((await milk())['note'], 'the blue one');

    // Back again: changing it to what it was at first is still an edit.
    to(AppLifecycleState.hidden);
    to(AppLifecycleState.inactive);
    to(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(EntrySheet.noteFieldKey), '2 gallons');
    await done(t);
    expect((await milk())['note'], '2 gallons');
  });

  testWidgets('a half-typed name is saved in the background, not remembered', (
    t,
  ) async {
    void to(AppLifecycleState state) =>
        t.binding.handleAppLifecycleStateChanged(state);
    addTearDown(() => to(AppLifecycleState.resumed));
    await openSheet(t);
    await pickAisle(t, 'Pantry');
    await t.enterText(find.byKey(EntrySheet.nameFieldKey), 'oat m');
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      to(s);
    }
    await t.pumpAndSettle();
    expect((await milk())['name'], 'oat m');
    expect((await milk())['aisleId'], 'pantry');
    expect(await remembered('oat m'), isNull);

    await t.enterText(find.byKey(EntrySheet.nameFieldKey), 'oat milk');
    await done(t);
    expect(await remembered('oat m'), isNull);
    expect((await remembered('oat milk'))!['aisleId'], 'pantry');
  });

  testWidgets('Delete then Undo keeps what was typed in the sheet', (t) async {
    await openSheet(t);
    await t.enterText(find.byKey(EntrySheet.nameFieldKey), 'oat milk');
    await t.enterText(find.byKey(EntrySheet.noteFieldKey), 'one');
    await pickAisle(t, 'Pantry');
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(topOf(t, 'Pantry'), lessThan(topOf(t, 'oat milk')));
    expect(find.text('one'), findsOneWidget);
  });

  testWidgets('nothing changed, nothing written', (t) async {
    final before = await milk();
    await openSheet(t);
    await done(t);
    expect(await milk(), before);
    expect(await remembered('milk'), isNull);
  });

  testWidgets('a blank name is not saved', (t) async {
    await openSheet(t);
    await t.enterText(find.byKey(EntrySheet.nameFieldKey), '  ');
    await done(t);
    expect((await milk())['name'], 'milk');
    expect(t.takeException(), isNull);
  });

  testWidgets('choosing an aisle moves the item, and is remembered', (t) async {
    await openSheet(t);
    await pickAisle(t, 'Pantry');
    await done(t);
    expect(topOf(t, 'Pantry'), lessThan(topOf(t, 'milk')));
    expect(find.text('Dairy & eggs'), findsNothing);
    expect((await remembered('milk'))!['aisleId'], 'pantry');

    // Deleted and added again, it goes back there.
    await t.tap(find.text('milk'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(AddBox.fieldKey), 'milk');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('Pantry'), findsOneWidget);
  });

  testWidgets('choosing Other is remembered although a rule matches', (
    t,
  ) async {
    await openSheet(t);
    await pickAisle(t, 'Other');
    await done(t);
    expect((await milk())['aisleId'], '');
    expect((await remembered('milk'))!['aisleId'], '');
  });

  testWidgets('renamed and moved at once: the new name learns the aisle', (
    t,
  ) async {
    await openSheet(t);
    await t.enterText(find.byKey(EntrySheet.nameFieldKey), 'oat milk');
    await pickAisle(t, 'Pantry');
    await done(t);
    expect((await remembered('oat milk'))!['aisleId'], 'pantry');
    expect(await remembered('milk'), isNull);
  });

  testWidgets('an item in an aisle that is gone shows as Other', (t) async {
    await seedEntry(db, 'rags', aisleId: 'gone');
    await openSheet(t, 'rags');
    expect(t.takeException(), isNull);
    await done(t);
    expect(
      (await entriesOf(db).doc('rags').get())['aisleId'],
      'gone',
      reason: 'not touched',
    );
  });

  group('New aisle…', () {
    Future<List<Map<String, Object?>>> aisles() async => [
      for (final d
          in (await db.collection('pages/groceries/aisles').get()).docs)
        {...d.data(), 'id': d.id},
    ];

    /// Chooses New aisle… and gives it [name], or cancels.
    Future<void> newAisle(WidgetTester t, String? name) async {
      await pickAisle(t, 'New aisle…');
      if (name != null) await t.enterText(find.byType(TextField).last, name);
      await t.tap(find.text(name == null ? 'Cancel' : 'Create'));
      await t.pumpAndSettle();
    }

    /// What the closed picker shows.
    void picked(String aisle) => expect(
      find.descendant(
        of: find.byKey(EntrySheet.aisleFieldKey),
        matching: find.text(aisle).hitTestable(),
      ),
      findsOneWidget,
    );

    testWidgets('is last in the picker', (t) async {
      await openSheet(t);
      await t.tap(find.byKey(EntrySheet.aisleFieldKey));
      await t.pumpAndSettle();
      final tops = [
        for (final name in ['Pantry', 'Other', 'New aisle…'])
          t.getTopLeft(find.text(name).last).dy,
      ];
      expect(tops, [...tops]..sort());
    });

    testWidgets('makes the aisle and picks it', (t) async {
      await openSheet(t);
      await newAisle(t, 'Deli');
      picked('Deli');
      await done(t);
      final deli = (await aisles()).singleWhere((a) => a['name'] == 'Deli');
      expect((await milk())['aisleId'], deli['id']);
      expect((await remembered('milk'))!['aisleId'], deli['id']);
      expect(topOf(t, 'Deli'), lessThan(topOf(t, 'milk')));
    });

    for (final (typed, name, id) in [
      ('pantry ', 'Pantry', 'pantry'),
      ('other', 'Other', ''),
    ]) {
      testWidgets('"$typed" picks the one there is', (t) async {
        await openSheet(t);
        await newAisle(t, typed);
        picked(name);
        await done(t);
        expect(await aisles(), hasLength(3));
        expect((await milk())['aisleId'], id);
      });
    }

    testWidgets('cancelled keeps the aisle picked before', (t) async {
      await openSheet(t);
      await pickAisle(t, 'Pantry');
      await newAisle(t, null);
      picked('Pantry');
      await done(t);
      expect((await milk())['aisleId'], 'pantry');
    });

    testWidgets('cancelled on an item whose aisle is gone writes nothing', (
      t,
    ) async {
      await seedEntry(db, 'rags', aisleId: 'gone');
      await openSheet(t, 'rags');
      await newAisle(t, null);
      picked('Other');
      await done(t);
      expect((await entriesOf(db).doc('rags').get())['aisleId'], 'gone');
      expect(await remembered('rags'), isNull);
    });

    testWidgets('makes the first aisle of a list without any', (t) async {
      db = await memberDb();
      await seedList(db, aisles: const []);
      await seedEntry(db, 'milk');
      await openSheet(t);
      await newAisle(t, 'Dairy');
      await done(t);
      expect((await milk())['aisleId'], (await aisles()).single['id']);
    });
  });

  testWidgets('moving pepper leaves peppers alone', (t) async {
    await seedEntry(db, 'peppers', aisleId: 'produce');
    await seedEntry(db, 'pepper', aisleId: 'pantry');
    await openSheet(t, 'pepper');
    await pickAisle(t, 'Dairy & eggs');
    await done(t);
    expect((await remembered('pepper'))!['aisleId'], 'dairy');
    expect(await remembered('peppers'), isNull);
  });

  testWidgets('Delete removes the item, and Undo brings it back', (t) async {
    await openSheet(t);
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(find.text('milk'), findsNothing);
    expect(find.text('Deleted milk'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(find.text('milk'), findsOneWidget);
    expect(find.text('2 gallons'), findsOneWidget);
    expect((await milk())['aisleId'], 'dairy');
  });

  group('Undo on an item the other person added', () {
    setUp(() async {
      await db.doc('pages/groceries').update({
        'sharedWith': ['u2'],
      });
      await entriesOf(db).doc('milk').update({'addedBy': 'u2'});
    });

    testWidgets('keeps who added it', (t) async {
      await openSheet(t);
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect((await milk())['addedBy'], 'u2');
    });

    testWidgets("is mine if they're off the list by then", (t) async {
      await openSheet(t);
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      await db.doc('pages/groceries').update({'sharedWith': <String>[]});
      await t.pumpAndSettle();
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect((await milk())['addedBy'], uid);
    });
  });

  testWidgets('the Deleted bar goes by itself', (t) async {
    await openSheet(t);
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    expect(find.text('Deleted milk'), findsNothing);
  });

  testWidgets("the aisle picker follows the list's aisle order", (t) async {
    await db.doc('pages/groceries').update({
      'defaultAisleOrder': ['pantry', 'dairy', 'produce'],
    });
    await openSheet(t);
    await t.tap(find.byKey(EntrySheet.aisleFieldKey));
    await t.pumpAndSettle();
    final tops = [
      for (final name in ['Pantry', 'Dairy & eggs', 'Produce', 'Other'])
        t.getTopLeft(find.text(name).last).dy,
    ];
    expect(tops, [...tops]..sort());
    expect(tops.toSet(), hasLength(4));
  });

  testWidgets('with no stores there is no stores section', (t) async {
    await openSheet(t);
    expect(find.text('Stores'), findsNothing);
    expect(find.text('Any store'), findsNothing);
  });

  group('stores', () {
    setUp(() async {
      await seedStore(db, 's1', 'Costco', 1024);
      await seedStore(db, 's2', 'Safeway', 2048);
      await seedEntry(db, 'milk', aisleId: 'dairy', storeIds: ['s1', 'gone']);
    });

    Future<void> tapStore(WidgetTester t, String name) async {
      final chip = find.widgetWithText(FilterChip, name);
      await t.ensureVisible(chip);
      await t.tap(chip);
      await t.pumpAndSettle();
    }

    testWidgets('tapping stores tags and untags, and is remembered', (t) async {
      await seedRemembered(db, 'milk', aisleId: 'dairy', storeIds: ['s1']);
      await openSheet(t);
      await tapStore(t, 'Safeway');
      await tapStore(t, 'Costco');
      await done(t);
      expect((await milk())['storeIds'], ['gone', 's2']);
      final item = await remembered('milk');
      expect(item!['storeIds'], ['s2']);
      expect(item['aisleId'], 'dairy');
    });

    testWidgets('a tag the other phone added meanwhile stays', (t) async {
      await openSheet(t);
      await entriesOf(db).doc('milk').update({
        'storeIds': ['s1', 'gone', 's3'],
      });
      await tapStore(t, 'Safeway');
      await done(t);
      expect((await milk())['storeIds'], ['s1', 'gone', 's3', 's2']);
    });

    testWidgets('on and off again writes nothing', (t) async {
      final before = await milk();
      await openSheet(t);
      await tapStore(t, 'Safeway');
      await tapStore(t, 'Safeway');
      await done(t);
      expect(await milk(), before);
      expect(await remembered('milk'), isNull);
    });

    testWidgets('renaming remembers the tags under the new name', (t) async {
      await seedRemembered(db, 'milk', storeIds: ['s2']);
      await openSheet(t);
      await t.enterText(find.byKey(EntrySheet.nameFieldKey), 'oat milk');
      await done(t);
      expect((await remembered('oat milk'))!['storeIds'], ['s1', 'gone']);
      expect((await remembered('milk'))!['storeIds'], ['s2']);
    });

    testWidgets('a new name already remembered keeps its stores too', (
      t,
    ) async {
      await seedRemembered(db, 'oat milk', storeIds: ['s2']);
      await openSheet(t);
      await t.enterText(find.byKey(EntrySheet.nameFieldKey), 'oat milk');
      await done(t);
      expect((await remembered('oat milk'))!['storeIds'], ['s2', 's1', 'gone']);
    });

    testWidgets("renamed and untagged at once: the new name learns what's "
        'left', (t) async {
      await openSheet(t);
      await t.enterText(find.byKey(EntrySheet.nameFieldKey), 'oat milk');
      await tapStore(t, 'Costco');
      await done(t);
      expect((await remembered('oat milk'))!['storeIds'], ['gone']);
    });

    testWidgets('a new spelling of the same item remembers only what changed', (
      t,
    ) async {
      await seedRemembered(db, 'milk', storeIds: ['s2']);
      await openSheet(t);
      await t.enterText(find.byKey(EntrySheet.nameFieldKey), 'Milk');
      await done(t);
      expect((await remembered('milk'))!['name'], 'Milk');
      expect((await remembered('milk'))!['storeIds'], ['s2']);
    });

    testWidgets('tags are saved when the app goes to the background, and '
        'remembered on close', (t) async {
      await openSheet(t);
      await tapStore(t, 'Safeway');
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        t.binding.handleAppLifecycleStateChanged(state);
      }
      await t.pump();
      expect((await milk())['storeIds'], ['s1', 'gone', 's2']);
      expect(await remembered('milk'), isNull);
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(state);
      }
      await t.pumpAndSettle();
      await done(t);
      expect((await remembered('milk'))!['storeIds'], ['s2']);
    });

    testWidgets('Delete then Undo keeps the tags shown in the sheet', (
      t,
    ) async {
      await openSheet(t);
      await tapStore(t, 'Safeway');
      await t.ensureVisible(find.text('Delete'));
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect((await milk())['storeIds'], ['s1', 'gone', 's2']);
    });

    testWidgets('with no store chosen it says Any store', (t) async {
      await openSheet(t);
      expect(find.text('Any store'), findsNothing);
      await tapStore(t, 'Costco'); // leaves only the deleted store's tag
      expect(find.text('Any store'), findsOneWidget);
    });
  });

  group('who added it:', () {
    final added = find.textContaining('Added by');

    testWidgets('on a shared list, the other person or me, and when', (
      t,
    ) async {
      await seedSam(db);
      await seedList(db, sharedWith: [sam]);
      final on27 = DateTime(2026, 12, 27, 23, 59);
      await seedEntry(db, 'tea', addedBy: sam, createdAt: on27);
      await seedEntry(db, 'rice', createdAt: on27);
      await openSheet(t, 'tea');
      expect(find.text('Added by Sam, 27 Dec'), findsOneWidget);
      await done(t);
      await t.tap(find.text('rice'));
      await t.pumpAndSettle();
      expect(find.text('Added by you, 27 Dec'), findsOneWidget);
    });

    testWidgets('without the date while that is on its way', (t) async {
      await seedSam(db);
      await seedList(db, sharedWith: [sam]);
      await entriesOf(db)
          .doc('milk')
          .update({'addedBy': sam, 'createdAt': FieldValue.delete()});
      await openSheet(t);
      expect(find.text('Added by Sam'), findsOneWidget);
    });

    testWidgets('not on a private list', (t) async {
      await seedSam(db);
      await openSheet(t);
      expect(find.text('Done'), findsOneWidget);
      expect(added, findsNothing);
    });
  });
}
