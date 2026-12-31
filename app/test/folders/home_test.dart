import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/folder_repository.dart';
import 'package:lists/data/models.dart';
import 'package:lists/data/page_repository.dart';
import 'package:lists/folders/folder_list.dart';
import 'package:lists/home/collapsed_sections.dart';
import 'package:lists/home/home_sections.dart';
import 'package:lists/home/home_tab.dart';
import 'package:lists/home/page_card.dart';
import 'package:lists/shopping/list_providers.dart';
import 'package:lists/shopping/shopping_list_screen.dart';

import '../fake_auth.dart';

import '../shopping/helpers.dart' show entriesOf, seedEntry, seedList;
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

/// A store whose read never answers, like a stalled device read.
class _NeverStore implements CollapsedStore {
  @override
  Future<Set<String>> read() => Completer<Set<String>>().future;

  @override
  Future<void> write(Set<String> ids) async {}
}

/// A store whose first read waits until [answer] is called.
class _SlowStore extends MemoryCollapsedStore {
  _SlowStore(super.initial);

  final _gate = Completer<void>();
  bool _first = true;

  void answer() => _gate.complete();

  @override
  Future<Set<String>> read() async {
    if (_first) {
      _first = false;
      await _gate.future;
    }
    return super.read();
  }
}

/// The scrolling list of sections (the side rail scrolls too).
final _pageList = find
    .descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable),
    )
    .first;

Finder _section(String id) => find.byKey(ValueKey('section-$id'));

Finder _menuOf(String id) =>
    find.descendant(of: _section(id), matching: find.byTooltip('Section menu'));

Future<void> _menu(WidgetTester tester, String id, String item) async {
  await tester.tap(_menuOf(id));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item).last);
  await tester.pumpAndSettle();
}

