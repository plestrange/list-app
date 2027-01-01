import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/foundation.dart';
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

  test('a draft that the saver before a sign-out clears is no longer counted', () async {
    // Offline: saved, signed out and signed in again, which makes a new saver.
    final (written, sent) = (Completer<void>(), Completer<void>());
    pages.onSave = (_) => written.future;
    final before = saver.save(page, 'new', baseSaveId: 's0', saveId: 's1');
    await pumpEventQueue();
    saver.dispose();
    final now = NoteSaver(
      pages,
      drafts,
      uid,
      waitForPendingWrites: () => sent.future,
    );
    addTearDown(now.dispose);
    final settled = now.reconcile();
    await pumpEventQueue();
    expect(now.hasDrafts.value, isTrue);
    // Online.
    written.complete();
    await before;
    sent.complete();
    await settled;
    expect(now.hasDrafts.value, isFalse);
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

  test(
    'a save not grown from the page\'s draft leaves the draft alone, saves '
    'nothing, keeps its own text as a copy and throws DraftPending',
    () async {
      const waiting = NoteDraft(
        pageId: 'p1',
        body: 'refused, no copy yet',
        baseSaveId: 's0',
        saveId: 's1',
      );
      await drafts.write(waiting);
      await expectLater(
        saver.save(
          page,
          'on the server\'s text',
          baseSaveId: 'r1',
          saveId: 's2',
        ),
        throwsA(
          isA<DraftPending>()
              .having((e) => e.draft.saveId, 'draft', 's1')
              .having((e) => e.copy?.title, 'copy', _copyTitle),
        ),
      );
      expect(drafts.drafts['p1']?.body, 'refused, no copy yet');
      expect(pages.saves, isEmpty);
      // The save itself kept its text, right after the original.
      final copies = await pagesTitled(db, _copyTitle);
      expect(copies.single['body'], 'on the server\'s text');
      final placement = (copies.single['folderPos'] as Map)[uid] as Map;
      expect(placement['folderId'], 'f');
      expect(placement['position'], allOf(greaterThan(1024), lessThan(2048)));
      // Grown from it: allowed.
      await saver.save(
        page,
        'refused, and more',
        baseSaveId: 's1',
        saveId: 's3',
      );
      expect(pages.saves.single.baseSaveId, 's1');
    },
  );

  test('a save not grown from the draft but with the draft\'s text makes no '
      'copy', () async {
    await drafts.write(
      const NoteDraft(
        pageId: 'p1',
        body: 'same text',
        baseSaveId: 's0',
        saveId: 's1',
      ),
    );
    await expectLater(
      saver.save(page, 'same text', baseSaveId: 'r1', saveId: 's2'),
      throwsA(isA<DraftPending>().having((e) => e.copy, 'copy', isNull)),
    );
    expect(await pagesTitled(db, _copyTitle), isEmpty);
    expect(drafts.drafts['p1']?.saveId, 's1');
  });

  test('copyText keeps the text even when the folder\'s positions can\'t be '
      'read', () async {
    final broken = _NoPositions(db);
    final copy = await NoteSaver(broken, drafts, uid).copyText(page, 'kept');
    final made = await db.collection('pages').doc(copy.copyId).get();
    expect(made['body'], 'kept');
    expect((made['folderPos'] as Map)[uid], {
      'folderId': 'f',
      'position': 2048,
    });
  });

  test('a refused save creates "Shopping ideas (conflicted copy)" with the '
      'unsaved text, in the same folder, and clears the draft', () async {
    final announced = <ConflictCopied>[];
    saver.copies.listen(announced.add);
    pages.onSave = (_) async => throw const NoteConflict();
    await expectLater(
      saver.save(page, 'milk, eggs', baseSaveId: 's0', saveId: 's1'),
      throwsA(
        isA<ConflictCopied>()
            .having((c) => c.title, 'title', _copyTitle)
            .having((c) => c.pageId, 'pageId', 'p1'),
      ),
    );
    expect([for (final c in announced) c.copyId], ['copy-s1']);
    expect(pages.created, ['copy-s1']);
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

  test('a refused copy keeps the draft; the error is reported', () async {
    pages.onSave = (_) async => throw const NoteConflict();
    pages.onCreateWritten = () async =>
        throw firebaseError('permission-denied');
    await expectLater(
      saver.save(page, 'milk, eggs', baseSaveId: 's0', saveId: 's1'),
      throwsA(
        isA<CopyNotMade>().having(
          (e) => (e.cause as FirebaseException).code,
          'cause',
          'permission-denied',
        ),
      ),
    );
    expect((await drafts.read('p1'))?.saveId, 's1');
  });

  test('a refused save whose copy check fails offline keeps the draft and '
      'retries; online, the retry makes copy-<saveId>', () async {
    final timers = <FakeTimer>[];
    var online = false;
    saver = NoteSaver(
      pages,
      drafts,
      uid,
      waitForPendingWrites: () async {},
      fetchFromServer: (id) async => online
          ? pages.fetchFromServer(id)
          : throw firebaseError('unavailable'),
      startTimer: (delay, callback) {
        final t = FakeTimer(delay, callback);
        timers.add(t);
        return t;
      },
    );
    final announced = <ConflictCopied>[];
    saver.copies.listen(announced.add);
    pages.onSave = (_) async => throw const NoteConflict();
    await expectLater(
      saver.save(page, 'milk, eggs', baseSaveId: 's0', saveId: 's1'),
      throwsA(
        isA<CopyNotMade>().having(
          (e) => (e.cause as FirebaseException).code,
          'cause',
          'unavailable',
        ),
      ),
    );
    expect(announced, isEmpty);
    expect((await drafts.read('p1'))?.saveId, 's1');
    expect(pages.created, isEmpty);
    expect(timers.single.delay, NoteSaver.firstRetryDelay);

    online = true;
    timers.single.fire();
    await pumpEventQueue();
    expect(pages.created, ['copy-s1']);
    expect(
      (await db.collection('pages').doc('copy-s1').get())['body'],
      'milk, eggs',
    );
    // The retry's copy is announced, for the open editor.
    expect(
      [for (final c in announced) (c.pageId, c.copyId)],
      [('p1', 'copy-s1')],
    );
    expect(drafts.drafts, isEmpty);
    expect(timers, hasLength(1));
  });

  test('the draft goes only once the copy is confirmed, and refusals meanwhile '
      'make no second copy', () async {
    final confirmed = Completer<void>();
    pages.onCreateWritten = () => confirmed.future;
    final pending = <Completer<void>>[];
    pages.onSave = (_) {
      final c = Completer<void>();
      pending.add(c);
      return c.future;
    };
    final first = saver
        .save(page, 'v1', baseSaveId: 's0', saveId: 's1')
        .then<Object?>((_) => null, onError: (Object e) => e);
    await pumpEventQueue();
    final second = saver
        .save(page, 'v2', baseSaveId: 's1', saveId: 's2')
        .then<Object?>((_) => null, onError: (Object e) => e);
    await pumpEventQueue();
    pending[0].completeError(const NoteConflict());
    await pumpEventQueue();
    expect((await drafts.read('p1'))?.saveId, 's2');
    pending[1].completeError(const NoteConflict());
    expect(await second, isNull);
    confirmed.complete();
    expect(await first, isA<ConflictCopied>());
    expect(await drafts.read('p1'), isNull);
    final copies = await pagesTitled(db, _copyTitle);
    expect(copies.single['body'], 'v2');
  });

  group('on a shared note', () {
    Future<Page> seedShared({
      required String owner,
      required List<String> sharedWith,
    }) async {
      await seedNote(
        db,
        'p1',
        title: 'Shopping ideas',
        body: 'milk',
        folderId: 'f',
        owner: owner,
        sharedWith: sharedWith,
      );
      return page = await loadPage(db, 'p1');
    }

    Future<Object?> refusedSave() {
      pages.onSave = (_) async => throw const NoteConflict();
      return saver
          .save(page, 'milk, eggs', baseSaveId: 's0', saveId: 's1')
          .then<Object?>((_) => null, onError: (Object e) => e);
    }

    void expectSharedWith(Map<String, Object?> note, List<String> people) {
      expect(note['ownerUid'], uid);
      expect(note['sharedWith'], people);
      expect(note['newFor'], people);
    }

    test('a conflicted copy is shared with everyone else on the '
        'original', () async {
      for (final (owner, sharedWith) in [
        ('u2', [uid]),
        (uid, ['u2']),
      ]) {
        await db.doc('pages/copy-s1').delete();
        await seedShared(owner: owner, sharedWith: sharedWith);
        expect(await refusedSave(), isA<ConflictCopied>());
        final copy = (await pagesTitled(db, _copyTitle)).single;
        expect(copy['body'], 'milk, eggs');
        expectSharedWith(copy, ['u2']);
      }
    });

    test('so is one made by copyText, and one made by reconcile', () async {
      await seedShared(owner: 'u2', sharedWith: [uid]);
      final copy = await saver.copyText(page, 'typed');
      await pumpEventQueue();
      expectSharedWith((await db.doc('pages/${copy.copyId}').get()).data()!, [
        'u2',
      ]);

      await drafts.write(
        const NoteDraft(
          pageId: 'p1',
          body: 'left over',
          baseSaveId: 's0',
          saveId: 's9',
        ),
      );
      await saver.reconcile();
      expectSharedWith((await db.doc('pages/copy-s9').get()).data()!, ['u2']);
    });

    test('a copy of a private note stays private', () async {
      expect(await refusedSave(), isA<ConflictCopied>());
      expectSharedWith((await pagesTitled(db, _copyTitle)).single, []);
    });

    test('a copy goes by who is on the note now, not when it was '
        'opened', () async {
      await seedShared(owner: uid, sharedWith: ['u2']);
      await pages.unsharePage('p1', 'u2');
      expect(await refusedSave(), isA<ConflictCopied>());
      expectSharedWith((await pagesTitled(db, _copyTitle)).single, []);
    });

    test("a copy the rules won't share stays, private", () async {
      await seedShared(owner: 'u2', sharedWith: [uid]);
      pages.onShare = () async => throw firebaseError('permission-denied');
      expect(await refusedSave(), isA<ConflictCopied>());
      await pumpEventQueue();
      expect(await drafts.read('p1'), isNull);
      final copy = (await db.doc('pages/copy-s1').get()).data()!;
      expect(copy['body'], 'milk, eggs');
      expectSharedWith(copy, []);
    });

    // Sent by an app started again since, they get no second try.
    test('a copy is written private and shared after, so that its text never '
        'depends on the sharing', () async {
      await seedShared(owner: 'u2', sharedWith: [uid]);
      final written = <Object?>[];
      pages.onWriteNew = (fields) async => written.add(fields['sharedWith']);
      final copy = await saver.copyText(page, 'typed');
      expect(await refusedSave(), isA<ConflictCopied>());
      await pumpEventQueue();
      expect(written, [isEmpty, isEmpty]);
      for (final id in [copy.copyId, 'copy-s1']) {
        expectSharedWith((await db.doc('pages/$id').get()).data()!, ['u2']);
      }
    });

    test("a copy that can't be written keeps the draft", () async {
      await seedShared(owner: 'u2', sharedWith: [uid]);
      pages.onWriteNew = (_) async => throw firebaseError('unavailable');
      expect(await refusedSave(), isA<CopyNotMade>());
      expect((await drafts.read('p1'))?.saveId, 's1');
    });

    test("a save refused because I'm no longer on the page becomes one private "
        'note', () async {
      await seedShared(owner: 'u2', sharedWith: [uid]);
      saver = NoteSaver(
        pages,
        drafts,
        uid,
        waitForPendingWrites: () async {},
        fetchFromServer: (id) async => throw firebaseError('permission-denied'),
      );
      final refusals = <Completer<void>>[];
      pages.onSave = (_) {
        final c = Completer<void>();
        refusals.add(c);
        return c.future;
      };
      final results = <Future<Object?>>[];
      for (final (i, body) in ['one', 'two', 'three'].indexed) {
        results.add(
          saver
              .save(page, body, baseSaveId: 's$i', saveId: 's${i + 1}')
              .then<Object?>((_) => null, onError: (Object e) => e),
        );
        await pumpEventQueue();
      }
      for (final c in refusals) {
        c.completeError(const NoteConflict());
      }
      // One of them made the note, and says so.
      expect((await Future.wait(results)).nonNulls, [isA<NoteRescued>()]);
      expect(pages.created, ['rescue-s3']);
      final note = (await pagesTitled(db, 'Untitled (conflicted copy)')).single;
      expect(note['body'], 'three');
      expectSharedWith(note, []);
      expect(((note['folderPos']! as Map)[uid] as Map)['folderId'], isNull);
      expect(await pagesTitled(db, _copyTitle), isEmpty);
      expect(await drafts.read('p1'), isNull);
    });

    test('so does one refused because the page is gone', () async {
      await db.doc('pages/p1').delete();
      expect(await refusedSave(), isA<NoteRescued>());
      expect(pages.created, ['rescue-s1']);
    });

    group('typing on after it was unshared,', () {
      setUp(() async {
        await seedShared(owner: 'u2', sharedWith: [uid]);
        saver = NoteSaver(
          pages,
          drafts,
          uid,
          waitForPendingWrites: () async {},
          fetchFromServer: (id) async => id == 'p1'
              ? throw firebaseError('permission-denied')
              : await pages.fetchFromServer(id),
        );
        pages.onSave = (_) async => throw const NoteConflict();
      });

      Future<Object?> save(String body, int n) => saver
          .save(page, body, baseSaveId: 's${n - 1}', saveId: 's$n')
          .then<Object?>((_) => null, onError: (Object e) => e);

      Future<List<Object?>> rescued() async => [
        for (final n in await pagesTitled(db, 'Untitled (conflicted copy)'))
          n['body'],
      ];

      test('while its text is being rescued, makes one note', () async {
        final confirmed = Completer<void>();
        pages.onCreateWritten = () => confirmed.future;
        final saves = [save('one', 1)];
        await pumpEventQueue();
        expect(pages.created, ['rescue-s1']);
        // Two more, the first of them refused before the second is made.
        saves.add(save('two', 2));
        await pumpEventQueue();
        saves.add(save('three', 3));
        await pumpEventQueue();
        confirmed.complete();
        await Future.wait(saves);
        expect(await rescued(), ['three']);
        expect(await drafts.all(), isEmpty);
      });

      test('once its text was rescued, goes into the same note', () async {
        for (final (i, body) in ['one', 'two', 'three'].indexed) {
          expect(await save(body, i + 1), isA<NoteRescued>());
          expect(await rescued(), [body]);
        }
        expect(await drafts.all(), isEmpty);
      });

      for (final (what, change) in <(String, Map<String, Object?>)>[
        ('edited', {'body': 'one, edited', 'saveId': 'e1'}),
        ('put in Trash', {'deletedAt': DateTime(2026, 12, 30)}),
      ]) {
        test('leaves a rescued note alone that was since $what', () async {
          await save('one', 1);
          await db.doc('pages/rescue-s1').update(change);
          await save('two', 2);
          final body = change['body'] ?? 'one';
          expect(await rescued(), unorderedEquals([body, 'two']));
          expect(await drafts.all(), isEmpty);
        });
      }
    });

    test("a save refused while the fetch can't reach the server keeps the "
        'draft and retries', () async {
      await seedShared(owner: 'u2', sharedWith: [uid]);
      final timers = <FakeTimer>[];
      var online = false;
      saver = NoteSaver(
        pages,
        drafts,
        uid,
        waitForPendingWrites: () async {},
        fetchFromServer: (id) async => id != 'p1' || online
            ? pages.fetchFromServer(id)
            : throw firebaseError('unavailable'),
        startTimer: (delay, callback) {
          final t = FakeTimer(delay, callback);
          timers.add(t);
          return t;
        },
      );
      expect(await refusedSave(), isA<CopyNotMade>());
      expect(pages.created, isEmpty);
      expect((await drafts.read('p1'))?.body, 'milk, eggs');

      online = true;
      timers.single.fire();
      await pumpEventQueue();
      expect(await drafts.read('p1'), isNull);
      expectSharedWith((await pagesTitled(db, _copyTitle)).single, ['u2']);
    });

    test("a refused save whose text is already kept doesn't ask the "
        'server', () async {
      saver = NoteSaver(
        pages,
        drafts,
        uid,
        fetchFromServer: (_) async => throw firebaseError('unavailable'),
      );
      pages.onSave = (_) async {
        await drafts.delete('p1'); // an earlier refusal made the copy
        throw const NoteConflict();
      };
      await saver.save(page, 'milk, eggs', baseSaveId: 's0', saveId: 's1');
    });
  });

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

    test('a draft found landed is announced on landed', () async {
      final landed = <({String pageId, String saveId})>[];
      saver.landed.listen(landed.add);
      await draft('p1', 'milk', 's9');
      await saver.reconcile();
      expect(landed, [(pageId: 'p1', saveId: 's9')]);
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

    test('a first reconcile makes the copy under copy-<saveId>', () async {
      await draft('p1', 'milk, eggs', 's1');
      await saver.reconcile();
      final copy = await db.collection('pages').doc('copy-s1').get();
      expect(copy['title'], _copyTitle);
      expect(copy['body'], 'milk, eggs');
      expect(pages.created, ['copy-s1']);
      expect(drafts.drafts, isEmpty);
    });

    test('a copy already made by an earlier run (copy-<saveId>) is not made '
        'again; the draft is cleared', () async {
      await seedNote(db, 'copy-s1', title: _copyTitle, body: 'milk, eggs');
      await draft('p1', 'milk, eggs', 's1');
      await saver.reconcile();
      expect(drafts.drafts, isEmpty);
      expect(pages.created, isEmpty);
      expect(await pagesTitled(db, _copyTitle), hasLength(1));
    });

    test('a rescued note already made by an earlier run (rescue-<saveId>) is '
        'not made again; the draft is cleared', () async {
      const title = 'Untitled (conflicted copy)';
      await seedNote(db, 'rescue-s1', title: title, body: 'rescued');
      await draft('gone', 'rescued', 's1');
      await saver.reconcile();
      expect(drafts.drafts, isEmpty);
      expect(pages.created, isEmpty);
      expect(await pagesTitled(db, title), hasLength(1));
    });

    test('offline at the copy check: the draft is kept and retried', () async {
      final timers = <FakeTimer>[];
      saver = NoteSaver(
        pages,
        drafts,
        uid,
        waitForPendingWrites: () async {},
        fetchFromServer: (id) async => id == 'p1'
            ? pages.fetchFromServer(id)
            : throw firebaseError('unavailable'),
        startTimer: (delay, callback) {
          final t = FakeTimer(delay, callback);
          timers.add(t);
          return t;
        },
      );
      await draft('p1', 'milk, eggs', 's1');
      await saver.reconcile();
      expect(drafts.drafts, hasLength(1));
      expect(await pagesTitled(db, _copyTitle), isEmpty);
      expect(timers.single.delay, NoteSaver.firstRetryDelay);
    });

    test('settles only drafts from before the wait: a draft written during it '
        'is neither copied nor deleted', () async {
      final online = Completer<void>();
      final timers = <FakeTimer>[];
      saver = NoteSaver(
        pages,
        drafts,
        uid,
        waitForPendingWrites: () => online.future,
        startTimer: (delay, callback) {
          final t = FakeTimer(delay, callback);
          timers.add(t);
          return t;
        },
      );
      await draft('p1', 'milk, eggs', 's1');
      final done = saver.reconcile();
      await pumpEventQueue();
      // Saves made while waiting: p1's draft replaced, a new one for p2.
      await draft('p1', 'milk, eggs, bread', 's2');
      await draft('p2', 'unconfirmed', 's3');
      online.complete();
      await done;
      expect(drafts.drafts['p1']?.saveId, 's2');
      expect(drafts.drafts['p2']?.saveId, 's3');
      expect(await pagesTitled(db, _copyTitle), isEmpty);
      expect(await pagesTitled(db, 'Next (conflicted copy)'), isEmpty);
      // They aren't left for the next start: a retry is scheduled.
      expect(timers.single.delay, NoteSaver.firstRetryDelay);
    });

    test('a retry that joins a running reconcile still settles a draft written '
        'after that run took its list', () async {
      final online = Completer<void>();
      final timers = <FakeTimer>[];
      saver = NoteSaver(
        pages,
        drafts,
        uid,
        waitForPendingWrites: () => online.future,
        startTimer: (delay, callback) {
          final t = FakeTimer(delay, callback);
          timers.add(t);
          return t;
        },
      );
      await draft('p1', 'milk', 's1'); // landed: same body as the server's
      final running = saver.reconcile();
      await pumpEventQueue();
      // A refused save's draft, whose copy failed, while the run waits; its
      // retry fires and joins the run.
      await draft('p2', 'unconfirmed', 's3');
      final joined = saver.reconcile();
      online.complete();
      await Future.wait([running, joined]);
      expect(drafts.drafts.keys, ['p2']);

      timers.single.fire();
      await pumpEventQueue();
      expect(drafts.drafts, isEmpty);
      final copies = await pagesTitled(db, 'Next (conflicted copy)');
      expect(copies.single['body'], 'unconfirmed');
    });

    test('a refused copy keeps the draft for the next reconcile; a confirmed '
        'one deletes it', () async {
      final printed = <String?>[];
      final realPrint = debugPrint;
      debugPrint = (message, {wrapWidth}) => printed.add(message);
      addTearDown(() => debugPrint = realPrint);
      await draft('p1', 'milk, eggs', 's1');
      pages.onCreateWritten = () async =>
          throw firebaseError('permission-denied');
      await saver.reconcile();
      expect(drafts.drafts['p1']?.saveId, 's1');
      expect(printed.single, contains('Could not settle the draft for p1'));

      pages.onCreateWritten = null;
      await saver.reconcile();
      expect(drafts.drafts, isEmpty);
    });

    test('runs one at a time', () async {
      final online = Completer<void>();
      var waits = 0;
      saver = NoteSaver(
        pages,
        drafts,
        uid,
        waitForPendingWrites: () {
          waits++;
          return online.future;
        },
      );
      await draft('p1', 'milk, eggs', 's1');
      final a = saver.reconcile();
      final b = saver.reconcile();
      await pumpEventQueue();
      online.complete();
      await Future.wait([a, b]);
      expect(waits, 1);
      expect(await pagesTitled(db, _copyTitle), hasLength(1));
    });

    test('offline at the fetch, then online: the draft settles on a retry, '
        'which waits 5 s, doubling up to 5 minutes', () async {
      final timers = <FakeTimer>[];
      var online = false;
      saver = NoteSaver(
        pages,
        drafts,
        uid,
        waitForPendingWrites: () async {},
        fetchFromServer: (id) async => online
            ? pages.fetchFromServer(id)
            : throw firebaseError('unavailable'),
        startTimer: (delay, callback) {
          final t = FakeTimer(delay, callback);
          timers.add(t);
          return t;
        },
      );
      await draft('p1', 'milk, eggs', 's1');
      await saver.reconcile();
      expect(drafts.drafts, hasLength(1));
      for (var i = 0; i < 8; i++) {
        timers.last.fire();
        await pumpEventQueue();
      }
      expect(
        [for (final t in timers) t.delay.inSeconds],
        [5, 10, 20, 40, 80, 160, 300, 300, 300],
      );
      expect(drafts.drafts, hasLength(1));

      online = true;
      timers.last.fire();
      await pumpEventQueue();
      expect(drafts.drafts, isEmpty);
      expect(await pagesTitled(db, _copyTitle), hasLength(1));
      expect(timers, hasLength(9), reason: 'no retry once settled');
    });

    test('disposing the saver cancels the retry', () async {
      final timers = <FakeTimer>[];
      saver = NoteSaver(
        pages,
        drafts,
        uid,
        waitForPendingWrites: () async {},
        fetchFromServer: (_) async => throw firebaseError('unavailable'),
        startTimer: (delay, callback) {
          final t = FakeTimer(delay, callback);
          timers.add(t);
          return t;
        },
      );
      await draft('p1', 'milk, eggs', 's1');
      await saver.reconcile();
      expect(timers.single.isActive, isTrue);
      saver.dispose();
      expect(timers.single.isActive, isFalse);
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

/// A repository whose list of pages can't be read.
class _NoPositions extends PageRepository {
  _NoPositions(super.db);

  @override
  Stream<List<Page>> watchMyPages(String uid) =>
      Stream.error(firebaseError('unavailable'));
}
