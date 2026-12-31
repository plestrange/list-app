import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/folder_repository.dart';
import 'package:lists/home/collapsed_sections.dart';
import 'package:lists/home/home_sections.dart';
import 'package:lists/home/page_card.dart';
import 'package:lists/home/reorder_tip.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../fake_auth.dart';
import '../shopping/helpers.dart' show seedList;
import 'helpers.dart';

Finder _section(String id) => find.byKey(ValueKey('section-$id'));
Finder _name(String id, String name) =>
    find.descendant(of: _section(id), matching: find.text(name));
final _line = find.byKey(const ValueKey('drop-line'));
final _list = find
    .descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable),
    )
    .first;

/// Presses [at] for long enough to start a drag.
Future<TestGesture> _hold(WidgetTester t, Offset at) async {
  final gesture = await t.startGesture(at);
  await t.pump(kLongPressTimeout + const Duration(milliseconds: 100));
  await t.pump();
  return gesture;
}

Future<void> _moveTo(WidgetTester t, TestGesture g, Offset to) async {
  await g.moveTo(to);
  await t.pump();
  await t.pump();
}

Future<void> _letGo(WidgetTester t, TestGesture g) async {
  await g.up();
  await t.pumpAndSettle();
}

Future<num> _position(FakeFirebaseFirestore db, String id) async =>
    (await db.doc('folders/$id').get())['position'] as num;

