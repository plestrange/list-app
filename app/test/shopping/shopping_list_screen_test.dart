import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/notes/note_screen.dart';
import 'package:lists/shopping/shopping_list_screen.dart';

import '../fake_auth.dart';
import '../folders/helpers.dart';
import '../notes/helpers.dart' show seedNote;
import 'helpers.dart';

void main() {
  late FakeFirebaseFirestore db;
  setUp(() async {
    db = await memberDb();
    await seedList(db);
  });

  Future<void> openList(WidgetTester t) async {
    await pumpHome(t, db);
    await open(t, '/list/groceries');
  }

  testWidgets('items show under their aisles, with their notes', (t) async {
    await seedEntry(db, 'milk', aisleId: 'dairy', note: '2 gallons');
    await seedEntry(db, 'Eggs', aisleId: 'dairy');
    await seedEntry(db, 'onions', aisleId: 'produce');
    await seedEntry(db, 'screws');
    await openList(t);

    expect(find.text('Groceries'), findsOneWidget);
    final shown = [
      'Produce',
      'onions',
      'Dairy & eggs',
      'Eggs',
      'milk',
      '2 gallons',
      'Other',
      'screws',
    ];
    final tops = [for (final s in shown) topOf(t, s)];
    expect(tops, [...tops]..sort());
    expect(find.text('Pantry'), findsNothing);
  });

  testWidgets('an empty list says so', (t) async {
    await openList(t);
    expect(find.text('Nothing to buy'), findsOneWidget);
  });

  testWidgets('an unknown list says so', (t) async {
    await pumpHome(t, db);
    await open(t, '/list/nope');
    expect(find.text('List not found'), findsOneWidget);
  });

  testWidgets('without the aisle rules the list still shows', (t) async {
    await seedEntry(db, 'milk', aisleId: 'dairy');
    await pumpApp(t, signedIn(), db: db, aisleRules: false);
    await open(t, '/list/groceries');
    expect(find.text('milk'), findsOneWidget);
  });

  testWidgets('the menu renames the list', (t) async {
    await openList(t);
    await t.tap(find.byTooltip('List menu'));
    await t.pumpAndSettle();
    await t.tap(find.text('Rename'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'Food');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Food'), findsOneWidget);
  });

  testWidgets('the menu moves the list to a folder', (t) async {
    await seedFolder(db, 'f1', 'Home', 1024);
    await openList(t);
    await t.tap(find.byTooltip('List menu'));
    await t.pumpAndSettle();
    await t.tap(find.text('Move to folder'));
    await t.pumpAndSettle();
    await t.tap(find.text('Home').last);
    await t.pumpAndSettle();
    final page = await db.collection('pages').doc('groceries').get();
    expect((page['folderPos'] as Map)[uid]['folderId'], 'f1');
  });

  testWidgets('the menu deletes the list, with Undo', (t) async {
    await openList(t);
    await t.tap(find.byTooltip('List menu'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(find.byType(ShoppingListScreen), findsNothing);
    expect(find.text('Moved to Trash'), findsOneWidget);
    expect(find.text('Groceries'), findsNothing);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(find.text('Groceries'), findsOneWidget);
  });

  testWidgets('opening a list deletes entries checked over a day ago', (
    t,
  ) async {
    final now = DateTime.now();
    await seedEntry(
      db,
      'old',
      checkedAt: now.subtract(const Duration(days: 2)),
    );
    await seedEntry(
      db,
      'recent',
      checkedAt: now.subtract(const Duration(hours: 1)),
    );
    await openList(t);
    final left = await entriesOf(db).get();
    expect([for (final d in left.docs) d.id], ['recent']);
    expect(find.text('recent'), findsNothing);
  });

  testWidgets("a list's card opens the list, a note's the note", (t) async {
    await seedNote(db, 'n1', title: 'Ideas');
    await pumpHome(t, db);
    await t.tap(find.text('Groceries'));
    await t.pumpAndSettle();
    expect(find.byType(ShoppingListScreen), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Ideas'));
    await t.pumpAndSettle();
    expect(find.byType(NoteScreen), findsOneWidget);
  });

  testWidgets("a list's search result opens the list", (t) async {
    await pumpHome(t, db);
    await open(t, '/search');
    await t.enterText(find.byType(TextField), 'groc');
    await t.pumpAndSettle();
    await t.tap(find.text('Groceries'));
    await t.pumpAndSettle();
    expect(find.byType(ShoppingListScreen), findsOneWidget);
  });
}
