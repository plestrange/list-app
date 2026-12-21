import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/models.dart';
import 'package:lists/data/page_repository.dart';
import 'package:lists/notes/draft_store.dart';
import 'package:lists/notes/note_saver.dart';

import '../fake_auth.dart';
import '../folders/helpers.dart';
import 'helpers.dart';

const _copyTitle = 'Shopping ideas (conflicted copy)';

void main() {
  late FakeFirebaseFirestore db;
  late ScriptedPages pages;
  late MemoryDraftStore drafts;
  late NoteSaver saver;
  late Page page;

  setUp(() async {
    db = FakeFirebaseFirestore();
    pages = ScriptedPages(db);
    drafts = MemoryDraftStore();
    saver = NoteSaver(pages, drafts, uid, waitForPendingWrites: () async {});
    await seedNote(
      db,
      'p1',
      title: 'Shopping ideas',
      body: 'milk',
      folderId: 'f',
      position: 1024,
    );
    await seedNote(db, 'p2', title: 'Next', folderId: 'f', position: 2048);
    page = await loadPage(db, 'p1');
  });

  test('a confirmed save clears the draft, which was written first', () async {
    NoteDraft? draftDuringSave;
    pages.onSave = (_) async => draftDuringSave = await drafts.read('p1');
    await saver.save(page, 'milk, eggs', baseSaveId: 's0', saveId: 's1');
    expect(draftDuringSave?.body, 'milk, eggs');
    expect(draftDuringSave?.baseSaveId, 's0');
    expect(draftDuringSave?.saveId, 's1');
    expect(pages.saves.single, (
      body: 'milk, eggs',
      baseSaveId: 's0',
      saveId: 's1',
    ));
    expect(await drafts.read('p1'), isNull);
  });

  test('a confirmed save keeps a newer save\'s draft', () async {
    final first = Completer<void>();
    // The second save stays queued (offline).
    pages.onSave = (i) => i == 0 ? first.future : Completer<void>().future;
    final a = saver.save(page, 'one', baseSaveId: 's0', saveId: 's1');
    await pumpEventQueue();
    unawaited(saver.save(page, 'two', baseSaveId: 's1', saveId: 's2'));
    await pumpEventQueue();
    first.complete();
    await a;
    expect((await drafts.read('p1'))?.body, 'two');
  });

  test('a confirmed save keeps a later save\'s draft even when the text is '
      'the same', () async {
    // Offline: s1 = A, s2 = B, s3 = A. s1 is confirmed, then s3 is refused.
    final pending = <Completer<void>>[];
    pages.onSave = (_) {
      final c = Completer<void>();
      pending.add(c);
      return c.future;
    };
    final results = <Future<Object?>>[];
    var base = 's0';
    for (final (i, body) in ['A', 'B', 'A'].indexed) {
      final id = 's${i + 1}';
      results.add(
        saver
            .save(page, body, baseSaveId: base, saveId: id)
            .then<Object?>((_) => null, onError: (Object e) => e),
      );
      base = id;
      await pumpEventQueue();
    }
    pending[0].complete();
    await results[0];
    expect((await drafts.read('p1'))?.saveId, 's3');
    pending[1].completeError(const NoteConflict());
    pending[2].completeError(const NoteConflict());
    await Future.wait(results);
    final copies = await pagesTitled(db, _copyTitle);
    expect(copies.single['body'], 'A');
  });

  test('a refused save creates "Shopping ideas (conflicted copy)" with the '
      'unsaved text, in the same folder, and clears the draft', () async {
    pages.onSave = (_) async => throw const NoteConflict();
    await expectLater(
      saver.save(page, 'milk, eggs', baseSaveId: 's0', saveId: 's1'),
      throwsA(
        isA<ConflictCopied>().having((c) => c.title, 'title', _copyTitle),
      ),
    );
    final copies = await pagesTitled(db, _copyTitle);
    expect(copies, hasLength(1));
    expect(copies.single['body'], 'milk, eggs');
    final placement = (copies.single['folderPos'] as Map)[uid] as Map;
    expect(placement['folderId'], 'f');
    // Right after the original, before the page that followed it.
    expect(placement['position'], allOf(greaterThan(1024), lessThan(2048)));
    expect(await drafts.read('p1'), isNull);
  });

  test('a chain of five refused autosaves makes one copy, with the latest '
      'text', () async {
    final pending = <Completer<void>>[];
    pages.onSave = (_) {
      final c = Completer<void>();
      pending.add(c);
      return c.future;
    };
    final results = <Future<Object?>>[];
    var base = 's0';
    for (var i = 1; i <= 5; i++) {
      final id = 's$i';
      results.add(
        saver
            .save(page, 'v$i', baseSaveId: base, saveId: id)
            .then<Object?>((_) => null, onError: (Object e) => e),
      );
      base = id;
      await pumpEventQueue();
    }
    expect(pending, hasLength(5));
    expect(
      [for (final s in pages.saves) s.baseSaveId],
      ['s0', 's1', 's2', 's3', 's4'],
    );
    for (final c in pending) {
      c.completeError(const NoteConflict());
    }
    final outcomes = await Future.wait(results);
    expect(outcomes.whereType<ConflictCopied>(), hasLength(1));
    expect(outcomes.where((o) => o != null && o is! ConflictCopied), isEmpty);
    final copies = await pagesTitled(db, _copyTitle);
    expect(copies, hasLength(1));
    expect(copies.single['body'], 'v5');
    expect(await drafts.read('p1'), isNull);
  });

  test('a failure other than permission-denied keeps the draft and reports an '
      'error, with no copy', () async {
    pages.onSave = (_) async => throw firebaseError('unavailable');
    await expectLater(
      saver.save(page, 'milk, eggs', baseSaveId: 's0', saveId: 's1'),
      throwsA(
        isA<Exception>().having((e) => e is ConflictCopied, 'copied', false),
      ),
    );
    expect((await drafts.read('p1'))?.body, 'milk, eggs');
    expect(await pagesTitled(db, _copyTitle), isEmpty);
  });

  test(
    'a body over 900,000 UTF-8 bytes is not saved and the editor says so',
    () async {
      // 300,001 euro signs: well under 900,000 characters, but 900,003 bytes.
      for (final body in ['a' * 900001, '€' * 300001]) {
        expect(NoteSaver.isTooLong(body), isTrue);
        await expectLater(
          saver.save(page, body, baseSaveId: 's0', saveId: 's1'),
          throwsA(isA<NoteTooLong>()),
        );
      }
      expect(pages.saves, isEmpty);
      expect(await drafts.read('p1'), isNull);
      expect(NoteSaver.isTooLong('€' * 300000), isFalse);
      await saver.save(page, '€' * 300000, baseSaveId: 's0', saveId: 's1');
      expect(pages.saves, hasLength(1));
    },
  );

  group('reconcile after a restart', () {
    Future<void> draft(String pageId, String body, String saveId) =>
        drafts.write(
          NoteDraft(
            pageId: pageId,
            body: body,
            baseSaveId: 's0',
            saveId: saveId,
          ),
        );

    test('lastSaveBy[uid] is the draft\'s saveId, even after two later saves '
        'by someone else: draft cleared, no copy', () async {
      await seedNote(
        db,
        'p3',
        title: 'Shopping ideas',
        body: 'theirs, again',
        saveId: 't2',
        lastSaveBy: {uid: 'mine', 'u2': 't2'},
      );
      await draft('p3', 'mine', 'mine');
      await saver.reconcile();
      expect(drafts.drafts, isEmpty);
      expect(await pagesTitled(db, _copyTitle), isEmpty);
    });

    test('the bodies match: draft cleared, no copy', () async {
      await draft('p1', 'milk', 'lost');
      await saver.reconcile();
      expect(drafts.drafts, isEmpty);
      expect(await pagesTitled(db, _copyTitle), isEmpty);
    });

    test('page gone: a new private note in Unfiled', () async {
      await draft('gone', 'rescued', 's1');
      await saver.reconcile();
      expect(drafts.drafts, isEmpty);
      final notes = await pagesTitled(db, 'Untitled (conflicted copy)');
      expect(notes, hasLength(1));
      expect(notes.single['body'], 'rescued');
      expect(notes.single['ownerUid'], uid);
      expect(notes.single['sharedWith'], isEmpty);
      final placement = (notes.single['folderPos'] as Map)[uid] as Map;
      expect(placement['folderId'], isNull);
    });

    test('read refused (unshared): a new private note in Unfiled', () async {
      saver = NoteSaver(
        pages,
        drafts,
        uid,
        waitForPendingWrites: () async {},
        fetchFromServer: (_) async => throw firebaseError('permission-denied'),
      );
      await draft('p1', 'rescued', 's1');
      await saver.reconcile();
      expect(drafts.drafts, isEmpty);
      final notes = await pagesTitled(db, 'Untitled (conflicted copy)');
      expect(notes.single['body'], 'rescued');
    });

    test('neither matches and bodies differ: copy made', () async {
      await draft('p1', 'milk, eggs', 's1');
      await saver.reconcile();
      expect(drafts.drafts, isEmpty);
      final copies = await pagesTitled(db, _copyTitle);
      expect(copies.single['body'], 'milk, eggs');
      final placement = (copies.single['folderPos'] as Map)[uid] as Map;
      expect(placement['folderId'], 'f');
    });

    test('offline: draft kept', () async {
      saver = NoteSaver(
        pages,
        drafts,
        uid,
        // Queued writes never settle while offline.
        waitForPendingWrites: () => Completer<void>().future,
      );
      await draft('p1', 'milk, eggs', 's1');
      unawaited(saver.reconcile());
      await pumpEventQueue();
      expect(drafts.drafts, hasLength(1));
      expect(await pagesTitled(db, _copyTitle), isEmpty);
    });

    test('the server read fails: draft kept', () async {
      saver = NoteSaver(
        pages,
        drafts,
        uid,
        waitForPendingWrites: () async {},
        fetchFromServer: (_) async => throw firebaseError('unavailable'),
      );
      await draft('p1', 'milk, eggs', 's1');
      await saver.reconcile();
      expect(drafts.drafts, hasLength(1));
      expect(await pagesTitled(db, _copyTitle), isEmpty);
    });
  });

  testWidgets('reconcile runs once the members gate passes', (tester) async {
    final db = await memberDb();
    final drafts = MemoryDraftStore();
    await drafts.write(
      const NoteDraft(
        pageId: 'gone',
        body: 'rescued',
        baseSaveId: 's0',
        saveId: 's1',
      ),
    );
    await pumpApp(
      tester,
      signedIn(),
      db: db,
      overrides: [
        noteSaverProvider.overrideWith(
          (ref) => NoteSaver(
            PageRepository(db),
            drafts,
            uid,
            waitForPendingWrites: () async {},
          ),
        ),
      ],
    );
    expect(drafts.drafts, isEmpty);
    final notes = await pagesTitled(db, 'Untitled (conflicted copy)');
    expect(notes.single['body'], 'rescued');
  });
}