void main() {
  late FakeFirebaseFirestore db;
  setUp(() async => db = await memberDb());

  /// Alpha, Beta and Gamma, each with [notes] notes.
  Future<void> seed({int notes = 2}) async {
    for (final (i, (id, name)) in [
      ('a', 'Alpha'),
      ('b', 'Beta'),
      ('c', 'Gamma'),
    ].indexed) {
      await seedFolder(db, id, name, 1024.0 * (i + 1));
      for (var n = 0; n < notes; n++) {
        await seedPage(
          db,
          '$id$n',
          '$name $n',
          folderId: id,
          position: 1024.0 * (n + 1),
        );
      }
    }
  }

  Future<List<num>> positions() async => [
    for (final id in ['a', 'b', 'c']) await _position(db, id),
  ];

  group('holding a folder heading', () {
    testWidgets('folds every section, and opens them again untouched', (
      t,
    ) async {
      await seed();
      final collapsed = MemoryCollapsedStore({'c'});
      await pumpApp(t, signedIn(), db: db, collapsed: collapsed);
      final before = t.getTopLeft(_section('b'));
      final g = await _hold(t, t.getCenter(_name('b', 'Beta')));
      expect(find.byType(PageCard), findsNothing);
      expect(t.getTopLeft(_section('b')).dy, closeTo(before.dy, 1));
      expect(_line, findsNothing);
      await _letGo(t, g);
      expect(find.text('Alpha 0'), findsOneWidget);
      expect(find.text('Gamma 0'), findsNothing);
      expect(t.getTopLeft(_section('b')).dy, closeTo(before.dy, 1));
      expect(await positions(), [1024, 2048, 3072]);
      expect(await collapsed.read(), {'c'});
    });

    testWidgets('dragged up: a line shows the place, and one position is '
        'saved', (t) async {
      await seed();
      await pumpHome(t, db);
      final g = await _hold(t, t.getCenter(_name('b', 'Beta')));
      final top = t.getTopLeft(_section('a'));
      await _moveTo(t, g, top + const Offset(100, 5));
      expect(_line, findsOneWidget);
      expect(t.getTopLeft(_line).dy, closeTo(top.dy, 4));
      await _letGo(t, g);
      expect(await positions(), [1024, 0, 3072]);
      expect(
        t.getTopLeft(_section('b')).dy,
        lessThan(t.getTopLeft(_section('a')).dy),
      );
      expect(find.text('Beta 0'), findsOneWidget);
      expect(_line, findsNothing);
    });

    testWidgets('the dragged heading leaves the line and the names in view', (
      t,
    ) async {
      await seed();
      await pumpHome(t, db);
      final at = t.getCenter(_name('b', 'Beta'));
      final g = await _hold(t, at);
      await _moveTo(t, g, Offset(at.dx, t.getTopLeft(_section('a')).dy + 5));
      final dragged = t.getRect(find.byKey(const ValueKey('dragged-heading')));
      expect(dragged.left - t.getRect(_line).left, greaterThan(100));
      // The name's box fills the row, so measure its text.
      final name = t.renderObject<RenderParagraph>(_name('a', 'Alpha'));
      final end =
          name.localToGlobal(Offset.zero).dx +
          name.getMaxIntrinsicWidth(double.infinity);
      expect(dragged.left, greaterThan(end));
      await _letGo(t, g);
    });

    testWidgets('dragged down lands between its new neighbours', (t) async {
      await seed(notes: 0);
      await pumpHome(t, db);
      final g = await _hold(t, t.getCenter(_name('a', 'Alpha')));
      await _moveTo(t, g, t.getTopLeft(_section('c')) + const Offset(100, 5));
      await _letGo(t, g);
      expect(await positions(), [2560, 2048, 3072]);
    });

    testWidgets('dragged past Unfiled lands last among the folders', (t) async {
      await seed(notes: 0);
      await pumpHome(t, db);
      final g = await _hold(t, t.getCenter(_name('a', 'Alpha')));
      await _moveTo(
        t,
        g,
        t.getBottomLeft(_section('unfiled')) + const Offset(100, 20),
      );
      expect(
        t.getTopLeft(_line).dy,
        closeTo(t.getTopLeft(_section('unfiled')).dy, 4),
      );
      await _letGo(t, g);
      expect(await positions(), [4096, 2048, 3072]);
    });

    testWidgets('far down a long list, it stays under the finger, then where '
        'it was let go', (t) async {
      await seed(notes: 40);
      await pumpHome(t, db);
      await t.scrollUntilVisible(_name('c', 'Gamma'), 300, scrollable: _list);
      await t.pumpAndSettle();
      // Down from the top edge, with room for the others above it.
      final scroll = t.state<ScrollableState>(_list).position;
      scroll.jumpTo(scroll.pixels - 300);
      await t.pumpAndSettle();
      final before = t.getTopLeft(_section('c')).dy;
      final g = await _hold(t, t.getCenter(_name('c', 'Gamma')));
      expect(t.getTopLeft(_section('c')).dy, closeTo(before, 1));
      final slot = t.getTopLeft(_section('b'));
      await _moveTo(t, g, slot + const Offset(100, 5));
      await _letGo(t, g);
      expect(await _position(db, 'c'), 1536);
      expect(t.getTopLeft(_section('c')).dy, closeTo(slot.dy, 1));
    });

    testWidgets('held at the top edge, it scrolls to the folders above', (
      t,
    ) async {
      await seed(notes: 40);
      await pumpHome(t, db);
      await t.scrollUntilVisible(_name('c', 'Gamma'), 300, scrollable: _list);
      await t.pumpAndSettle();
      final scroll = t.state<ScrollableState>(_list).position;
      scroll.jumpTo(
        scroll.pixels + t.getTopLeft(_section('c')).dy - t.getTopLeft(_list).dy,
      );
      await t.pumpAndSettle();
      final g = await _hold(t, t.getCenter(_name('c', 'Gamma')));
      expect(_section('a'), findsNothing);
      await _moveTo(t, g, t.getTopLeft(_list) + const Offset(100, 4));
      for (var i = 0; i < 40; i++) {
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(_section('a'), findsOneWidget);
      await _letGo(t, g);
      expect(await _position(db, 'c'), 0);
      expect(find.text('Gamma 0'), findsOneWidget);
    });

    testWidgets('a cancelled drag changes nothing', (t) async {
      await seed();
      await pumpHome(t, db);
      final g = await _hold(t, t.getCenter(_name('b', 'Beta')));
      await _moveTo(t, g, t.getTopLeft(_section('a')) + const Offset(100, 5));
      await g.cancel();
      await t.pumpAndSettle();
      expect(await positions(), [1024, 2048, 3072]);
      expect(find.text('Alpha 0'), findsOneWidget);
    });

    testWidgets('near an edge, a small wobble does not scroll or move it', (
      t,
    ) async {
      await seed(notes: 40);
      await pumpHome(t, db);
      await t.scrollUntilVisible(_name('c', 'Gamma'), 300, scrollable: _list);
      await t.pumpAndSettle();
      final scroll = t.state<ScrollableState>(_list).position;
      scroll.jumpTo(
        scroll.pixels + t.getTopLeft(_section('c')).dy - t.getTopLeft(_list).dy,
      );
      await t.pumpAndSettle();
      final at = t.getCenter(_name('c', 'Gamma'));
      final g = await _hold(t, at);
      await _moveTo(t, g, at + const Offset(2, 2));
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 16));
      }
      await _letGo(t, g);
      expect(await positions(), [1024, 2048, 3072]);
    });

    testWidgets('on a tab that hides a folder, it lands beside the neighbour '
        'it was dropped next to', (t) async {
      await seedFolder(db, 'a', 'Alpha', 1024);
      await seedFolder(db, 'b', 'Beta', 2048); // no notes: hidden on Notes
      await seedFolder(db, 'c', 'Gamma', 3072);
      await seedFolder(db, 'd', 'Delta', 4096);
      for (final id in ['a', 'c', 'd']) {
        await seedPage(db, 'n$id', 'Note $id', folderId: id, position: 1024);
      }
      await pumpHome(t, db);
      await pickTab(t, 'Notes');
      expect(_section('b'), findsNothing);
      final g = await _hold(t, t.getCenter(_name('d', 'Delta')));
      await _moveTo(t, g, t.getTopLeft(_section('c')) + const Offset(100, 5));
      await _letGo(t, g);
      expect(await _position(db, 'd'), 2560); // between Beta and Gamma
    });

    testWidgets('changing tab mid-drag ends it', (t) async {
      await seed();
      await pumpHome(t, db);
      final g = await _hold(t, t.getCenter(_name('b', 'Beta')));
      await t.tap(tabNamed('Notes'), pointer: 7);
      await t.pumpAndSettle();
      expect(find.text('Alpha 0'), findsOneWidget);
      await _letGo(t, g);
      expect(await positions(), [1024, 2048, 3072]);
      expect(find.text('Alpha 0'), findsOneWidget);
    });

    testWidgets('the folder being deleted mid-drag ends it', (t) async {
      await seed();
      await pumpHome(t, db);
      final g = await _hold(t, t.getCenter(_name('b', 'Beta')));
      await db.doc('folders/b').delete();
      await t.pumpAndSettle();
      expect(find.text('Alpha 0'), findsOneWidget);
      await _letGo(t, g);
      expect(t.takeException(), isNull);
      expect(find.text('Alpha 0'), findsOneWidget);
    });

    testWidgets('the folders loading again mid-drag ends it', (t) async {
      await seed();
      await pumpHome(t, db);
      final g = await _hold(t, t.getCenter(_name('b', 'Beta')));
      ProviderScope.containerOf(t.element(find.byType(HomeSections)))
          .invalidate(foldersProvider);
      await t.pump();
      await _letGo(t, g);
      expect(find.text('Alpha 0'), findsOneWidget);
      expect(await positions(), [1024, 2048, 3072]);
    });

    testWidgets('a second heading held at the same time does nothing', (
      t,
    ) async {
      await seed(notes: 0);
      await pumpHome(t, db);
      final a = t.getCenter(_name('a', 'Alpha'));
      final first = await t.startGesture(a, pointer: 11);
      final second = await t.startGesture(
        t.getCenter(_name('b', 'Beta')),
        pointer: 12,
      );
      await t.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await t.pump();
      await _moveTo(
        t,
        first,
        t.getBottomLeft(_section('c')) + const Offset(100, -5),
      );
      expect(_line, findsOneWidget);
      await second.up();
      await t.pump();
      expect(_line, findsOneWidget);
      await _letGo(t, first);
      expect(await positions(), [4096, 2048, 3072]);
    });

    testWidgets('its place in the list is kept when changing tab after', (
      t,
    ) async {
      await seed(notes: 40);
      await pumpHome(t, db);
      final scroll = t.state<ScrollableState>(_list).position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await t.pumpAndSettle();
      await t.scrollUntilVisible(_name('c', 'Gamma'), -300, scrollable: _list);
      await t.pumpAndSettle();
      final g = await _hold(t, t.getCenter(_name('c', 'Gamma')));
      await _moveTo(t, g, t.getTopLeft(_list) + const Offset(100, 4));
      await t.pump(const Duration(milliseconds: 40));
      await _moveTo(t, g, t.getCenter(_section('b')) - const Offset(0, 10));
      await _letGo(t, g);
      final after = t.state<ScrollableState>(_list).position.pixels;
      expect(after, greaterThan(1000));
      await pickTab(t, 'Notes');
      await pickTab(t, 'Everything');
      expect(
        t.state<ScrollableState>(_list).position.pixels,
        closeTo(after, 1),
      );
    });

    testWidgets('tapping another heading meanwhile collapses nothing', (
      t,
    ) async {
      await seed();
      final collapsed = MemoryCollapsedStore();
      await pumpApp(t, signedIn(), db: db, collapsed: collapsed);
      final g = await _hold(t, t.getCenter(_name('b', 'Beta')));
      await t.tap(_name('a', 'Alpha'), pointer: 7);
      await t.pump();
      await _letGo(t, g);
      expect(await collapsed.read(), <String>{});
      expect(find.text('Alpha 0'), findsOneWidget);
    });

    testWidgets('zooming the browser as it is let go does no harm', (t) async {
      addTearDown(t.view.reset);
      await seed();
      await pumpHome(t, db);
      final g = await _hold(t, t.getCenter(_name('b', 'Beta')));
      await _moveTo(t, g, t.getTopLeft(_section('a')) + const Offset(100, 5));
      await g.up();
      t.view.devicePixelRatio = t.view.devicePixelRatio * 1.1;
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(await positions(), [1024, 0, 3072]);
    });

    testWidgets('Unfiled says it stays last', (t) async {
      await seed(notes: 0);
      await pumpHome(t, db);
      final g = await _hold(t, t.getCenter(_name('unfiled', 'Unfiled')));
      await _letGo(t, g);
      expect(find.text('Unfiled always comes last'), findsOneWidget);
    });
  });

  group('cards', () {
    testWidgets('a line shows the side a dragged card lands on', (t) async {
      await seed();
      await pumpHome(t, db);
      Rect card(String text) => t.getRect(
        find.ancestor(of: find.text(text).first, matching: find.byType(Card)),
      );
      var g = await _hold(t, t.getCenter(find.text('Alpha 0')));
      await _moveTo(t, g, t.getCenter(find.text('Alpha 1')));
      expect(t.getCenter(_line).dx, closeTo(card('Alpha 1').right, 6));
      // Another section takes no card, so it shows no line.
      await _moveTo(t, g, t.getCenter(find.text('Beta 0')));
      expect(_line, findsNothing);
      await _letGo(t, g);
      g = await _hold(t, t.getCenter(find.text('Alpha 1')));
      await _moveTo(t, g, t.getCenter(find.text('Alpha 0')));
      expect(t.getCenter(_line).dx, closeTo(card('Alpha 0').left, 6));
      await _letGo(t, g);
      expect(_line, findsNothing);
    });

    Future<TestGesture> overSecond(WidgetTester t) async {
      await seed();
      await pumpHome(t, db);
      final g = await _hold(t, t.getCenter(find.text('Alpha 0')));
      await _moveTo(t, g, t.getCenter(find.text('Alpha 1')));
      expect(_line, findsOneWidget);
      return g;
    }

    testWidgets('the line goes when the dragged note is deleted', (t) async {
      final g = await overSecond(t);
      await db.doc('pages/a0').delete();
      await t.pumpAndSettle();
      expect(_line, findsNothing);
      await _letGo(t, g);
      expect(_line, findsNothing);
    });

    testWidgets('the line goes when the tab changes mid-drag', (t) async {
      final g = await overSecond(t);
      await t.tap(tabNamed('Notes'), pointer: 7);
      await t.pumpAndSettle();
      expect(_line, findsNothing);
      await _letGo(t, g);
      expect(_line, findsNothing);
    });

    testWidgets('a cancelled drag moves nothing', (t) async {
      final g = await overSecond(t);
      await g.cancel();
      await t.pumpAndSettle();
      expect(_line, findsNothing);
      final page = await db.doc('pages/a0').get();
      expect(page['folderPos'][uid]['position'], 1024);
    });

    testWidgets('holding one in a sorted folder offers Manual', (t) async {
      await seedFolder(db, 'a', 'Alpha', 1024, sortMode: 'title');
      await seedPage(db, 'p', 'One', folderId: 'a', position: 1024);
      await pumpHome(t, db);
      await t.longPress(find.text('One'));
      await t.pumpAndSettle();
      expect(find.text('Sorted by Title'), findsOneWidget);
      await t.tap(find.text('Switch to Manual'));
      await t.pumpAndSettle();
      expect((await db.doc('folders/a').get())['sortMode'], 'manual');
    });

    testWidgets('holding one in a sorted Unfiled offers Manual', (t) async {
      await db.doc('users/$uid').set({
        'views': {
          'unfiled': {'sort': 'updated'},
        },
      });
      await seedPage(db, 'p', 'One', position: 1024);
      await pumpHome(t, db);
      await t.longPress(find.text('One'));
      await t.pumpAndSettle();
      expect(find.text('Sorted by Last updated'), findsOneWidget);
      await t.tap(find.text('Switch to Manual'));
      await t.pumpAndSettle();
      final user = await db.doc('users/$uid').get();
      expect(user['views']['unfiled']['sort'], 'manual');
    });
  });

  group('the tip', () {
    const text = 'Hold a note or a folder heading to move it';

    testWidgets('shows until Got it, then never again', (t) async {
      await seed();
      final tip = MemoryTipStore();
      await pumpApp(t, signedIn(), db: db, tip: tip);
      expect(find.text(text), findsOneWidget);
      await t.tap(find.text('Got it'));
      await t.pumpAndSettle();
      expect(find.text(text), findsNothing);
      await t.pumpWidget(const SizedBox());
      await pumpApp(t, signedIn(), db: db, tip: tip);
      expect(find.text(text), findsNothing);
    });

    testWidgets('waits until there is something to reorder', (t) async {
      // One note in a folder, one list outside it, and a note in Trash.
      await seedFolder(db, 'a', 'Alpha', 1024);
      await seedPage(db, 'p', 'One', folderId: 'a', position: 1024);
      await seedPage(
        db,
        'gone',
        'Gone',
        folderId: 'a',
        position: 2048,
        trashed: true,
      );
      await seedList(db);
      await pumpApp(t, signedIn(), db: db, tip: MemoryTipStore());
      expect(find.text(text), findsNothing);
      await seedPage(db, 'q', 'Two', folderId: 'a', position: 3072);
      await t.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
    });

    testWidgets('showing it does not throw off a folder drag', (t) async {
      await seed();
      await pumpApp(t, signedIn(), db: db, tip: MemoryTipStore());
      final before = t.getTopLeft(_section('b')).dy;
      final g = await _hold(t, t.getCenter(_name('b', 'Beta')));
      expect(t.getTopLeft(_section('b')).dy, closeTo(before, 1));
      await _letGo(t, g);
      expect(t.getTopLeft(_section('b')).dy, closeTo(before, 1));
    });

    test('is stored on the device', () async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      expect(await PrefsTipStore().seen(), isFalse);
      await PrefsTipStore().markSeen();
      expect(await PrefsTipStore().seen(), isTrue);
    });
  });

  testWidgets('Unfiled\'s menu has Reorder folders once there are folders', (
    t,
  ) async {
    await seed(notes: 0);
    await pumpHome(t, db);
    await t.tap(
      find.descendant(
        of: _section('unfiled'),
        matching: find.byTooltip('Section menu'),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Reorder folders'));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(3));
  });
}
