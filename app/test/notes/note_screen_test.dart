import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderEditable, RenderParagraph;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/page_repository.dart';
import 'package:lists/notes/draft_store.dart';
import 'package:lists/notes/link_opener.dart';
import 'package:lists/notes/note_saver.dart';
import 'package:lists/notes/note_screen.dart';

import '../fake_auth.dart';
import '../folders/helpers.dart';
import 'helpers.dart';

const _pause = Duration(milliseconds: 800);

Future<Map<String, Object?>> _doc(FakeFirebaseFirestore db, String id) async =>
    (await db.collection('pages').doc(id).get()).data()!;

/// Opens the page [title] from its card in the (expanded) section [folder].
Future<void> _open(WidgetTester tester, String folder, String title) async {
  expect(find.text(folder), findsOneWidget);
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
}

FakeFirebaseFirestore? _lastDb;

Finder get _body => find.byKey(NoteScreen.bodyFieldKey);

const _copiedMessage =
    'Someone else changed this note. Your version is saved as '
    '"Plan (conflicted copy)".';

/// Lets the snackbar showing now time out; a second one queued behind it
/// would then be showing.
Future<void> _snackBarTimesOut(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle();
}

/// Lets the debounce run out and the save's async steps finish.
Future<void> _waitForSave(WidgetTester tester) async {
  await tester.pump(_pause);
  await tester.pumpAndSettle();
}

/// A database where the other person always saved first (every body save is
/// refused, after their save "r1" lands), and a saver whose server reads fail
/// while [online] is false, with retries on [timers].
class _Refusing {
  _Refusing(this.db) : pages = ScriptedPages(db) {
    pages.onSave = (_) async {
      await db.collection('pages').doc('p1').update({
        'body': 'theirs',
        'saveId': 'r1',
      });
      throw const NoteConflict();
    };
  }

  final FakeFirebaseFirestore db;
  final ScriptedPages pages;
  final drafts = MemoryDraftStore();
  final timers = <FakeTimer>[];
  var online = true;

  /// What the saver's wait for queued writes does.
  Future<void> Function() waitForPendingWrites = () async {};

  Future<void> pump(WidgetTester tester) async {
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(db, 'p1', title: 'Plan', folderId: 'f', body: 'one');
    await pumpApp(
      tester,
      signedIn(),
      db: db,
      overrides: [
        pageRepositoryProvider.overrideWithValue(pages),
        noteSaverProvider.overrideWith(
          (ref) => NoteSaver(
            pages,
            drafts,
            uid,
            waitForPendingWrites: () => waitForPendingWrites(),
            fetchFromServer: (id) async => online
                ? pages.fetchFromServer(id)
                : throw firebaseError('unavailable'),
            startTimer: (delay, callback) {
              final t = FakeTimer(delay, callback);
              timers.add(t);
              return t;
            },
          ),
        ),
      ],
    );
  }

  Future<List<Map<String, Object?>>> copies() =>
      pagesTitled(db, 'Plan (conflicted copy)');

  Future<String?> body(String id) async =>
      (await db.collection('pages').doc(id).get()).data()?['body'] as String?;
}

String _editorText(WidgetTester tester) =>
    tester.widget<TextField>(_body).controller!.text;

Future<void> _edit(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Edit'));
  await tester.pumpAndSettle();
}

/// The style [word] is drawn in inside [text]: Text.rich puts an item's own
/// span under a root span carrying the ambient style.
TextStyle? _drawnStyle(WidgetTester tester, Finder text, String word) {
  final rich = tester.widget<RichText>(
    find.descendant(of: text, matching: find.byType(RichText)).first,
  );
  TextStyle? drawn;
  rich.text.visitChildren((span) {
    if (span is TextSpan && span.text == word) {
      drawn = span.style;
      return false;
    }
    return true;
  });
  return drawn;
}

