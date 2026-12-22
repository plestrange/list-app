import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/folder_repository.dart';
import 'package:lists/data/models.dart';
import 'package:lists/data/page_repository.dart';
import 'package:lists/folders/folder_list.dart';

import 'helpers.dart';

/// Drags in small steps, as a finger does, so the list reorders one slot at a
/// time instead of jumping.
Future<void> _dragDown(WidgetTester tester, Finder handle, double dy) async {
  final gesture = await tester.startGesture(tester.getCenter(handle));
  for (var moved = 0.0; moved < dy; moved += 5) {
    await gesture.moveBy(const Offset(0, 5));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

double _y(WidgetTester t, String text) => t.getTopLeft(find.text(text)).dy;

void main() {
  testWidgets('home lists folders in position order, then Unfiled with its '
      'page count', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Recipes', 2048);
    await seedFolder(db, 'b', 'Work', 1024);
    await seedPage(db, 'p1', 'One', folderId: 'a', position: 1024);
    await seedPage(db, 'p2', 'Two', folderId: 'a', position: 2048);
    await seedPage(db, 'p3', 'Loose', folderId: null, position: 1024);
    await seedPage(db, 'p4', 'Orphan', folderId: 'gone', position: 1024);
    await pumpHome(tester, db);

    expect(_y(tester, 'Work'), lessThan(_y(tester, 'Recipes')));
    expect(_y(tester, 'Recipes'), lessThan(_y(tester, 'Unfiled')));
    // Recipes has two; Unfiled has Loose plus Orphan (its folder is gone);
    // Work has none.
    expect(find.text('2 pages'), findsNWidgets(2));
    expect(find.text('0 pages'), findsOneWidget);
  });

  testWidgets('trashed pages are not listed or counted', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Recipes', 1024);
    await seedPage(db, 'p1', 'Live', folderId: 'a', position: 1024);
    await seedPage(
      db,
      'p2',
      'Gone',
      folderId: 'a',
      position: 2048,
      trashed: true,
    );
    await pumpHome(tester, db);
    expect(find.text('1 page'), findsOneWidget);
    await tester.tap(find.text('Recipes'));
    await tester.pumpAndSettle();
    expect(find.text('Live'), findsOneWidget);
    expect(find.text('Gone'), findsNothing);
  });

  testWidgets('shopping and recipe pages are not listed, counted or found '
      'by search', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Recipes', 1024);
    await seedPage(db, 'p1', 'Live soup', folderId: 'a', position: 1024);
    await seedPage(db, 'p2', 'Groceries soup', folderId: 'a', position: 2048);
    await seedPage(db, 'p3', 'Stew soup', folderId: null, position: 1024);
    await db.collection('pages').doc('p2').update({'kind': 'shopping'});
    await db.collection('pages').doc('p3').update({'kind': 'recipe'});
    await pumpHome(tester, db);
    expect(find.text('1 page'), findsOneWidget); // Recipes
    expect(find.text('0 pages'), findsOneWidget); // Unfiled
    await tester.tap(find.text('Recipes'));
    await tester.pumpAndSettle();
    expect(find.text('Live soup'), findsOneWidget);
    expect(find.text('Groceries soup'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'soup');
    await tester.pumpAndSettle();
    expect(find.text('Live soup'), findsOneWidget);
    expect(find.text('Groceries soup'), findsNothing);
    expect(find.text('Stew soup'), findsNothing);
  });

  testWidgets('New folder adds it at the end', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Recipes', 1024);
    await pumpHome(tester, db);
    await tester.tap(find.byTooltip('New folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Travel');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(_y(tester, 'Travel'), greaterThan(_y(tester, 'Recipes')));
    final docs = await db.collection('folders').get();
    final travel = docs.docs.firstWhere((d) => d['name'] == 'Travel');
    expect(travel['position'], 2048);
  });

  testWidgets('dragging a folder to the top saves one position', (
    tester,
  ) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Alpha', 1024);
    await seedFolder(db, 'b', 'Beta', 2048);
    await seedFolder(db, 'c', 'Gamma', 3072);
    await pumpHome(tester, db);
    final handle = find.byIcon(Icons.drag_handle).at(2);
    await tester.drag(handle, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(_y(tester, 'Gamma'), lessThan(_y(tester, 'Alpha')));
    expect((await db.doc('folders/c').get())['position'], 0);
    expect((await db.doc('folders/a').get())['position'], 1024);
    expect((await db.doc('folders/b').get())['position'], 2048);
  });

  testWidgets('dragging a folder downward saves one position between its '
      'new neighbours', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Alpha', 1024);
    await seedFolder(db, 'b', 'Beta', 2048);
    await seedFolder(db, 'c', 'Gamma', 3072);
    await pumpHome(tester, db);
    await _dragDown(tester, find.byIcon(Icons.drag_handle).at(0), 80);
    await tester.pumpAndSettle();
    expect(_y(tester, 'Beta'), lessThan(_y(tester, 'Alpha')));
    expect(_y(tester, 'Alpha'), lessThan(_y(tester, 'Gamma')));
    expect((await db.doc('folders/a').get())['position'], 2560);
    expect((await db.doc('folders/b').get())['position'], 2048);
    expect((await db.doc('folders/c').get())['position'], 3072);
  });

  testWidgets('dragging a page downward in manual mode saves its folderPos '
      'between its new neighbours and leaves updatedAt alone', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Recipes', 1024);
    await seedPage(db, 'p1', 'One', folderId: 'f', position: 1024);
    await seedPage(db, 'p2', 'Two', folderId: 'f', position: 2048);
    await seedPage(db, 'p3', 'Three', folderId: 'f', position: 3072);
    await pumpHome(tester, db);
    await tester.tap(find.text('Recipes'));
    await tester.pumpAndSettle();
    await _dragDown(tester, find.byIcon(Icons.drag_handle).at(0), 80);
    await tester.pumpAndSettle();
    expect(_y(tester, 'Two'), lessThan(_y(tester, 'One')));
    expect(_y(tester, 'One'), lessThan(_y(tester, 'Three')));
    Future<Map<String, Object?>> place(String id) async =>
        ((await db.doc('pages/$id').get())['folderPos'] as Map)[uid]
            as Map<String, Object?>;
    expect((await place('p1'))['position'], 2560);
    expect((await place('p1'))['folderId'], 'f');
    expect((await place('p2'))['position'], 2048);
    expect((await place('p3'))['position'], 3072);
    expect(
      (await db.doc('pages/p1').get())['updatedAt'],
      Timestamp.fromDate(DateTime(2026, 1, 1)),
    );
  });

  testWidgets('rename and sort mode are saved; Unfiled\'s sort goes to '
      'users.views.unfiled.sort', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Recipes', 1024);
    await pumpHome(tester, db);
    await tester.tap(find.text('Recipes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Folder menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Dinners');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect((await db.doc('folders/a').get())['name'], 'Dinners');

    await tester.tap(find.byTooltip('Folder menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sort'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Title'));
    await tester.pumpAndSettle();
    expect((await db.doc('folders/a').get())['sortMode'], 'title');

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unfiled'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Folder menu'));
    await tester.pumpAndSettle();
    expect(find.text('Rename'), findsNothing);
    expect(find.text('Delete'), findsNothing);
    await tester.tap(find.text('Sort'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last updated'));
    await tester.pumpAndSettle();
    final user = await db.doc('users/$uid').get();
    expect(user['views']['unfiled']['sort'], 'updated');
  });

  testWidgets('delete folder asks first, moves its pages to Unfiled, and Undo '
      'restores folder and pages', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Recipes', 1024);
    await seedPage(db, 'p1', 'Soup', folderId: 'a', position: 1024);
    await pumpHome(tester, db);
    await tester.tap(find.text('Recipes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Folder menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(
      find.text('Delete Recipes? Its pages move to Unfiled.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((await db.doc('folders/a').get()).exists, isTrue);

    await tester.tap(find.byTooltip('Folder menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect((await db.doc('folders/a').get()).exists, isFalse);
    expect(
      (await db.doc('pages/p1').get())['folderPos'][uid]['folderId'],
      isNull,
    );
    expect(find.text('Folder deleted'), findsOneWidget);
    expect(find.text('1 page'), findsOneWidget); // Unfiled

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect((await db.doc('folders/a').get())['name'], 'Recipes');
    expect((await db.doc('pages/p1').get())['folderPos'][uid]['folderId'], 'a');
    expect(find.text('Recipes'), findsOneWidget);
  });

  testWidgets('a folder sorted by updated puts a pending page (null '
      'updatedAt) first', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Recipes', 1024, sortMode: 'updated');
    await seedPage(db, 'p1', 'Older', folderId: 'a', position: 1024);
    await seedPage(
      db,
      'p2',
      'Newer',
      folderId: 'a',
      position: 2048,
      updatedAt: DateTime(2026, 3, 1),
    );
    await seedPage(
      db,
      'p3',
      'Pending',
      folderId: 'a',
      position: 3072,
      pending: true,
    );
    await pumpHome(tester, db);
    await tester.tap(find.text('Recipes'));
    await tester.pumpAndSettle();
    expect(_y(tester, 'Pending'), lessThan(_y(tester, 'Newer')));
    expect(_y(tester, 'Newer'), lessThan(_y(tester, 'Older')));
    expect(find.byIcon(Icons.drag_handle), findsNothing);
  });

  test('reorderPages respaces the group when the gap has run out, keeping '
      'the new order', () async {
    final db = FakeFirebaseFirestore();
    final repo = PageRepository(db);
    Future<Page> page(String id, double pos) async {
      await seedPage(db, id, id, folderId: 'f', position: pos);
      return Page.fromSnapshot(await db.doc('pages/$id').get());
    }

    // a and b are adjacent doubles: nothing fits between them.
    const a = 1.0;
    final b = a + 1e-12;
    final ordered = [
      await page('a', a),
      await page('b', b),
      await page('c', 5),
    ];
    // Move c between a and b: from 2 to 1.
    await reorderPages(repo, uid, ordered, 2, 1);
    Future<double> pos(String id) async =>
        (await db.doc('pages/$id').get())['folderPos'][uid]['position']
            as double;
    expect(await pos('a'), 1024);
    expect(await pos('c'), 2048);
    expect(await pos('b'), 3072);
  });

  test('reorderFolders sets one position', () async {
    final db = FakeFirebaseFirestore();
    await seedFolder(db, 'a', 'A', 1024);
    await seedFolder(db, 'b', 'B', 2048);
    final repo = FolderRepository(db);
    final ordered = [
      for (final id in ['a', 'b'])
        Folder.fromSnapshot(await db.doc('folders/$id').get()),
    ];
    await reorderFolders(repo, ordered, 1, 0);
    expect((await db.doc('folders/b').get())['position'], 0);
    expect((await db.doc('folders/a').get())['position'], 1024);
  });
}