Future<void> _openReorder(WidgetTester tester) async {
  await tester.tap(_menuOf('a'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Reorder folders'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('home shows folder sections in position order, then Unfiled, '
      'each with its count', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Recipes', 2048);
    await seedFolder(db, 'b', 'Work', 1024);
    await seedPage(db, 'p1', 'One', folderId: 'a', position: 1024);
    await seedPage(db, 'p2', 'Two', folderId: 'a', position: 2048);
    await seedPage(db, 'p3', 'Loose', folderId: null, position: 1024);
    await seedPage(db, 'p4', 'Orphan', folderId: 'gone', position: 1024);
    await pumpHome(tester, db);

    expect(_y(tester, 'Work'), lessThan(_y(tester, 'Recipes')));
    expect(_y(tester, 'Recipes'), lessThan(_y(tester, 'One')));
    expect(_y(tester, 'One'), lessThan(_y(tester, 'Unfiled')));
    expect(_y(tester, 'Unfiled'), lessThan(_y(tester, 'Loose')));
    // Recipes has two; Unfiled has Loose plus Orphan (its folder is gone);
    // Work has none.
    expect(find.text('2 pages'), findsNWidgets(2));
    expect(find.text('0 pages'), findsOneWidget);
    expect(find.text('Orphan'), findsOneWidget);
  });

  testWidgets('cards in a section follow its sort mode', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Recipes', 1024, sortMode: 'title');
    await seedPage(db, 'p1', 'Zucchini', folderId: 'a', position: 1024);
    await seedPage(db, 'p2', 'apple', folderId: 'a', position: 2048);
    await pumpHome(tester, db);
    final apple = tester.getTopLeft(find.text('apple'));
    final zucchini = tester.getTopLeft(find.text('Zucchini'));
    expect(apple.dx, lessThan(zucchini.dx)); // first column, then second
  });

  testWidgets('trashed pages are not shown or counted', (tester) async {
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
    expect(find.text('Live'), findsOneWidget);
    expect(find.text('Gone'), findsNothing);
  });

  testWidgets('pages this version can\'t show are not shown, counted or found '
      'by search', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Recipes', 1024);
    await seedPage(db, 'p1', 'Live soup', folderId: 'a', position: 1024);
    await seedPage(db, 'p2', 'Groceries soup', folderId: 'a', position: 2048);
    await seedPage(db, 'p3', 'Stew soup', folderId: null, position: 1024);
    await db.collection('pages').doc('p2').update({'kind': 'pantry'});
    await db.collection('pages').doc('p3').update({'kind': 'recipe'});
    await pumpHome(tester, db);
    expect(find.text('1 page'), findsOneWidget); // Recipes
    expect(find.text('0 pages'), findsOneWidget); // Unfiled
    expect(find.text('Live soup'), findsOneWidget);
    expect(find.text('Groceries soup'), findsNothing);
    expect(find.text('Stew soup'), findsNothing);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'soup');
    await tester.pumpAndSettle();
    expect(find.text('Live soup'), findsOneWidget);
    expect(find.text('Groceries soup'), findsNothing);
    expect(find.text('Stew soup'), findsNothing);
  });

  testWidgets('tapping a section header collapses it and remembers; tapping '
      'again expands', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Recipes', 1024);
    await seedPage(db, 'p1', 'Soup', folderId: 'f', position: 1024);
    final store = MemoryCollapsedStore();
    await pumpApp(tester, signedIn(), db: db, collapsed: store);
    expect(find.text('Soup'), findsOneWidget);
    expect(find.byTooltip('Collapse'), findsNWidgets(2));

    await tester.tap(find.text('Recipes'));
    await tester.pumpAndSettle();
    expect(find.text('Soup'), findsNothing);
    expect(find.text('1 page'), findsOneWidget); // count still shown
    expect(await store.read(), {'f'});

    await tester.tap(find.text('Recipes'));
    await tester.pumpAndSettle();
    expect(find.text('Soup'), findsOneWidget);
    expect(await store.read(), <String>{});
  });

  testWidgets('a section collapsed earlier starts collapsed', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Recipes', 1024);
    await seedPage(db, 'p1', 'Soup', folderId: 'f', position: 1024);
    await pumpApp(
      tester,
      signedIn(),
      db: db,
      collapsed: MemoryCollapsedStore({'f'}),
    );
    expect(find.text('Soup'), findsNothing);
    expect(find.byTooltip('Expand'), findsOneWidget);
  });

  testWidgets('a stale collapsed ID is ignored and a missing folder\'s pages '
      'show in Unfiled', (tester) async {
    final db = await memberDb();
    await seedPage(db, 'p1', 'Orphan', folderId: 'gone', position: 1024);
    await pumpApp(
      tester,
      signedIn(),
      db: db,
      collapsed: MemoryCollapsedStore({'gone'}),
    );
    expect(find.text('Orphan'), findsOneWidget);
  });

  testWidgets('an expanded empty folder says Nothing here yet', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Recipes', 1024);
    await seedPage(db, 'p1', 'Loose', folderId: null, position: 1024);
    await pumpHome(tester, db);
    expect(find.text('Nothing here yet'), findsOneWidget);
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

  testWidgets('Reorder folders: dragging a folder to the top saves one '
      'position', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Alpha', 1024);
    await seedFolder(db, 'b', 'Beta', 2048);
    await seedFolder(db, 'c', 'Gamma', 3072);
    await pumpHome(tester, db);
    await _openReorder(tester);
    final handle = find.byIcon(Icons.drag_handle).at(2);
    await tester.drag(handle, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect((await db.doc('folders/c').get())['position'], 0);
    expect((await db.doc('folders/a').get())['position'], 1024);
    expect((await db.doc('folders/b').get())['position'], 2048);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(_y(tester, 'Gamma'), lessThan(_y(tester, 'Alpha')));
  });

  testWidgets('Reorder folders: dragging a folder downward saves one position '
      'between its new neighbours', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Alpha', 1024);
    await seedFolder(db, 'b', 'Beta', 2048);
    await seedFolder(db, 'c', 'Gamma', 3072);
    await pumpHome(tester, db);
    await _openReorder(tester);
    await _dragDown(tester, find.byIcon(Icons.drag_handle).at(0), 80);
    await tester.pumpAndSettle();
    expect((await db.doc('folders/a').get())['position'], 2560);
    expect((await db.doc('folders/b').get())['position'], 2048);
    expect((await db.doc('folders/c').get())['position'], 3072);
  });

  testWidgets('section menu Rename and Sort are saved; Unfiled\'s sort goes '
      'to users.views.unfiled.sort', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Recipes', 1024);
    await pumpHome(tester, db);
    await _menu(tester, 'a', 'Rename');
    await tester.enterText(find.byType(TextField), 'Dinners');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect((await db.doc('folders/a').get())['name'], 'Dinners');
    expect(find.text('Dinners'), findsOneWidget);

    await _menu(tester, 'a', 'Sort');
    await tester.tap(find.text('Title'));
    await tester.pumpAndSettle();
    expect((await db.doc('folders/a').get())['sortMode'], 'title');

    await tester.tap(_menuOf('unfiled'));
    await tester.pumpAndSettle();
    expect(find.text('Rename'), findsNothing);
    expect(find.text('Delete'), findsNothing);
    expect(find.text('Reorder folders'), findsOneWidget);
    await tester.tap(find.text('Sort'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last updated'));
    await tester.pumpAndSettle();
    final user = await db.doc('users/$uid').get();
    expect(user['views']['unfiled']['sort'], 'updated');
  });

  testWidgets('the Folder deleted bar goes by itself', (t) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Recipes', 1024);
    await pumpHome(t, db);
    await _menu(t, 'a', 'Delete');
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await t.pumpAndSettle();
    expect(find.text('Folder deleted'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    expect(find.text('Folder deleted'), findsNothing);
  });

  testWidgets('section menu Delete asks first, moves its pages to Unfiled, '
      'and Undo restores folder and pages', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Recipes', 1024);
    await seedPage(db, 'p1', 'Soup', folderId: 'a', position: 1024);
    await pumpHome(tester, db);
    await _menu(tester, 'a', 'Delete');
    expect(
      find.text('Delete Recipes? Its pages move to Unfiled.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((await db.doc('folders/a').get()).exists, isTrue);

    await _menu(tester, 'a', 'Delete');
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect((await db.doc('folders/a').get()).exists, isFalse);
    expect(
      (await db.doc('pages/p1').get())['folderPos'][uid]['folderId'],
      isNull,
    );
    expect(find.text('Folder deleted'), findsOneWidget);
    expect(find.text('1 page'), findsOneWidget); // Unfiled
    expect(find.text('Soup'), findsOneWidget); // still on home, in Unfiled

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect((await db.doc('folders/a').get())['name'], 'Recipes');
    expect((await db.doc('pages/p1').get())['folderPos'][uid]['folderId'], 'a');
    expect(find.text('Recipes'), findsOneWidget);
  });

  testWidgets('section menu New note creates it at the end of that folder and '
      'opens it for editing', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Recipes', 1024);
    await seedPage(db, 'p1', 'Soup', folderId: 'a', position: 1024);
    await pumpHome(tester, db);
    await _menu(tester, 'a', 'New note');
    final created = (await db.collection('pages').get()).docs.singleWhere(
      (d) => d.id != 'p1',
    );
    expect((created['folderPos'] as Map)[uid], {
      'folderId': 'a',
      'position': 2048,
    });
    expect(find.byTooltip('Done'), findsOneWidget);
  });

  testWidgets('section menu Delete also moves a page this version can\'t show, '
      'and Undo puts it back', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Recipes', 1024);
    await seedPage(db, 'hidden', 'Stew', folderId: 'a', position: 1024);
    await db.doc('pages/hidden').update({'kind': 'recipe'});
    await pumpHome(tester, db);
    await _menu(tester, 'a', 'Delete');
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    Future<Object?> folderOfHidden() async =>
        (await db.doc('pages/hidden').get())['folderPos'][uid]['folderId'];
    expect(await folderOfHidden(), isNull);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(await folderOfHidden(), 'a');
  });

  for (final (where, folderId) in [('menu', 'a'), ('button', null)]) {
    testWidgets('a new note ($where) goes after a page this version can\'t '
        'show', (tester) async {
      final db = await memberDb();
      await seedFolder(db, 'a', 'Recipes', 1024);
      await seedPage(db, 'p1', 'Soup', folderId: folderId, position: 1024);
      await seedPage(db, 'hidden', 'Stew', folderId: folderId, position: 4096);
      await db.doc('pages/hidden').update({'kind': 'recipe'});
      await pumpHome(tester, db);
      if (where == 'menu') {
        await _menu(tester, 'a', 'New note');
      } else {
        await tapNew(tester, 'New note');
      }
      final created = (await db.collection('pages').get()).docs.singleWhere(
        (d) => d.id != 'p1' && d.id != 'hidden',
      );
      expect((created['folderPos'] as Map)[uid], {
        'folderId': folderId,
        'position': 5120,
      });
    });
  }

  testWidgets('home New note creates it in Unfiled', (tester) async {
    final db = await memberDb();
    await seedPage(db, 'p1', 'Loose', folderId: null, position: 1024);
    await pumpHome(tester, db);
    await tapNew(tester, 'New note');
    final created = (await db.collection('pages').get()).docs.singleWhere(
      (d) => d.id != 'p1',
    );
    expect((created['folderPos'] as Map)[uid], {
      'folderId': null,
      'position': 2048,
    });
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
    // Two per row: Pending, Newer on the first row; Older below.
    expect(
      tester.getTopLeft(find.text('Pending')).dx,
      lessThan(tester.getTopLeft(find.text('Newer')).dx),
    );
    expect(_y(tester, 'Newer'), lessThan(_y(tester, 'Older')));
  });

  testWidgets('dragging a card onto a later card saves its folderPos between '
      'that card and the next, leaving updatedAt alone', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Recipes', 1024);
    await seedPage(db, 'p1', 'One', folderId: 'f', position: 1024);
    await seedPage(db, 'p2', 'Two', folderId: 'f', position: 2048);
    await seedPage(db, 'p3', 'Three', folderId: 'f', position: 3072);
    await pumpHome(tester, db);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('One')),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveTo(tester.getCenter(find.text('Two').first));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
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

  testWidgets('dropping a card on itself or outside any card writes nothing', (
    tester,
  ) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Recipes', 1024);
    await seedPage(db, 'p1', 'One', folderId: 'f', position: 1024);
    await seedPage(db, 'p2', 'Two', folderId: 'f', position: 2048);
    await pumpHome(tester, db);
    Future<void> dragTo(Offset to) async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('One')),
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await gesture.moveTo(to);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await dragTo(tester.getCenter(find.text('One')) + const Offset(4, 4));
    await dragTo(tester.getCenter(find.text('Recipes')));
    expect(
      (await db.doc('pages/p1').get())['folderPos'][uid]['position'],
      1024,
    );
    expect(
      (await db.doc('pages/p2').get())['folderPos'][uid]['position'],
      2048,
    );
  });

  testWidgets('cards in a title-sorted section can\'t be dragged', (
    tester,
  ) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Recipes', 1024, sortMode: 'title');
    await seedPage(db, 'p1', 'One', folderId: 'f', position: 1024);
    await pumpHome(tester, db);
    expect(find.byType(LongPressDraggable<String>), findsNothing);
  });

  testWidgets('holding a dragged card at the bottom edge scrolls the list', (
    tester,
  ) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Recipes', 1024);
    for (var i = 0; i < 60; i++) {
      await seedPage(
        db,
        'p$i',
        'Card $i',
        folderId: 'f',
        position: 1024.0 * (i + 1),
      );
    }
    await pumpHome(tester, db);
    final scroll = tester.state<ScrollableState>(_pageList);
    expect(scroll.position.pixels, 0);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Card 0')),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    final bottom = tester.getBottomLeft(_pageList).dy;
    await gesture.moveTo(Offset(200, bottom - 4));
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    // Past a whole screen: the dragged card, long scrolled out of view, must
    // not stop the scrolling.
    expect(
      scroll.position.pixels,
      greaterThan(scroll.position.viewportDimension),
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('home shows its sections while the collapsed-sections read is '
      'still waiting', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Recipes', 1024);
    await seedPage(db, 'p1', 'Soup', folderId: 'f', position: 1024);
    await pumpApp(tester, signedIn(), db: db, collapsed: _NeverStore());
    expect(find.text('Recipes'), findsOneWidget);
    expect(find.text('Soup'), findsOneWidget); // expanded until it answers
  });

  testWidgets('dragging a card onto an earlier card puts it before that card', (
    tester,
  ) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Recipes', 1024);
    await seedPage(db, 'p1', 'One', folderId: 'f', position: 1024);
    await seedPage(db, 'p2', 'Two', folderId: 'f', position: 2048);
    await seedPage(db, 'p3', 'Three', folderId: 'f', position: 3072);
    await pumpHome(tester, db);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Three')),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveTo(tester.getCenter(find.text('One').first));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect((await db.doc('pages/p3').get())['folderPos'][uid]['position'], 0);
  });

  testWidgets('letting go after the list scrolled under a still finger drops '
      'on the card under it now', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Recipes', 1024);
    for (var i = 0; i < 60; i++) {
      await seedPage(
        db,
        'p$i',
        'Card $i',
        folderId: 'f',
        position: 1024.0 * (i + 1),
      );
    }
    await pumpHome(tester, db);
    final list = _pageList;
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Card 0')),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    final release = Offset(
      tester.getTopLeft(list).dx + 100,
      tester.getBottomLeft(list).dy - 40,
    );
    await gesture.moveTo(release);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    // Which card is under the finger now that the list has moved.
    int? under;
    for (var i = 1; i < 60; i++) {
      final card = find.text('Card $i');
      if (card.evaluate().isEmpty) continue;
      final rect = tester.getRect(
        find.ancestor(of: card, matching: find.byType(Card)),
      );
      if (rect.contains(release)) under = i;
    }
    expect(under, isNotNull);
    expect(under, greaterThan(4)); // well past where the drag started
    await gesture.up();
    await tester.pumpAndSettle();
    // Card 0 now sits right after that card.
    expect(
      (await db.doc('pages/p0').get())['folderPos'][uid]['position'],
      (1024.0 * (under! + 1) + 1024.0 * (under + 2)) / 2,
    );
  });

  testWidgets('a header tapped before the collapsed read answers keeps what '
      'was stored', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Recipes', 1024);
    final store = _SlowStore({'other'});
    await pumpApp(tester, signedIn(), db: db, collapsed: store);
    await tester.tap(find.text('Recipes'));
    await tester.pump();
    store.answer();
    await tester.pumpAndSettle();
    expect(await store.read(), {'other', 'f'});
    expect(find.byTooltip('Expand'), findsOneWidget); // Recipes now collapsed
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

  group('tabs', () {
    late FakeFirebaseFirestore db;
    setUp(() async => db = await memberDb());

    /// Home holds a note and a list, Work a note, Empty nothing, Unfiled a note.
    Future<void> seedMixed() async {
      await seedFolder(db, 'a', 'Home', 1024);
      await seedFolder(db, 'b', 'Work', 2048);
      await seedFolder(db, 'c', 'Empty', 3072);
      await seedPage(db, 'plans', 'Plans', folderId: 'a', position: 1024);
      await seedList(db, folderId: 'a', position: 2048);
      await seedPage(db, 'minutes', 'Minutes', folderId: 'b', position: 1024);
      await seedPage(db, 'loose', 'Loose', position: 1024);
    }

    Finder inSection(String id, String text) =>
        find.descendant(of: _section(id), matching: find.text(text));

    /// The pages in [folderId], in order, with their positions.
    Future<List<(String, num)>> placed(String? folderId) async => [
      for (final d in (await db.collection('pages').get()).docs)
        if (((d['folderPos'] as Map)[uid] as Map) case final at
            when at['folderId'] == folderId)
          (d.id, at['position'] as num),
    ]..sort((a, b) => a.$2.compareTo(b.$2));

    Future<void> dragCard(WidgetTester t, String from, String to) async {
      final gesture = await t.startGesture(t.getCenter(find.text(from)));
      await t.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await gesture.moveTo(t.getCenter(find.text(to).first));
      await t.pump();
      await gesture.up();
      await t.pumpAndSettle();
    }

    testWidgets('Everything shows every folder and both kinds', (t) async {
      await seedMixed();
      await pumpHome(t, db);
      for (final id in ['a', 'b', 'c', 'unfiled']) {
        expect(_section(id), findsOneWidget, reason: id);
      }
      expect(inSection('a', '2 pages'), findsOneWidget);
      expect(find.text('Plans'), findsOneWidget);
      expect(find.text('Groceries'), findsOneWidget);
    });

    testWidgets('Notes shows notes only, and hides folders without one', (
      t,
    ) async {
      await seedMixed();
      await pumpHome(t, db);
      await pickTab(t, 'Notes');
      expect(find.widgetWithText(AppBar, 'Notes'), findsOneWidget);
      expect(inSection('a', '1 page'), findsOneWidget);
      expect(_section('b'), findsOneWidget);
      expect(_section('unfiled'), findsOneWidget);
      expect(_section('c'), findsNothing);
      expect(find.text('Plans'), findsOneWidget);
      expect(find.text('Groceries'), findsNothing);
    });

    testWidgets('Lists shows lists only, and hides folders without one', (
      t,
    ) async {
      await seedMixed();
      await pumpHome(t, db);
      await pickTab(t, 'Lists');
      expect(inSection('a', '1 page'), findsOneWidget);
      for (final id in ['b', 'c', 'unfiled']) {
        expect(_section(id), findsNothing, reason: id);
      }
      expect(find.text('Groceries'), findsOneWidget);
      expect(find.text('Plans'), findsNothing);
    });

    testWidgets('a tab with nothing says so', (t) async {
      await seedFolder(db, 'a', 'Home', 1024);
      await pumpHome(t, db);
      await pickTab(t, 'Notes');
      expect(find.text('No notes yet'), findsOneWidget);
      await pickTab(t, 'Lists');
      expect(find.text('No shopping lists yet'), findsOneWidget);
    });

    testWidgets('the tab is remembered', (t) async {
      await seedMixed();
      final tab = MemoryTabStore();
      await pumpApp(t, signedIn(), db: db, tab: tab);
      await pickTab(t, 'Lists');
      await t.pumpWidget(const SizedBox());
      await pumpApp(t, signedIn(), db: db, tab: tab);
      expect(find.widgetWithText(AppBar, 'Lists'), findsOneWidget);
      expect(find.text('Plans'), findsNothing);
    });

    testWidgets('a folder collapsed on one tab is collapsed on the others', (
      t,
    ) async {
      await seedMixed();
      await pumpHome(t, db);
      await pickTab(t, 'Notes');
      await t.tap(find.text('Home'));
      await t.pumpAndSettle();
      expect(find.text('Plans'), findsNothing);
      await pickTab(t, 'Lists');
      expect(find.text('Groceries'), findsNothing);
    });

    testWidgets('each tab keeps its place', (t) async {
      for (var i = 0; i < 30; i++) {
        await seedPage(db, 'n$i', 'Note $i', position: 1024.0 * (i + 1));
      }
      await pumpHome(t, db);
      await pickTab(t, 'Notes');
      double offset() => t.state<ScrollableState>(_pageList).position.pixels;
      await t.drag(find.byType(CustomScrollView), const Offset(0, -500));
      await t.pumpAndSettle();
      final at = offset();
      expect(at, greaterThan(300));
      await pickTab(t, 'Everything');
      expect(offset(), 0);
      await pickTab(t, 'Notes');
      expect(offset(), at);
    });

    testWidgets('+ on Everything asks which', (t) async {
      await pumpHome(t, db);
      await tapNew(t, 'New note');
      expect(find.byTooltip('Done'), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await tapNew(t, 'New shopping list');
      await t.enterText(find.byType(TextField), 'Hardware');
      await t.pumpAndSettle();
      await t.tap(find.text('Create'));
      await t.pumpAndSettle();
      expect(find.byType(ShoppingListScreen), findsOneWidget);
      final places = await placed(null);
      expect([for (final (_, at) in places) at], [1024, 2048]);
    });

    testWidgets('tapping outside the + menu only closes it', (t) async {
      await seedMixed();
      await pumpHome(t, db);
      await t.tap(find.byTooltip('New'));
      await t.pumpAndSettle();
      await t.tap(find.text('Home'), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(find.text('New shopping list'), findsNothing);
      expect(find.text('Plans'), findsOneWidget, reason: 'still expanded');
    });

    group('Back', () {
      late List<String> platform;

      Future<void> back(WidgetTester t) async {
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }

      /// Home with the + menu open, recording what the app asks of the system.
      Future<void> openMenu(WidgetTester t) async {
        platform = [];
        final messenger = t.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          platform.add(call.method);
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        await pumpHome(t, db);
        await t.tap(find.byTooltip('New'));
        await t.pumpAndSettle();
      }

      testWidgets('closes the + menu, not the app', (t) async {
        await openMenu(t);
        await back(t);
        expect(find.text('New shopping list'), findsNothing);
        expect(platform, isNot(contains('SystemNavigator.pop')));
        // With the menu closed, Back leaves as before.
        await back(t);
        expect(platform, contains('SystemNavigator.pop'));
      });

      testWidgets('still works when the tab changed under the + menu', (
        t,
      ) async {
        await openMenu(t);
        // As a screen reader does: its taps don't close the menu first.
        final home = t.element(find.byType(HomeSections));
        await ProviderScope.containerOf(home)
            .read(homeTabProvider.notifier)
            .pick(HomeTab.lists);
        await t.pumpAndSettle();
        expect(find.text('New note'), findsNothing);
        await back(t);
        expect(platform, contains('SystemNavigator.pop'));
      });
    });

    testWidgets('turning the phone while renaming a folder keeps the name', (
      t,
    ) async {
      await seedMixed();
      t.view.physicalSize = const Size(400, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await pumpHome(t, db);
      await _menu(t, 'a', 'Rename');
      t.view.physicalSize = const Size(800, 400);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'House');
      await t.tap(find.widgetWithText(FilledButton, 'Save'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect((await db.doc('folders/a').get())['name'], 'House');
    });

    testWidgets('+ on Notes makes a note', (t) async {
      await seedMixed();
      await pumpHome(t, db);
      await pickTab(t, 'Notes');
      await t.tap(find.byTooltip('New note'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Done'), findsOneWidget);
      expect(await placed(null), hasLength(2));
    });

    testWidgets("+ on Lists asks for a new list's name", (t) async {
      await seedMixed();
      await pumpHome(t, db);
      await pickTab(t, 'Lists');
      await t.tap(find.byTooltip('New shopping list'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Hardware');
      await t.pumpAndSettle();
      await t.tap(find.text('Create'));
      await t.pumpAndSettle();
      expect(find.byType(ShoppingListScreen), findsOneWidget);
      expect(await placed(null), hasLength(2));
    });

    testWidgets("a folder's menu offers only the tab's kind", (t) async {
      await seedMixed();
      await pumpHome(t, db);
      for (final (tab, note, list) in [
        ('Everything', true, true),
        ('Notes', true, false),
        ('Lists', false, true),
      ]) {
        await pickTab(t, tab);
        await t.tap(_menuOf('a'));
        await t.pumpAndSettle();
        expect(
          (
            find.text('New note').evaluate().isNotEmpty,
            find.text('New shopping list').evaluate().isNotEmpty,
          ),
          (note, list),
          reason: tab,
        );
        await t.tapAt(const Offset(400, 590));
        await t.pumpAndSettle();
      }
    });

    testWidgets('New folder is offered on Everything only', (t) async {
      await pumpHome(t, db);
      expect(find.byTooltip('New folder'), findsOneWidget);
      for (final tab in ['Notes', 'Lists']) {
        await pickTab(t, tab);
        expect(find.byTooltip('New folder'), findsNothing, reason: tab);
      }
    });

    testWidgets('dragging a note past a hidden list puts it next to the note '
        'it was dropped on', (t) async {
      await seedFolder(db, 'a', 'Home', 1024);
      await seedPage(db, 'n1', 'One', folderId: 'a', position: 1024);
      await seedList(db, folderId: 'a', position: 2048);
      await seedPage(db, 'n2', 'Two', folderId: 'a', position: 3072);
      await pumpHome(t, db);
      await pickTab(t, 'Notes');
      await dragCard(t, 'One', 'Two');
      expect(await placed('a'), [
        ('groceries', 2048),
        ('n2', 3072),
        ('n1', 4096),
      ]);
    });

    testWidgets('with no room left, hidden lists are respaced too', (t) async {
      await seedFolder(db, 'a', 'Home', 1024);
      await seedPage(db, 'n1', 'One', folderId: 'a', position: 1);
      await seedList(db, folderId: 'a', position: 1 + 1e-10);
      await seedPage(db, 'n2', 'Two', folderId: 'a', position: 1 + 2e-10);
      await seedPage(db, 'n3', 'Three', folderId: 'a', position: 2048);
      await pumpHome(t, db);
      await pickTab(t, 'Notes');
      await dragCard(t, 'Three', 'Two');
      expect(await placed('a'), [
        ('n1', 1024),
        ('groceries', 2048),
        ('n3', 3072),
        ('n2', 4096),
      ]);
    });

    testWidgets('deleting a folder on Lists moves its notes too, with Undo', (
      t,
    ) async {
      await seedMixed();
      await pumpHome(t, db);
      await pickTab(t, 'Lists');
      await _menu(t, 'a', 'Delete');
      await t.tap(find.widgetWithText(FilledButton, 'Delete'));
      await t.pumpAndSettle();
      expect(await placed('a'), isEmpty);
      expect(await placed(null), hasLength(3));
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(await placed('a'), [('plans', 1024), ('groceries', 2048)]);
    });
  });

  group("a list's card", () {
    late FakeFirebaseFirestore db;
    setUp(() async {
      db = await memberDb();
      await seedList(db);
    });

    Finder card(String title) => find.widgetWithText(PageCard, title);

    testWidgets("shows what's still to buy, and follows the list", (t) async {
      await seedEntry(db, 'rags');
      await seedEntry(db, 'milk', aisleId: 'dairy');
      await seedEntry(db, 'eggs', aisleId: 'dairy', checkedAt: DateTime.now());
      await seedEntry(db, 'apples', aisleId: 'produce');
      await pumpHome(t, db);
      final tops = [
        for (final n in ['apples', 'milk', 'rags']) _y(t, '☐ $n'),
      ];
      expect(tops, [...tops]..sort());
      expect(find.textContaining('eggs'), findsNothing);

      await entriesOf(db).doc('milk').update({'checked': true});
      await t.pumpAndSettle();
      expect(find.text('☐ milk'), findsNothing);
      expect(find.text('☐ rags'), findsOneWidget);
    });

    testWidgets('says how many more there are', (t) async {
      for (final n in 'abcdefg'.split('')) {
        await seedEntry(db, n);
      }
      await pumpHome(t, db);
      expect(find.text('☐ e'), findsOneWidget);
      expect(find.text('☐ f'), findsNothing);
      expect(find.text('+ 2 more'), findsOneWidget);
    });

    testWidgets('with nothing to buy says so', (t) async {
      await pumpHome(t, db);
      expect(find.text('Nothing to buy'), findsOneWidget);
    });

    testWidgets("whose items can't load says so", (t) async {
      await pumpApp(
        t,
        signedIn(),
        db: db,
        overrides: [
          entriesProvider.overrideWith((ref, id) => Stream.error('refused')),
        ],
      );
      expect(card('Groceries'), findsOneWidget);
      expect(find.text("Couldn't load the items"), findsOneWidget);
    });

    testWidgets("whose aisles can't load still shows its items", (t) async {
      await seedEntry(db, 'milk', aisleId: 'dairy');
      await pumpApp(
        t,
        signedIn(),
        db: db,
        overrides: [
          aislesProvider.overrideWith((ref, id) => Stream.error('refused')),
        ],
      );
      expect(find.text('☐ milk'), findsOneWidget);
    });

    testWidgets('untitled says Untitled', (t) async {
      await db.doc('pages/groceries').update({'title': ''});
      await pumpHome(t, db);
      expect(card('Untitled'), findsOneWidget);
    });

    testWidgets("has a cart, unlike a note's", (t) async {
      await seedPage(db, 'plans', 'Plans', position: 2048);
      await pumpHome(t, db);
      Finder cart(String title) => find.descendant(
        of: card(title),
        matching: find.byIcon(Icons.shopping_cart_outlined),
      );
      expect(t.widget<Icon>(cart('Groceries')).semanticLabel, 'Shopping list');
      expect(cart('Plans'), findsNothing);
    });

    testWidgets('keeps a long name on one line, and its own height', (t) async {
      await seedEntry(db, 'a very long name for one item ' * 6);
      await seedEntry(db, 'zucchini');
      await pumpHome(t, db);
      expect(t.takeException(), isNull);
      expect(t.getSize(card('Groceries')).height, cardHeight);
      final long = find.textContaining('a very long name');
      expect(t.getSize(long).height, t.getSize(find.text('☐ zucchini')).height);
    });
  });
}