void main() {
  testWidgets('a new note opens in edit mode; typing saves after the pause '
      'from the page\'s saveId', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(db, 'p1', title: 'Old', folderId: 'f', position: 1024);
    await pumpHome(tester, db);
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('section-f')),
        matching: find.byTooltip('Section menu'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('New note').last);
    await tester.pumpAndSettle();

    final created = (await db.collection('pages').get()).docs.singleWhere(
      (d) => d.id != 'p1',
    );
    expect((created['folderPos'] as Map)[uid], {
      'folderId': 'f',
      'position': 2048,
    });
    final firstSaveId = created['saveId'] as String;
    expect(_body, findsOneWidget);

    await tester.enterText(_body, '# Hello');
    await tester.pump(_pause - const Duration(milliseconds: 1));
    expect((await _doc(db, created.id))['body'], '');
    await _waitForSave(tester);
    final saved = await _doc(db, created.id);
    expect(saved['body'], '# Hello');
    expect(saved['baseSaveId'], firstSaveId);
    expect(saved['saveId'], isNot(firstSaveId));

    await tester.enterText(find.byKey(NoteScreen.titleFieldKey), 'Greeting');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect((await _doc(db, created.id))['title'], 'Greeting');
  });

  group('saves at once without waiting for the pause', () {
    late FakeFirebaseFirestore db;
    late ScriptedPages pages;
    late MemoryDraftStore drafts;

    Future<void> openPlan(WidgetTester tester) async {
      db = await memberDb();
      pages = ScriptedPages(db);
      drafts = MemoryDraftStore();
      await seedFolder(db, 'f', 'Ideas', 1024);
      await seedNote(db, 'p1', title: 'Plan', folderId: 'f', body: 'one');
      await pumpApp(
        tester,
        signedIn(),
        db: db,
        drafts: drafts,
        overrides: [pageRepositoryProvider.overrideWithValue(pages)],
      );
      await _open(tester, 'Ideas', 'Plan');
      await _edit(tester);
    }

    testWidgets('when the app is hidden and paused', (tester) async {
      await openPlan(tester);
      await tester.enterText(_body, 'typed just now');
      await tester.pump();
      expect(pages.saves, isEmpty);

      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      // No time passes: the save and its draft are made at once.
      await tester.pump();
      expect(pages.saves.single.body, 'typed just now');
      expect(pages.saves.single.baseSaveId, 's0');
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      // The pause's timer was cancelled: no second save.
      await tester.pump(_pause * 2);
      expect(pages.saves, hasLength(1));
      binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    });

    testWidgets('when the app is paused, with the draft written before the '
        'save is sent', (tester) async {
      await openPlan(tester);
      NoteDraft? draftWhenSent;
      pages.onSave = (_) async => draftWhenSent = drafts.drafts['p1'];
      await tester.enterText(_body, 'typed just now');
      await tester.pump();
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(pages.saves.single.body, 'typed just now');
      expect(draftWhenSent?.body, 'typed just now');
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    });

    testWidgets('when the screen is closed', (tester) async {
      await openPlan(tester);
      await tester.enterText(_body, 'typed just now');
      await tester.enterText(find.byKey(NoteScreen.titleFieldKey), 'Plan B');
      await tester.pump();
      expect(pages.saves, isEmpty);
      await tester.pageBack();
      await tester.pump();
      expect(pages.saves.single.body, 'typed just now');
      await tester.pumpAndSettle();
      expect(_body, findsNothing);
      expect(pages.saves, hasLength(1));
      expect((await loadPage(db, 'p1')).title, 'Plan B');
    });
  });

  testWidgets('the formatted view shows headings, bullets and a table', (
    tester,
  ) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(
      db,
      'p1',
      title: 'Groceries',
      folderId: 'f',
      body:
          '# Weekend\n\n- milk\n- eggs\n\n| Shop | Day |\n|---|---|\n'
          '| Market | Sat |',
    );
    await pumpHome(tester, db);
    await _open(tester, 'Ideas', 'Groceries');

    expect(_body, findsNothing);
    final heading = tester.widget<Text>(find.text('Weekend'));
    final theme = Theme.of(tester.element(find.text('Weekend')));
    expect(
      heading.textSpan!.style!.fontSize,
      theme.textTheme.headlineSmall!.fontSize,
    );
    expect(find.text('•'), findsNWidgets(2));
    expect(find.text('milk'), findsOneWidget);
    expect(find.byType(Table), findsOneWidget);
    expect(find.text('Market'), findsOneWidget);

    // Tapping the text switches to the raw Markdown.
    await tester.tap(find.text('milk'));
    await tester.pumpAndSettle();
    expect(_body, findsOneWidget);
    expect(find.textContaining('- milk'), findsOneWidget);
  });

  testWidgets('a single line break shows as a new line', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(
      db,
      'p1',
      title: 'Shed',
      folderId: 'f',
      body: 'eggs\nmilk\n\n- [ ] bread\n- [ ] jam',
    );
    await pumpHome(tester, db);
    await _open(tester, 'Ideas', 'Shed');

    expect(find.text('eggs\nmilk'), findsOneWidget);
    expect(find.text('eggs milk'), findsNothing);
    expect(find.byType(Checkbox), findsNWidgets(2));
  });

  testWidgets('tapping the second checkbox saves the body with only that line '
      'ticked', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(
      db,
      'p1',
      title: 'Jobs',
      folderId: 'f',
      body: '- [ ] milk\n- [ ] eggs\n- [ ] bread',
    );
    await pumpHome(tester, db);
    await _open(tester, 'Ideas', 'Jobs');

    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pumpAndSettle();
    final saved = await _doc(db, 'p1');
    expect(saved['body'], '- [ ] milk\n- [x] eggs\n- [ ] bread');
    expect(saved['baseSaveId'], 's0');
    expect(_body, findsNothing);
    // eggs moved into the checked group, which starts collapsed.
    expect(
      [
        for (final c in tester.widgetList<Checkbox>(find.byType(Checkbox)))
          c.value,
      ],
      [false, false],
    );
    expect(find.text('✓ 1 checked'), findsOneWidget);
  });

  Future<void> openNote(WidgetTester tester, String body) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(db, 'p1', title: 'Jobs', folderId: 'f', body: body);
    await pumpHome(tester, db);
    await _open(tester, 'Ideas', 'Jobs');
    _lastDb = db;
  }

  List<bool?> boxes(WidgetTester tester) => [
    for (final c in tester.widgetList<Checkbox>(find.byType(Checkbox))) c.value,
  ];

  testWidgets('ticked items sit in a collapsed group below the unticked ones', (
    tester,
  ) async {
    await openNote(tester, '- [x] milk\n- [ ] eggs\n- [ ] bread');
    expect(boxes(tester), [false, false]);
    expect(find.text('eggs'), findsOneWidget);
    expect(find.text('milk'), findsNothing);
    expect(find.text('✓ 1 checked'), findsOneWidget);
  });

  testWidgets('opening the group shows ticked items greyed and struck '
      'through', (tester) async {
    await openNote(tester, '- [x] milk\n- [ ] eggs');
    await tester.tap(find.byTooltip('Show checked'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide checked'), findsOneWidget);
    final milk = tester.widget<RichText>(
      find
          .descendant(
            of: find.byKey(const ValueKey('checked-item-0')),
            matching: find.byType(RichText),
          )
          .first,
    );
    final theme = Theme.of(tester.element(find.text('eggs')));
    // The style the word is drawn in: Text.rich puts the item's own span
    // under a root span carrying the ambient style.
    TextStyle? drawn;
    milk.text.visitChildren((span) {
      if (span is TextSpan && span.text == 'milk') {
        drawn = span.style;
        return false;
      }
      return true;
    });
    expect(drawn?.decoration, TextDecoration.lineThrough);
    expect(drawn?.color, theme.colorScheme.onSurfaceVariant);
    expect(boxes(tester), [false, true]);
  });

  testWidgets('ticking an item saves only that box and moves it into the '
      'group', (tester) async {
    await openNote(tester, '- [x] milk\n- [ ] eggs\n- [ ] bread');
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(
      (await _doc(_lastDb!, 'p1'))['body'],
      '- [x] milk\n- [x] eggs\n- [ ] bread',
    );
    expect(find.text('✓ 2 checked'), findsOneWidget);
    expect(boxes(tester), [false]);
  });

  testWidgets('unticking from the group puts it back in its place', (
    tester,
  ) async {
    await openNote(tester, '- [x] milk\n- [ ] eggs\n- [ ] bread');
    await tester.tap(find.byTooltip('Show checked'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    expect(
      (await _doc(_lastDb!, 'p1'))['body'],
      '- [ ] milk\n- [ ] eggs\n- [ ] bread',
    );
    expect(
      tester.getTopLeft(find.text('milk')).dy,
      lessThan(tester.getTopLeft(find.text('eggs')).dy),
    );
    expect(find.textContaining('checked'), findsNothing);
  });

  testWidgets('a run that is all ticked shows only the group row', (
    tester,
  ) async {
    await openNote(tester, '- [x] milk\n- [x] eggs');
    expect(find.byType(Checkbox), findsNothing);
    expect(find.text('✓ 2 checked'), findsOneWidget);
  });

  testWidgets('headings, text and tables around a checklist still render', (
    tester,
  ) async {
    await openNote(
      tester,
      '# Weekend\nBefore\n- [ ] milk\n- [x] eggs\n\n| Shop | Day |\n'
      '|---|---|\n| Market | Sat |',
    );
    expect(find.text('Weekend'), findsOneWidget);
    expect(find.text('Before'), findsOneWidget);
    expect(find.text('milk'), findsOneWidget);
    expect(find.byType(Table), findsOneWidget);
    expect(find.text('Market'), findsOneWidget);
  });

  testWidgets('a quoted task still ticks its own line', (tester) async {
    await openNote(tester, '- [ ] a\n> - [ ] quoted\n- [ ] b');
    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pumpAndSettle();
    expect(
      (await _doc(_lastDb!, 'p1'))['body'],
      '- [ ] a\n> - [x] quoted\n- [ ] b',
    );
  });

  testWidgets('tapping an item\'s text doesn\'t tick it', (tester) async {
    await openNote(tester, '- [ ] milk');
    await tester.tap(find.text('milk'));
    await tester.pumpAndSettle();
    expect((await _doc(_lastDb!, 'p1'))['body'], '- [ ] milk');
  });

  testWidgets('after a remote edit adds a task above it, a quoted box still '
      'ticks its own line', (tester) async {
    await openNote(tester, '- [ ] a\n\n> - [ ] q');
    await _lastDb!.collection('pages').doc('p1').update({
      'body': '- [ ] a\n- [ ] b\n\n> - [ ] q',
      'saveId': 'r1',
      'baseSaveId': 's0',
    });
    await tester.pumpAndSettle();
    expect(boxes(tester), [false, false, false]);
    await tester.tap(find.byType(Checkbox).at(2));
    await tester.pumpAndSettle();
    expect(
      (await _doc(_lastDb!, 'p1'))['body'],
      '- [ ] a\n- [ ] b\n\n> - [x] q',
    );
  });

  testWidgets("a ticked sub-item folds under its parent's name", (
    tester,
  ) async {
    await openNote(tester, '- [ ] Party\n  - [x] cake\n- [ ] games');
    expect(boxes(tester), [false, false]);
    expect(find.text('✓ 1 checked'), findsOneWidget);
    expect(find.text('cake'), findsNothing);

    await tester.tap(find.byTooltip('Show checked'));
    await tester.pumpAndSettle();
    // Party's second row is only a name: no box.
    expect(boxes(tester), [false, false, true]);
    expect(find.text('Party'), findsNWidgets(2));
    final label = _drawnStyle(tester, find.text('Party').last, 'Party');
    final muted = Theme.of(tester.element(find.text('games')))
        .colorScheme
        .onSurfaceVariant;
    expect(label?.color, muted);
    expect(label?.decoration, isNot(TextDecoration.lineThrough));
  });

  testWidgets('a sub-item is drawn further right than its parent', (
    tester,
  ) async {
    await openNote(tester, '- [ ] Party\n  - [ ] cake');
    expect(
      tester.getTopLeft(find.text('cake')).dx,
      tester.getTopLeft(find.text('Party')).dx + 24,
    );
  });

  testWidgets('ticking a parent folds the whole group', (tester) async {
    await openNote(tester, '- [ ] Party\n  - [ ] cake\n- [ ] games');
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(
      (await _doc(_lastDb!, 'p1'))['body'],
      '- [x] Party\n  - [x] cake\n- [ ] games',
    );
    expect(find.text('✓ 2 checked'), findsOneWidget);
    expect(boxes(tester), [false]);
  });

  testWidgets('a long link shows short in text and in checklist items', (
    tester,
  ) async {
    const link = 'https://www.homedepot.com/p/DEWALT-20V-Drill/305691122';
    const body = '$link\n\n- [ ] $link\n- [x] $link';
    await openNote(tester, body);
    final short = find.text('homedepot.com/p/DEWALT-20V-Dri…');
    expect(short, findsNWidgets(2));
    await tester.tap(find.byTooltip('Show checked'));
    await tester.pumpAndSettle();
    expect(short, findsNWidgets(3));

    await tester.pageBack();
    await tester.pumpAndSettle();
    final doc = await _doc(_lastDb!, 'p1');
    expect(doc['body'], body);
    expect(doc['saveId'], 's0');
  });

  group('a tapped link', () {
    Future<List<String>> tapLink(
      WidgetTester tester,
      String href, {
      bool fails = false,
    }) async {
      final opened = <String>[];
      final db = await memberDb();
      await seedNote(db, 'p1', title: 'Plan', body: '[shop]($href)');
      await pumpHome(
        tester,
        db,
        overrides: [
          linkOpenerProvider.overrideWithValue((uri) async {
            opened.add('$uri');
            if (fails) throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
            return true;
          }),
        ],
      );
      await _open(tester, 'Unfiled', 'Plan');
      await tester.tap(find.text('shop'));
      await tester.pumpAndSettle();
      return opened;
    }

    for (final href in [
      'http://example.com/a',
      'https://example.com/a',
      'HTTPS://example.com/a',
      'mailto:a@example.com',
      'MailTo:a@example.com',
    ]) {
      testWidgets('opens for $href', (tester) async {
        final opened = await tapLink(tester, href);
        expect(opened.single.toLowerCase(), href.toLowerCase());
      });
    }

    for (final href in [
      'tel:123',
      'intent:x',
      'INTENT:x',
      'javascript:alert(1)',
      'file:///etc/hosts',
      'example.com/a',
      '//example.com/a',
    ]) {
      testWidgets("doesn't open for $href", (tester) async {
        expect(await tapLink(tester, href), isEmpty);
      });
    }

    testWidgets("that can't be opened does nothing", (tester) async {
      final opened = await tapLink(tester, 'https://example.com', fails: true);
      expect(opened, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  });

  group('editing a checklist in place', () {
    Finder item() => find.descendant(
      of: find.byKey(NoteScreen.itemFieldKey),
      matching: find.byType(TextField),
    );
    String field(WidgetTester tester) =>
        tester.widget<TextField>(item()).controller!.text;
    Future<String> saved() async =>
        (await _doc(_lastDb!, 'p1'))['body']! as String;
    Future<void> tapText(WidgetTester tester, String text) async {
      final found = find.text(text);
      // The one at the end, which every checklist has.
      await tester.tap(text == 'Add item' ? found.last : found);
      await tester.pumpAndSettle();
    }

    Future<void> enter(WidgetTester tester) async {
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
    }

    bool enabled(WidgetTester tester, String label) => tester
        .widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text(label),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        )
        .enabled;

    testWidgets('+ Add item: typing and Enter add items one after another', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a');
      await tapText(tester, 'Add item');
      await tester.enterText(item(), ' b');
      await enter(tester);
      expect(field(tester), ' ');
      await tester.enterText(item(), ' c');
      await tapText(tester, 'Done');
      await _waitForSave(tester);
      expect(await saved(), '- [ ] a\n- [ ] b\n- [ ] c');
      expect(item(), findsNothing);
      expect(_body, findsNothing);
    });

    testWidgets('the top Add item adds above the others, in the order typed', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a\n- [ ] b');
      final add = find.text('Add item');
      expect(add, findsNWidgets(2));
      expect(
        tester.getTopLeft(add.first).dy,
        lessThan(tester.getTopLeft(find.text('a')).dy),
      );
      await tester.tap(add.first);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(item()).dy,
        lessThan(tester.getTopLeft(find.text('a')).dy),
      );
      await tester.enterText(item(), ' x');
      await enter(tester);
      await tester.enterText(item(), ' y');
      await tapText(tester, 'Done');
      await _waitForSave(tester);
      expect(await saved(), '- [ ] x\n- [ ] y\n- [ ] a\n- [ ] b');
    });

    testWidgets('a screen reader tells the two Add items apart', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a');
      expect(find.bySemanticsLabel('Add item at the top'), findsOneWidget);
      expect(find.bySemanticsLabel('Add item'), findsOneWidget);
    });

    testWidgets('each checklist has its own top Add item', (tester) async {
      await openNote(tester, '- [ ] a\n\nText\n\n- [ ] b');
      expect(find.text('Add item'), findsNWidgets(4));
      await tester.tap(find.text('Add item').at(2));
      await tester.pumpAndSettle();
      await tester.enterText(item(), ' x');
      await _waitForSave(tester);
      expect(await saved(), '- [ ] a\n\nText\n\n- [ ] x\n- [ ] b');
    });

    testWidgets('+ Add item shows once, above the fold, on a list that is all '
        'ticked', (tester) async {
      await openNote(tester, '- [x] a');
      expect(find.text('Add item'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Add item')).dy,
        lessThan(tester.getTopLeft(find.text('✓ 1 checked')).dy),
      );
      await tapText(tester, 'Add item');
      await tester.enterText(item(), ' b');
      await _waitForSave(tester);
      expect(await saved(), '- [x] a\n- [ ] b');
    });

    testWidgets('tapping an item edits it in place', (tester) async {
      await openNote(tester, '- [ ] **milk**\n- [ ] eggs');
      await tapText(tester, 'milk');
      expect(field(tester), ' **milk**');
      expect(_body, findsNothing);
      await tester.enterText(item(), ' oat milk');
      await tester.pump(const Duration(milliseconds: 100));
      expect(await saved(), '- [ ] **milk**\n- [ ] eggs');
      await _waitForSave(tester);
      expect(await saved(), '- [ ] oat milk\n- [ ] eggs');
      expect(field(tester), ' oat milk');
    });

    testWidgets('Indent and Outdent save at once and keep editing', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a\n- [ ] b');
      await tapText(tester, 'a');
      expect(enabled(tester, 'Indent'), isFalse);
      expect(enabled(tester, 'Outdent'), isFalse);
      await tapText(tester, 'b');
      expect(enabled(tester, 'Indent'), isTrue);
      final before = tester.getTopLeft(item()).dx;
      await tapText(tester, 'Indent');
      expect(await saved(), '- [ ] a\n  - [ ] b');
      expect(tester.getTopLeft(item()).dx, before + 24);
      expect(enabled(tester, 'Indent'), isFalse);
      await tapText(tester, 'Outdent');
      expect(await saved(), '- [ ] a\n- [ ] b');
      expect(field(tester), ' b');
    });

    testWidgets('Tab and Shift+Tab indent and outdent', (tester) async {
      await openNote(tester, '- [ ] a\n- [ ] b');
      await tapText(tester, 'b');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(await saved(), '- [ ] a\n  - [ ] b');
      // There's nowhere further in, and the focus stays.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(field(tester), ' b');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(await saved(), '- [ ] a\n- [ ] b');
      expect(field(tester), ' b');
    });

    group('arrow keys', () {
      Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      Future<void> down(WidgetTester tester) =>
          press(tester, LogicalKeyboardKey.arrowDown);
      Future<void> up(WidgetTester tester) =>
          press(tester, LogicalKeyboardKey.arrowUp);
      TextEditingController controller(WidgetTester tester) =>
          tester.widget<TextField>(item()).controller!;

      testWidgets('Down and Up go through the items, and stop at the ends', (
        tester,
      ) async {
        await openNote(tester, '- [ ] a\n  - [ ] b\n- [ ] c');
        await tapText(tester, 'a');
        await down(tester);
        expect(field(tester), ' b');
        await down(tester);
        expect(field(tester), ' c');
        await down(tester);
        expect(field(tester), ' c');
        await up(tester);
        await up(tester);
        expect(field(tester), ' a');
        await up(tester);
        expect(field(tester), ' a');
        await _waitForSave(tester);
        expect(await saved(), '- [ ] a\n  - [ ] b\n- [ ] c');
      });

      testWidgets('the cursor keeps its column', (tester) async {
        await openNote(tester, '- [ ] abcdef\n- [ ] ghijkl\n- [ ] mn');
        await tapText(tester, 'abcdef');
        controller(tester).selection = const TextSelection.collapsed(offset: 4);
        await tester.pumpAndSettle();
        await down(tester);
        expect(field(tester), ' ghijkl');
        expect(controller(tester).selection.baseOffset, 4);
        await down(tester);
        expect(controller(tester).selection.baseOffset, 3); // the end of mn
      });

      group('through a shorter item', () {
        Future<void> start(WidgetTester tester) async {
          await openNote(tester, '- [ ] abcdef\n- [ ] mn\n- [ ] ghijkl');
          await tapText(tester, 'abcdef');
          controller(tester).selection = const TextSelection.collapsed(
            offset: 6,
          );
          await tester.pumpAndSettle();
        }

        int cursor(WidgetTester tester) =>
            controller(tester).selection.baseOffset;

        testWidgets('the cursor goes back to its column', (tester) async {
          await start(tester);
          await down(tester);
          expect(cursor(tester), 3);
          await down(tester);
          expect(field(tester), ' ghijkl');
          expect(cursor(tester), 6);
          await up(tester);
          await up(tester);
          expect(field(tester), ' abcdef');
          expect(cursor(tester), 6);
        });

        testWidgets('also when pressed faster than the screen is drawn', (
          tester,
        ) async {
          await start(tester);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pumpAndSettle();
          expect(field(tester), ' ghijkl');
          expect(cursor(tester), 6);
        });

        testWidgets('but not after typing or moving sideways', (tester) async {
          await start(tester);
          await down(tester);
          await tester.enterText(item(), ' mno');
          await tester.pumpAndSettle();
          await down(tester);
          expect(cursor(tester), 4);

          await up(tester);
          controller(tester).selection = const TextSelection.collapsed(
            offset: 2,
          );
          await tester.pumpAndSettle();
          await down(tester);
          expect(cursor(tester), 2);
        });

        testWidgets('nor after an indent, which moves the cursor across', (
          tester,
        ) async {
          await openNote(tester, '- [ ] abcdef\n- [ ] ghijkl\n- [ ] mnopqrst');
          await tapText(tester, 'abcdef');
          controller(tester).selection = const TextSelection.collapsed(
            offset: 4,
          );
          await tester.pumpAndSettle();
          await down(tester);
          expect(cursor(tester), 4);
          await press(tester, LogicalKeyboardKey.tab);
          await down(tester);
          expect(field(tester), ' mnopqrst');
          expect(cursor(tester), greaterThan(4));
        });

        testWidgets('nor after clicking an item', (tester) async {
          await start(tester);
          await down(tester);
          await tapText(tester, 'abcdef');
          await tapText(tester, 'mn');
          await down(tester);
          expect(cursor(tester), 3);
        });
      });

      testWidgets('in a wrapped item, only its last line leads down and its '
          'first up', (tester) async {
        final long = List.filled(40, 'word').join(' ');
        await openNote(tester, '- [ ] a\n- [ ] $long\n- [ ] c');
        await tapText(tester, 'a');
        controller(tester).selection = const TextSelection.collapsed(offset: 1);
        await tester.pumpAndSettle();
        await down(tester);
        expect(field(tester), ' $long');
        expect(controller(tester).selection.baseOffset, lessThan(5));
        await down(tester);
        expect(field(tester), ' $long');
        controller(tester).selection = TextSelection.collapsed(
          offset: long.length + 1,
        );
        await tester.pumpAndSettle();
        await up(tester);
        expect(field(tester), ' $long');
        controller(tester).selection = TextSelection.collapsed(
          offset: long.length + 1,
        );
        await tester.pumpAndSettle();
        await down(tester);
        expect(field(tester), ' c');
        await up(tester);
        // From below, into its last line.
        expect(field(tester), ' $long');
        expect(
          controller(tester).selection.baseOffset,
          greaterThan(long.length ~/ 2),
        );
      });

      testWidgets('folded ticked items are skipped, shown ones are not', (
        tester,
      ) async {
        await openNote(tester, '- [ ] a\n- [x] b\n- [ ] c');
        await tapText(tester, 'a');
        await down(tester);
        expect(field(tester), ' c');
        await down(tester);
        expect(field(tester), ' c');
        await tester.tap(find.byTooltip('Show checked'));
        await tester.pumpAndSettle();
        expect(field(tester), ' c');
        await down(tester);
        expect(field(tester), ' b');
        await up(tester);
        expect(field(tester), ' c');
      });

      testWidgets('they cross a heading to the next checklist', (tester) async {
        await openNote(tester, '- [ ] a\n\n# More\n\n- [x] b\n- [ ] c');
        await tapText(tester, 'a');
        await down(tester);
        expect(field(tester), ' c');
        await up(tester);
        expect(field(tester), ' a');
      });

      testWidgets('leaving a blank new item removes it', (tester) async {
        await openNote(tester, '- [ ] a\n- [ ] b');
        await tapText(tester, 'a');
        await enter(tester);
        expect(field(tester), ' ');
        await down(tester);
        expect(field(tester), ' b');
        await _waitForSave(tester);
        expect(await saved(), '- [ ] a\n- [ ] b');
      });

      testWidgets('with Shift or the like, or while composing a word, they are '
          'left to the text', (tester) async {
        await openNote(tester, '- [ ] a\n- [ ] b');
        await tapText(tester, 'a');
        for (final key in [
          LogicalKeyboardKey.shiftLeft,
          LogicalKeyboardKey.altLeft,
          LogicalKeyboardKey.controlLeft,
          LogicalKeyboardKey.metaLeft,
        ]) {
          await tester.sendKeyDownEvent(key);
          await down(tester);
          await tester.sendKeyUpEvent(key);
          expect(field(tester), ' a', reason: key.debugName);
        }
        controller(tester).value = const TextEditingValue(
          text: ' a',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 1, end: 2),
        );
        await tester.pump();
        await down(tester);
        expect(field(tester), ' a');
      });
    });

    testWidgets('tapping outside while editing only stops editing', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a\n\nPlan');
      await tapText(tester, 'a');
      final plan = find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.text('Plan'),
      );
      await tester.tap(plan);
      await tester.pumpAndSettle();
      expect(item(), findsNothing);
      expect(_body, findsNothing);
      await tester.tap(plan);
      await tester.pumpAndSettle();
      expect(_body, findsOneWidget);
    });

    testWidgets('ticking another item while editing keeps both changes', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a\n- [ ] b');
      await tapText(tester, 'a');
      await tester.enterText(item(), ' z');
      await tester.pump();
      await tester.tap(find.byType(Checkbox).last);
      await _waitForSave(tester);
      expect(await saved(), '- [ ] z\n- [x] b');
    });

    testWidgets('an item inside the fold can be edited', (tester) async {
      await openNote(tester, '- [x] a\n- [ ] b');
      await tester.tap(find.byTooltip('Show checked'));
      await tester.pumpAndSettle();
      await tapText(tester, 'a');
      await tester.enterText(item(), ' z');
      await enter(tester);
      expect(item(), findsNothing);
      await _waitForSave(tester);
      expect(await saved(), '- [x] z\n- [ ] b');
    });

    testWidgets('a link in an item opens without editing it', (tester) async {
      await openNote(tester, '- [ ] [shop](nowhere:x)');
      await tapText(tester, 'shop');
      expect(item(), findsNothing);
      expect(await saved(), '- [ ] [shop](nowhere:x)');
    });

    testWidgets('an item being edited shows its whole link', (tester) async {
      const link = 'https://www.homedepot.com/p/DEWALT-20V-Drill/305691122';
      await openNote(tester, '- [ ] $link');
      final row = find.text('homedepot.com/p/DEWALT-20V-Dri…');
      // Beside the link: a tap on it would open it.
      await tester.tapAt(tester.getTopLeft(row) - const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(field(tester).trim(), link);
    });

    testWidgets('clearing an item and closing the note leaves no blank '
        'line', (tester) async {
      await openNote(tester, '- [ ] a\n- [ ] b');
      await tapText(tester, 'b');
      await tester.enterText(item(), ' ');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(await saved(), '- [ ] a');
    });

    testWidgets('the pencil shows the raw text without the blank item', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a');
      await tapText(tester, 'Add item');
      await _edit(tester);
      expect(_editorText(tester), '- [ ] a');
    });

    testWidgets('a remote save with nothing unsaved ends editing', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a');
      await tapText(tester, 'a');
      await _lastDb!.collection('pages').doc('p1').update({
        'body': '- [ ] theirs\n- [ ] a',
        'saveId': 'r1',
        'baseSaveId': 's0',
      });
      await tester.pumpAndSettle();
      expect(item(), findsNothing);
      expect(find.text('theirs'), findsOneWidget);
      expect(await saved(), '- [ ] theirs\n- [ ] a');
    });

    testWidgets('typing refused for a remote save is kept as a copy', (
      tester,
    ) async {
      final env = _Refusing(await memberDb());
      await env.pump(tester);
      await env.db.collection('pages').doc('p1').update({'body': '- [ ] a'});
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plan'));
      await tester.pumpAndSettle();
      await tapText(tester, 'a');
      await tester.enterText(item(), ' mine');
      await _waitForSave(tester);
      expect((await env.copies()).single['body'], '- [ ] mine');
      expect(item(), findsNothing);
      expect(find.text('theirs'), findsOneWidget);
    });

    testWidgets('a waiting draft loaded mid-edit ends editing', (tester) async {
      final env = _Refusing(await memberDb())..online = false;
      env.pages.onSave = null;
      await env.pump(tester);
      await env.db.collection('pages').doc('p1').update({'body': '- [ ] a'});
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plan'));
      await tester.pumpAndSettle();
      await tapText(tester, 'a');
      await env.drafts.write(
        const NoteDraft(
          pageId: 'p1',
          body: 'waiting text',
          baseSaveId: 's0',
          saveId: 'w1',
        ),
      );
      await tester.enterText(item(), ' mine');
      await _waitForSave(tester);
      expect(item(), findsNothing);
      expect(find.text('waiting text'), findsOneWidget);
      expect((await env.copies()).single['body'], '- [ ] mine');
    });

    testWidgets('Checklist on a new note opens a blank item with no '
        'Markdown showing', (tester) async {
      await openNote(tester, '');
      await tapText(tester, 'Tap to write');
      await tapText(tester, 'Checklist');
      expect(_body, findsNothing);
      expect(field(tester), ' ');
      await tester.enterText(item(), ' milk');
      await enter(tester);
      await tester.enterText(item(), ' eggs');
      await tapText(tester, 'Done');
      await _waitForSave(tester);
      expect(await saved(), '- [ ] milk\n- [ ] eggs');
    });

    testWidgets('Checklist then leaving it blank changes nothing', (
      tester,
    ) async {
      await openNote(tester, '');
      await tapText(tester, 'Tap to write');
      await tapText(tester, 'Checklist');
      await tapText(tester, 'Done');
      await _waitForSave(tester);
      expect((await _doc(_lastDb!, 'p1'))['saveId'], 's0');
      expect(find.text('Tap to write'), findsOneWidget);
    });

    testWidgets('Checklist keeps text typed just before it', (tester) async {
      await openNote(tester, 'Plan');
      await _edit(tester);
      await tester.enterText(_body, 'Plan\nmilk');
      await tapText(tester, 'Checklist');
      expect(field(tester), ' milk');
      expect(await saved(), 'Plan\n- [ ] milk');
    });

    testWidgets('Checklist in a mixed list adds the box and stays in the raw '
        'text', (tester) async {
      await openNote(tester, '- apple\n- pear');
      await _edit(tester);
      await tester.enterText(_body, '- apple\n- pears');
      await tapText(tester, 'Checklist');
      expect(_editorText(tester), '- apple\n- [ ] pears');
      await _waitForSave(tester);
      expect(await saved(), '- apple\n- [ ] pears');
    });

    testWidgets("undo never puts one item's text in another", (tester) async {
      await openNote(tester, '- [ ] Milk\n- [ ] Eggs');
      await tapText(tester, 'Milk');
      await tester.pump(const Duration(seconds: 1));
      await tapText(tester, 'Eggs');
      await tester.pump(const Duration(seconds: 1));
      for (final modifier in [
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.metaLeft,
      ]) {
        await tester.sendKeyDownEvent(modifier);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyUpEvent(modifier);
        await tester.pumpAndSettle();
      }
      expect(field(tester), ' Eggs');
      await _waitForSave(tester);
      expect(await saved(), '- [ ] Milk\n- [ ] Eggs');
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets("undo never puts one item's text in another, on a Mac", (
      tester,
    ) async {
      await openNote(tester, '- [ ] Milk\n- [ ] Eggs');
      await tapText(tester, 'Milk');
      await tester.pump(const Duration(seconds: 1));
      await tapText(tester, 'Eggs');
      await tester.pump(const Duration(seconds: 1));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await _waitForSave(tester);
      expect(await saved(), '- [ ] Milk\n- [ ] Eggs');
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('Checklist on a ticked line shows the item in the fold', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a\n- [x] b');
      await _edit(tester);
      await tester.enterText(_body, '- [ ] a\n- [x] bb');
      await tapText(tester, 'Checklist');
      expect(field(tester), ' bb');
    });

    testWidgets('closing the fold ends editing inside it', (tester) async {
      await openNote(tester, '- [ ] a\n- [x] b');
      await tester.tap(find.byTooltip('Show checked'));
      await tester.pumpAndSettle();
      await tapText(tester, 'b');
      await tester.tap(find.byTooltip('Hide checked'));
      await tester.pumpAndSettle();
      expect(item(), findsNothing);
      expect(find.text('Done'), findsNothing);
      expect(find.byTooltip('Show checked'), findsOneWidget);
    });

    testWidgets(
      'an item\'s text stays put when editing starts',
      (tester) async {
        await openNote(tester, '- [ ] milk\n- [ ] eggs');
        final before = tester.getTopLeft(find.text('milk')).dy;
        final next = tester.getTopLeft(find.text('eggs')).dy;
        await tapText(tester, 'milk');
        final editable = find.descendant(
          of: item(),
          matching: find.byType(EditableText),
        );
        expect(tester.getTopLeft(editable).dy, moreOrLessEquals(before));
        expect(tester.getTopLeft(find.text('eggs')).dy, moreOrLessEquals(next));
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.macOS,
      }),
    );

    testWidgets(
      'an item looks the same shown and edited, wrapped or not',
      (tester) async {
        const long = 'a b c d e f g h i j k l m n o p q r s t u v w x y z';
        await openNote(tester, '- [ ] milk\n- [ ] $long\n- [ ] eggs');
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        /// Where each line of an item's text is, [skip] characters in.
        List<Rect> lines(RenderBox box, int length, {int skip = 0}) {
          final selection = TextSelection(
            baseOffset: skip,
            extentOffset: skip + length,
          );
          final boxes = switch (box) {
            // Measured as a field does by itself.
            final RenderParagraph p => p.getBoxesForSelection(
              selection,
              boxHeightStyle: EditableText.defaultSelectionHeightStyle,
            ),
            final RenderEditable e => e.getBoxesForSelection(selection),
            _ => throw StateError('$box'),
          };
          return [
            for (final b in boxes)
              b.toRect().shift(box.localToGlobal(Offset.zero)),
          ];
        }

        // A word more fits every 29 pixels, so at some of these widths one would fit
        // only without the cursor.
        for (var width = 400.0; width < 430; width++) {
          tester.view.physicalSize = Size(width, 800);
          await tester.pumpAndSettle();
          for (final text in ['milk', long]) {
            final shown = lines(
              tester.renderObject(
                find.descendant(
                  of: find.text(text),
                  matching: find.byType(RichText),
                  matchRoot: true,
                ),
              ),
              text.length,
            );
            final next = tester.getTopLeft(find.text('eggs')).dy;
            await tapText(tester, text);
            final editable = tester
                .state<EditableTextState>(
                  find.descendant(
                    of: item(),
                    matching: find.byType(EditableText),
                  ),
                )
                .renderEditable;
            // The cursor beside the guard is as tall as elsewhere.
            final (first, second) = (
              editable.getLocalRectForCaret(const TextPosition(offset: 1)),
              editable.getLocalRectForCaret(const TextPosition(offset: 2)),
            );
            expect(first.top, closeTo(second.top, 0.5));
            expect(first.height, closeTo(second.height, 0.5));
            final edited = lines(
              editable,
              text.length,
              skip: 1, // the guard
            );
            final reason = '"$text" at $width';
            expect(edited, hasLength(shown.length), reason: reason);
            for (final (i, line) in shown.indexed) {
              expect(edited[i].left, closeTo(line.left, 0.25), reason: reason);
              expect(
                edited[i].right,
                closeTo(line.right, 0.25),
                reason: reason,
              );
              expect(edited[i].top, closeTo(line.top, 0.25), reason: reason);
            }
            expect(
              tester.getTopLeft(find.text('eggs')).dy,
              moreOrLessEquals(next),
              reason: reason,
            );
            await tapText(tester, 'Done');
          }
        }
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.macOS,
      }),
    );

    testWidgets('a word being composed is underlined', (tester) async {
      await openNote(tester, '- [ ] milk');
      await tapText(tester, 'milk');
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: ' oat milk',
          selection: TextSelection.collapsed(offset: 4),
          composing: TextRange(start: 1, end: 4),
        ),
      );
      await tester.pump();
      final editable = tester
          .state<EditableTextState>(
            find.descendant(of: item(), matching: find.byType(EditableText)),
          )
          .renderEditable;
      final underlined = <String>[];
      editable.text!.visitChildren((span) {
        if (span is TextSpan &&
            span.style?.decoration == TextDecoration.underline) {
          underlined.add(span.text!);
        }
        return true;
      });
      expect(underlined, ['oat']);
      expect(editable.text!.toPlainText(), ' oat milk');
    });

    testWidgets('an empty item is as tall as the others', (tester) async {
      await openNote(tester, '- [ ] milk');
      await tapText(tester, 'milk');
      final height = tester.getSize(item()).height;
      await tapText(tester, 'Add item');
      expect(field(tester), ' ');
      expect(tester.getSize(item()).height, moreOrLessEquals(height));
    });

    testWidgets('a hidden keyboard comes back for the next item', (
      tester,
    ) async {
      await openNote(tester, '- [ ] milk\n- [ ] eggs');
      await tapText(tester, 'milk');
      for (final next in ['Add item', 'eggs']) {
        // Back on Android hides the keyboard but leaves the field focused.
        tester.testTextInput.hide();
        expect(tester.testTextInput.isVisible, isFalse);
        await tapText(tester, next);
        expect(tester.testTextInput.isVisible, isTrue, reason: next);
      }
    });

    testWidgets('the field takes several pasted lines on the web', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a');
      await tapText(tester, 'a');
      // The web gives other types a one-line input, which joins pasted lines.
      expect(
        tester.widget<TextField>(item()).keyboardType,
        kIsWeb ? TextInputType.multiline : TextInputType.text,
      );
    });

    testWidgets('a new item is scrolled into view', (tester) async {
      await openNote(
        tester,
        [for (var i = 0; i < 60; i++) '- [ ] item $i'].join('\n'),
      );
      await tester.ensureVisible(
        find.text('Add item', skipOffstage: false).last,
      );
      await tester.pumpAndSettle();
      await tapText(tester, 'Add item');
      for (var i = 0; i < 5; i++) {
        await tester.enterText(item(), ' more $i');
        await enter(tester);
      }
      expect(
        tester.getBottomLeft(item()).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.text('Done')).dy),
      );
    });

    testWidgets('a long item wraps at double text size, shown and edited', (
      tester,
    ) async {
      final long = ('long item ' * 12).trim();
      await openNote(tester, '- [ ] a\n  - [ ] $long');
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final shown = tester.getSize(find.text(long)).height;
      expect(shown, greaterThan(100));
      // Its middle is below the screen.
      await tester.tapAt(
        tester.getTopLeft(find.text(long)) + const Offset(20, 10),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(item()).height, closeTo(shown, 60));
    });
  });

  group('dragging checklist items', () {
    Finder handle(String text) => find.descendant(
      of: find.ancestor(of: find.text(text), matching: find.byType(Row)).first,
      matching: find.byTooltip('Reorder'),
    );
    Finder field() => find.descendant(
      of: find.byKey(NoteScreen.itemFieldKey),
      matching: find.byType(TextField),
    );
    Future<String> saved() async =>
        (await _doc(_lastDb!, 'p1'))['body']! as String;

    /// Presses [from]'s handle and moves it by [dy], without letting go.
    Future<TestGesture> lift(
      WidgetTester tester,
      Finder from,
      double dy,
    ) async {
      final gesture = await tester.startGesture(tester.getCenter(from));
      await tester.pump(const Duration(milliseconds: 50));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(Offset(0, dy / 10));
        await tester.pump(const Duration(milliseconds: 30));
      }
      return gesture;
    }

    Future<void> drag(WidgetTester tester, Finder from, double dy) async {
      final gesture = await lift(tester, from, dy);
      await gesture.up();
      await tester.pumpAndSettle();
    }

    /// How far down the row of [to] is from that of [from].
    double apart(WidgetTester tester, String from, String to) =>
        tester.getTopLeft(find.text(to)).dy -
        tester.getTopLeft(find.text(from)).dy;

    testWidgets('dragging an item above another saves the new order', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a\n- [ ] b\n- [ ] c');
      await drag(tester, handle('c'), apart(tester, 'c', 'a') - 5);
      expect(await saved(), '- [ ] c\n- [ ] a\n- [ ] b');
      await drag(tester, handle('c'), apart(tester, 'c', 'b') + 5);
      expect(await saved(), '- [ ] a\n- [ ] b\n- [ ] c');
      expect(_body, findsNothing);
    });

    testWidgets('a dragged parent tucks its sub-items away and takes them '
        'along', (tester) async {
      await openNote(
        tester,
        '- [ ] a\n  - [ ] a1\n  - [x] a2\n- [ ] b\n- [ ] c',
      );
      final gesture = await lift(tester, handle('a'), 38);
      expect(find.text('a1'), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('a1'), findsOneWidget);
      expect(
        await saved(),
        '- [ ] b\n- [ ] a\n  - [ ] a1\n  - [x] a2\n- [ ] c',
      );
    });

    testWidgets('a drag the phone interrupts brings the sub-items back', (
      tester,
    ) async {
      const body = '- [ ] a\n  - [ ] a1\n- [ ] b';
      await openNote(tester, body);
      final gesture = await lift(tester, handle('a'), 38);
      expect(find.text('a1'), findsNothing);
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(find.text('a1'), findsOneWidget);
      expect(await saved(), body);
    });

    testWidgets('a second finger on another handle brings them back too', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a\n  - [ ] a1\n- [ ] b');
      final first = await lift(tester, handle('a'), 38);
      expect(find.text('a1'), findsNothing);
      final second = await tester.startGesture(
        tester.getCenter(handle('b')),
        pointer: 77,
      );
      await tester.pumpAndSettle();
      expect(find.text('a1'), findsOneWidget);
      await second.up();
      await first.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a drop is kept whatever is touched straight after it', (
      tester,
    ) async {
      for (final (next, expected) in [
        (handle('d'), '- [ ] b\n- [ ] a\n- [ ] c\n- [ ] d'),
        (find.byType(Checkbox).last, '- [ ] b\n- [ ] a\n- [ ] c\n- [x] d'),
        (find.text('Add item').last, '- [ ] b\n- [ ] a\n- [ ] c\n- [ ] d'),
      ]) {
        await openNote(tester, '- [ ] a\n- [ ] b\n- [ ] c\n- [ ] d');
        final gesture = await lift(tester, handle('a'), 38);
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(await saved(), expected);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('an item can be dragged after an edit has ended', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a\n- [ ] b\n- [ ] c');
      await tester.tap(find.text('b'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      final gesture = await lift(tester, handle('a'), 38);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(await saved(), '- [ ] b\n- [ ] a\n- [ ] c');
    });

    testWidgets('a drag can start just as another item is tapped, after an '
        'edit has ended', (tester) async {
      await openNote(tester, '- [ ] a\n- [ ] b\n- [ ] c');
      await tester.tap(find.text('b'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(tester.getCenter(handle('a')));
      await tester.pump(const Duration(milliseconds: 50));
      // All before the next frame, which puts the field in c's row.
      await tester.tap(find.text('c'));
      await gesture.moveBy(const Offset(0, 19));
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await gesture.moveBy(const Offset(0, 4));
      }
      await tester.pump(const Duration(milliseconds: 30));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(await saved(), '- [ ] b\n- [ ] a\n- [ ] c');
    });

    testWidgets('an arrow key and then Done, before the next frame', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a\n- [ ] b');
      await tester.tap(find.text('a'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(field(), findsNothing);
      expect(await saved(), '- [ ] a\n- [ ] b');
    });

    testWidgets('a quick flick moves an item', (tester) async {
      await openNote(tester, '- [ ] a\n- [ ] b\n- [ ] c');
      final gesture = await tester.startGesture(tester.getCenter(handle('a')));
      // The second move is after the drag has started, in the same frame.
      await gesture.moveBy(const Offset(0, 19));
      await gesture.moveBy(const Offset(0, 19));
      await gesture.up();
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(await saved(), '- [ ] b\n- [ ] a\n- [ ] c');
    });

    testWidgets('a touch cancelled after the list has gone does no harm', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a\n- [ ] b');
      final gesture = await lift(tester, handle('a'), 20);
      await tester.tap(find.byTooltip('Edit'), pointer: 77);
      await tester.pumpAndSettle();
      expect(_body, findsOneWidget);
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('tapping a handle does nothing', (tester) async {
      await openNote(tester, '- [ ] a\n- [ ] b');
      await tester.tap(handle('a'));
      await tester.pumpAndSettle();
      expect(_body, findsNothing);
      expect(field(), findsNothing);
    });

    testWidgets('a handle held a while before moving still drags', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a\n- [ ] b');
      final gesture = await tester.startGesture(tester.getCenter(handle('b')));
      await tester.pump(const Duration(seconds: 1));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(Offset(0, (apart(tester, 'b', 'a') - 5) / 10));
        await tester.pump(const Duration(milliseconds: 30));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(await saved(), '- [ ] b\n- [ ] a');
    });

    testWidgets('dropped above a sub-item, an item joins it', (tester) async {
      await openNote(tester, '- [ ] a\n  - [ ] a1\n- [ ] b');
      await drag(tester, handle('b'), apart(tester, 'b', 'a1') - 5);
      expect(await saved(), '- [ ] a\n  - [ ] b\n  - [ ] a1');
    });

    testWidgets('dropping an item back where it was saves nothing', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a\n  - [ ] a1\n- [ ] b');
      for (final item in ['a1', 'a']) {
        final gesture = await lift(tester, handle(item), 30);
        await gesture.moveBy(const Offset(0, -28));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
      }
      final doc = await _doc(_lastDb!, 'p1');
      expect(doc['body'], '- [ ] a\n  - [ ] a1\n- [ ] b');
      expect(doc['saveId'], 's0');
      expect(find.text('a1'), findsOneWidget);
    });

    testWidgets('dragging near the bottom edge scrolls the note', (
      tester,
    ) async {
      await openNote(
        tester,
        [for (var i = 0; i < 40; i++) '- [ ] item $i'].join('\n'),
      );
      final gesture = await lift(
        tester,
        handle('item 0'),
        590 - tester.getCenter(handle('item 0')).dy,
      );
      for (var i = 0; i < 180; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      final lines = (await saved()).split('\n');
      expect(lines, hasLength(40));
      expect(lines.indexOf('- [ ] item 0'), greaterThan(25));
    });

    testWidgets('a drag while a blank item is open moves the right item', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a\n- [ ] b\n- [ ] c');
      await tester.tap(find.text('a'));
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(find.byType(Checkbox), findsNWidgets(4));
      await drag(tester, handle('c'), apart(tester, 'c', 'b') - 5);
      expect(await saved(), '- [ ] a\n- [ ] c\n- [ ] b');
      expect(find.byType(Checkbox), findsNWidgets(3));
      expect(field(), findsNothing);
    });

    testWidgets('the item being edited can be dragged, text and all', (
      tester,
    ) async {
      await openNote(tester, '- [ ] a\n- [ ] b\n- [ ] c');
      await tester.tap(find.text('c'));
      await tester.pumpAndSettle();
      await tester.enterText(field(), ' cc');
      await tester.pump();
      await drag(
        tester,
        find.byTooltip('Reorder').last,
        apart(tester, 'b', 'a') * 2 - 5,
      );
      expect(tester.takeException(), isNull);
      expect(await saved(), '- [ ] cc\n- [ ] a\n- [ ] b');
    });

    testWidgets('a remote save during a drag cancels it', (tester) async {
      for (final theirs in ['- [ ] x\n- [ ] y\n- [ ] z', 'Just text']) {
        await openNote(tester, '- [ ] a\n- [ ] b\n- [ ] c');
        final gesture = await lift(
          tester,
          handle('c'),
          apart(tester, 'c', 'a') - 5,
        );
        await _lastDb!.collection('pages').doc('p1').update({
          'body': theirs,
          'saveId': 'r1',
          'baseSaveId': 's0',
        });
        await tester.pumpAndSettle();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final doc = await _doc(_lastDb!, 'p1');
        expect(doc['body'], theirs);
        expect(doc['saveId'], 'r1');
        expect(
          find.text(theirs.split('\n').first.split('] ').last),
          findsOneWidget,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('items in the fold have no handle', (tester) async {
      await openNote(tester, '- [ ] a\n- [x] b');
      await tester.tap(find.byTooltip('Show checked'));
      await tester.pumpAndSettle();
      expect(find.byType(Checkbox), findsNWidgets(2));
      expect(find.byTooltip('Reorder'), findsOneWidget);
    });

    testWidgets("the screen reader's move down takes a parent past the next "
        'item', (tester) async {
      final semantics = tester.ensureSemantics();
      await openNote(tester, '- [ ] a\n  - [ ] a1\n- [ ] b\n- [ ] c');
      final node = tester.getSemantics(find.text('a'));
      SemanticsNode? row = node;
      const down = CustomSemanticsAction(label: 'Move down');
      final id = CustomSemanticsAction.getIdentifier(down);
      while (row != null &&
          !(row.getSemanticsData().customSemanticsActionIds ?? []).contains(
            id,
          )) {
        row = row.parent;
      }
      tester.binding.performSemanticsAction(
        SemanticsActionEvent(
          type: SemanticsAction.customAction,
          viewId: tester.view.viewId,
          nodeId: row!.id,
          arguments: id,
        ),
      );
      await tester.pumpAndSettle();
      expect(await saved(), '- [ ] b\n- [ ] a\n  - [ ] a1\n- [ ] c');
      semantics.dispose();
    });

    testWidgets('an item being edited keeps its place when scrolled out of '
        'sight and back', (tester) async {
      await openNote(
        tester,
        [for (var i = 0; i < 80; i++) '- [ ] item $i'].join('\n'),
      );
      await tester.tap(find.text('item 0'));
      await tester.pumpAndSettle();
      final scroll = find.byType(CustomScrollView);
      await tester.drag(scroll, const Offset(0, -2000));
      await tester.pumpAndSettle();
      await tester.drag(scroll, const Offset(0, 2000));
      await tester.pumpAndSettle();
      expect(field(), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.enterText(field(), ' first');
      await _waitForSave(tester);
      expect(await saved(), startsWith('- [ ] first\n- [ ] item 1\n'));
    });

    testWidgets('Checklist far down a long note edits that line', (
      tester,
    ) async {
      final lines = [for (var i = 0; i < 200; i++) '- [ ] item $i'];
      await openNote(tester, lines.join('\n'));
      await _edit(tester);
      await tester.tap(find.text('Checklist'));
      await tester.pumpAndSettle();
      expect(field(), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(
        tester.getBottomLeft(field()).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.text('Done')).dy),
      );
    });
  });

  testWidgets('a remote save arriving during unsaved typing does not change '
      'the next save\'s baseSaveId', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(db, 'p1', title: 'Plan', folderId: 'f', body: 'one');
    await pumpHome(tester, db);
    await _open(tester, 'Ideas', 'Plan');
    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();

    await tester.enterText(_body, 'one two');
    await tester.pump(const Duration(milliseconds: 100));
    await db.collection('pages').doc('p1').update({
      'body': 'theirs',
      'saveId': 'r1',
      'baseSaveId': 's0',
    });
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('one two'), findsOneWidget);

    await _waitForSave(tester);
    final saved = await _doc(db, 'p1');
    expect(saved['body'], 'one two');
    expect(saved['baseSaveId'], 's0');

    // With no unsaved typing, the next remote save replaces the text.
    await db.collection('pages').doc('p1').update({
      'body': 'later',
      'saveId': 'r2',
      'baseSaveId': saved['saveId'],
    });
    await tester.pumpAndSettle();
    expect(find.text('later'), findsOneWidget);
    await tester.enterText(_body, 'later, more');
    await _waitForSave(tester);
    expect((await _doc(db, 'p1'))['baseSaveId'], 'r2');
  });

  testWidgets('a refused save names the copy and reloads the server\'s text', (
    tester,
  ) async {
    final db = await memberDb();
    final pages = ScriptedPages(db)
      ..onSave = (_) async {
        // The other person saved first.
        await db.collection('pages').doc('p1').update({
          'body': 'theirs',
          'saveId': 'r1',
        });
        throw const NoteConflict();
      };
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(db, 'p1', title: 'Plan', folderId: 'f', body: 'one');
    await pumpApp(
      tester,
      signedIn(),
      db: db,
      overrides: [pageRepositoryProvider.overrideWithValue(pages)],
    );
    await _open(tester, 'Ideas', 'Plan');
    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(_body, 'mine');
    await _waitForSave(tester);

    expect(find.text(_copiedMessage), findsOneWidget);
    // Told once, though both the save and the saver's copies stream report it.
    await _snackBarTimesOut(tester);
    expect(find.text(_copiedMessage), findsNothing);
    expect(find.text('theirs'), findsOneWidget);
    final copies = await pagesTitled(db, 'Plan (conflicted copy)');
    expect(copies.single['body'], 'mine');
    // The next save is based on the server's version.
    pages.onSave = null;
    await tester.enterText(_body, 'theirs, and mine');
    await _waitForSave(tester);
    expect(pages.saves.last.baseSaveId, 'r1');
  });

  testWidgets('a refused save whose copy can\'t be made offline keeps the '
      'editor on its text; the retry\'s copy is announced once and the editor '
      'switches to the server\'s text', (tester) async {
    final db = await memberDb();
    final drafts = MemoryDraftStore();
    final timers = <FakeTimer>[];
    var online = false;
    final pages = ScriptedPages(db)
      ..onSave = (_) async {
        // The other person saved first.
        await db.collection('pages').doc('p1').update({
          'body': 'theirs',
          'saveId': 'r1',
        });
        throw const NoteConflict();
      };
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(db, 'p1', title: 'Plan', folderId: 'f', body: 'one');
    await pumpApp(
      tester,
      signedIn(),
      db: db,
      overrides: [
        pageRepositoryProvider.overrideWithValue(pages),
        noteSaverProvider.overrideWith(
          (ref) => NoteSaver(
            pages,
            drafts,
            uid,
            waitForPendingWrites: () async {},
            // The signal drops right after the refusal.
            fetchFromServer: (id) async => online
                ? pages.fetchFromServer(id)
                : throw firebaseError('unavailable'),
            startTimer: (delay, callback) {
              final t = FakeTimer(delay, callback);
              timers.add(t);
              return t;
            },
          ),
        ),
      ],
    );
    await _open(tester, 'Ideas', 'Plan');
    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(_body, 'mine');
    await _waitForSave(tester);

    // Refused, no copy yet: the editor keeps its text, though the page now
    // shows their save.
    expect(
      find.text(
        'Someone else changed this note. Your version is kept on this device '
        'and will be saved as a copy.',
      ),
      findsOneWidget,
    );
    expect(find.text('mine'), findsOneWidget);
    expect(timers, hasLength(1));

    // Typing goes on; it is saved on the refused base and folds into the
    // same draft.
    await tester.enterText(_body, 'mine, and more');
    await _waitForSave(tester);
    expect(pages.saves.map((s) => s.baseSaveId), ['s0', pages.saves[0].saveId]);
    expect(drafts.drafts['p1']?.body, 'mine, and more');
    expect(timers, hasLength(1), reason: 'one retry waiting, not two');
    await _snackBarTimesOut(tester);

    online = true;
    timers.single.fire();
    await tester.pumpAndSettle();

    final copies = await pagesTitled(db, 'Plan (conflicted copy)');
    expect(copies.single['body'], 'mine, and more');
    expect(drafts.drafts, isEmpty);
    expect(find.text(_copiedMessage), findsOneWidget);
    expect(tester.widget<TextField>(_body).controller!.text, 'theirs');
    await _snackBarTimesOut(tester);
    expect(find.text(_copiedMessage), findsNothing);

    // The next save is based on the server's version.
    pages.onSave = null;
    await tester.enterText(_body, 'theirs, and mine');
    await _waitForSave(tester);
    expect(pages.saves.last.baseSaveId, 'r1');
    expect(await pagesTitled(db, 'Plan (conflicted copy)'), hasLength(1));
  });

  testWidgets('a copy of an older save doesn\'t end the refused state while '
      'a newer save waits for its copy', (tester) async {
    final env = _Refusing(await memberDb());
    final ack = Completer<void>();
    var creates = 0;
    env.pages.onCreateWritten = () =>
        creates++ == 0 ? ack.future : Future.value();
    await env.pump(tester);
    await _open(tester, 'Ideas', 'Plan');
    await _edit(tester);

    // S1 is refused; its copy is written but not yet confirmed.
    await tester.enterText(_body, 'one A');
    await _waitForSave(tester);
    // S2 is refused too, and its copy can't be made: the signal dropped.
    env.online = false;
    await tester.enterText(_body, 'one A B');
    await _waitForSave(tester);
    final s1 = env.pages.saves[0].saveId;
    final s2 = env.pages.saves[1].saveId;
    expect(env.pages.saves[1].baseSaveId, s1);

    // copy-S1 is confirmed and announced: it doesn't hold S2's text.
    ack.complete();
    await tester.pumpAndSettle();
    expect(await env.body('copy-$s1'), 'one A');
    expect(_editorText(tester), 'one A B');
    expect(env.drafts.drafts['p1']?.saveId, s2);
    expect(env.drafts.drafts['p1']?.body, 'one A B');

    // Still refused: a remote save doesn't replace the text.
    await env.db.collection('pages').doc('p1').update({
      'body': 'theirs again',
      'saveId': 'r2',
    });
    await tester.pumpAndSettle();
    expect(_editorText(tester), 'one A B');

    env.online = true;
    env.timers.last.fire();
    await tester.pumpAndSettle();
    expect(await env.body('copy-$s2'), 'one A B');
    expect(await env.copies(), hasLength(2));
    expect(env.drafts.drafts, isEmpty);
    expect(_editorText(tester), 'theirs again');
  });

  testWidgets('reopening a note whose refused save has no copy yet continues '
      'its draft', (tester) async {
    final env = _Refusing(await memberDb())..online = false;
    await env.pump(tester);
    await _open(tester, 'Ideas', 'Plan');
    await _edit(tester);
    await tester.enterText(_body, 'mine');
    await _waitForSave(tester);
    final s1 = env.pages.saves.single.saveId;

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plan'));
    await tester.pumpAndSettle();
    // The draft's text, not the server's.
    expect(find.text('mine'), findsOneWidget);
    expect(find.text('theirs'), findsNothing);

    await _edit(tester);
    await tester.enterText(_body, 'mine, and more');
    await _waitForSave(tester);
    expect(env.pages.saves.last.baseSaveId, s1);
    expect(env.pages.saves.map((s) => s.baseSaveId), isNot(contains('r1')));
    expect(env.drafts.drafts['p1']?.body, 'mine, and more');

    env.online = true;
    env.timers.last.fire();
    await tester.pumpAndSettle();
    final copies = await env.copies();
    expect(copies.single['body'], 'mine, and more');
    expect(_editorText(tester), 'theirs');
  });

  testWidgets('reopening a note whose draft\'s save landed shows it normally '
      'and clears the draft', (tester) async {
    final env = _Refusing(await memberDb());
    env.pages.onSave = null;
    // Saved as s0, but the app closed before the draft was cleared.
    await env.drafts.write(
      const NoteDraft(pageId: 'p1', body: 'one', baseSaveId: 'b', saveId: 's0'),
    );
    await env.pump(tester);
    await _open(tester, 'Ideas', 'Plan');
    expect(find.text('one'), findsOneWidget);
    expect(env.drafts.drafts, isEmpty);
    expect(await env.copies(), isEmpty);

    await _edit(tester);
    await tester.enterText(_body, 'one, two');
    await _waitForSave(tester);
    expect(env.pages.saves.single.baseSaveId, 's0');
  });

  testWidgets('a save refused for a waiting draft keeps the editor\'s text as '
      'a copy, then switches to that draft', (tester) async {
    final env = _Refusing(await memberDb())..online = false;
    env.pages.onSave = null;
    await env.pump(tester);
    await _open(tester, 'Ideas', 'Plan');
    await _edit(tester);
    // A draft appears that this editor didn't grow from (it shouldn't).
    await env.drafts.write(
      const NoteDraft(
        pageId: 'p1',
        body: 'waiting text',
        baseSaveId: 's0',
        saveId: 'w1',
      ),
    );
    await tester.enterText(_body, 'one, typed');
    await _waitForSave(tester);
    expect(env.pages.saves, isEmpty);
    expect(env.drafts.drafts['p1']?.saveId, 'w1');
    expect(env.drafts.drafts['p1']?.body, 'waiting text');
    expect(_editorText(tester), 'waiting text');
    // The typing it replaced is kept as a copy, right after the original.
    final copies = await env.copies();
    expect(copies.single['body'], 'one, typed');
    expect((copies.single['folderPos'] as Map)[uid], {
      'folderId': 'f',
      'position': 2048,
    });
    expect(find.text(_copiedMessage), findsOneWidget);

    await tester.enterText(_body, 'waiting text, more');
    await _waitForSave(tester);
    expect(env.pages.saves.single.baseSaveId, 'w1');
  });

  testWidgets('closing the screen when its last save meets a waiting draft '
      'keeps the closing text as a copy', (tester) async {
    final env = _Refusing(await memberDb())..online = false;
    env.pages.onSave = null;
    await env.pump(tester);
    await _open(tester, 'Ideas', 'Plan');
    await _edit(tester);
    await env.drafts.write(
      const NoteDraft(
        pageId: 'p1',
        body: 'waiting text',
        baseSaveId: 's0',
        saveId: 'w1',
      ),
    );
    // Closed before the pause: the save is made as the screen goes.
    await tester.enterText(_body, 'closing text');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(_body, findsNothing);

    expect(env.pages.saves, isEmpty);
    expect(env.drafts.drafts['p1']?.body, 'waiting text');
    final copies = await env.copies();
    expect(copies.single['body'], 'closing text');
  });

  testWidgets('an editor opened refused from a draft whose save then lands '
      'takes remote changes again', (tester) async {
    final env = _Refusing(await memberDb());
    env.pages.onSave = null;
    final settled = Completer<void>();
    env.waitForPendingWrites = () => settled.future;
    // A save queued in an earlier run, not yet on the server.
    await env.drafts.write(
      const NoteDraft(
        pageId: 'p1',
        body: 'queued text',
        baseSaveId: 's0',
        saveId: 'q1',
      ),
    );
    await env.pump(tester);
    await _open(tester, 'Ideas', 'Plan');
    expect(find.text('queued text'), findsOneWidget);

    // It lands; reconcile confirms it and clears the draft.
    await env.db.collection('pages').doc('p1').update({
      'body': 'queued text',
      'saveId': 'q1',
      'baseSaveId': 's0',
      'lastSaveBy.$uid': 'q1',
    });
    settled.complete();
    await tester.pumpAndSettle();
    expect(env.drafts.drafts, isEmpty);

    // Not refused any more: someone else's save shows.
    await env.db.collection('pages').doc('p1').update({
      'body': 'theirs, later',
      'saveId': 'r2',
      'baseSaveId': 'q1',
    });
    await tester.pumpAndSettle();
    expect(find.text('theirs, later'), findsOneWidget);
  });

  testWidgets('a note too long to save says so and keeps the text', (
    tester,
  ) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(db, 'p1', title: 'Plan', folderId: 'f', body: 'one');
    await pumpHome(tester, db);
    await _open(tester, 'Ideas', 'Plan');
    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
    final long = '€' * 300001;
    await tester.enterText(_body, long);
    await _waitForSave(tester);
    expect(find.text('This note is too long to save.'), findsOneWidget);
    expect((await _doc(db, 'p1'))['body'], 'one');
    expect(tester.widget<TextField>(_body).controller!.text, long);
  });

  testWidgets('closing a note too long to save asks first: Keep editing stays, '
      'Discard changes closes without saving', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(db, 'p1', title: 'Plan', folderId: 'f', body: 'one');
    await pumpHome(tester, db);
    await _open(tester, 'Ideas', 'Plan');
    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(_body, '€' * 300001);
    await tester.pump();

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Note too long to save'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Note too long to save'), findsNothing);
    expect(_body, findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard changes'));
    await tester.pumpAndSettle();
    expect(_body, findsNothing);
    expect(find.text('Plan'), findsOneWidget); // the folder's list
    expect((await _doc(db, 'p1'))['body'], 'one');
  });

  testWidgets('Move to folder goes after a page this version can\'t show', (
    tester,
  ) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Ideas', 1024);
    await seedFolder(db, 'b', 'Work', 2048);
    await seedNote(db, 'p1', title: 'Plan', folderId: 'a', position: 1024);
    await seedNote(db, 'hidden', folderId: 'b', position: 4096);
    await db.doc('pages/hidden').update({'kind': 'recipe'});
    await pumpHome(tester, db);
    await _open(tester, 'Ideas', 'Plan');
    await tester.tap(find.byTooltip('Note menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Work'));
    await tester.pumpAndSettle();
    expect(((await _doc(db, 'p1'))['folderPos'] as Map)[uid], {
      'folderId': 'b',
      'position': 5120,
    });
  });

  testWidgets('Move to folder changes this user\'s placement', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'a', 'Ideas', 1024);
    await seedFolder(db, 'b', 'Work', 2048);
    await seedNote(db, 'p1', title: 'Plan', folderId: 'a', position: 1024);
    await seedNote(db, 'p2', title: 'Other', folderId: 'b', position: 1024);
    await db.collection('pages').doc('p1').update({
      'folderPos.u2': {'folderId': 'theirs', 'position': 5},
    });
    final before = await _doc(db, 'p1');
    await pumpHome(tester, db);
    await _open(tester, 'Ideas', 'Plan');

    await tester.tap(find.byTooltip('Note menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Work'));
    await tester.pumpAndSettle();

    final after = await _doc(db, 'p1');
    final folderPos = after['folderPos'] as Map;
    expect(folderPos[uid], {'folderId': 'b', 'position': 2048});
    expect(folderPos['u2'], {'folderId': 'theirs', 'position': 5});
    expect(after['updatedAt'], before['updatedAt']);
  });
}
