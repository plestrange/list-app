import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/page_repository.dart';
import 'package:lists/notes/note_saver.dart';
import 'package:lists/notes/note_screen.dart';

import '../fake_auth.dart';
import '../folders/helpers.dart';
import 'helpers.dart';

const _pause = Duration(milliseconds: 800);

Future<Map<String, Object?>> _doc(FakeFirebaseFirestore db, String id) async =>
    (await db.collection('pages').doc(id).get()).data()!;

/// Opens home, then the folder [folder], then the page [title].
Future<void> _open(WidgetTester tester, String folder, String title) async {
  await tester.tap(find.text(folder));
  await tester.pumpAndSettle();
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
}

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

void main() {
  testWidgets('a new note opens in edit mode; typing saves after the pause '
      'from the page\'s saveId', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(db, 'p1', title: 'Old', folderId: 'f', position: 1024);
    await pumpHome(tester, db);
    await tester.tap(find.text('Ideas'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New note'));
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
    expect(
      [
        for (final c in tester.widgetList<Checkbox>(find.byType(Checkbox)))
          c.value,
      ],
      [false, true, false],
    );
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
