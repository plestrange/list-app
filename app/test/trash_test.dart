import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/models.dart';
import 'package:lists/data/page_repository.dart';
import 'package:lists/data/user_repository.dart';
import 'package:lists/notes/note_screen.dart';

import 'folders/helpers.dart';
import 'notes/helpers.dart';

Future<Map<String, Object?>> _doc(FakeFirebaseFirestore db, String id) async =>
    (await db.collection('pages').doc(id).get()).data()!;

Future<void> _trashedAt(FakeFirebaseFirestore db, String id, DateTime at) => db
    .collection('pages')
    .doc(id)
    .update({'deletedAt': Timestamp.fromDate(at)});

void main() {
  testWidgets('the Moved to Trash bar goes by itself', (t) async {
    final db = await memberDb();
    await seedNote(db, 'p1', title: 'Soup');
    await pumpHome(t, db);
    await t.tap(find.text('Soup'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Note menu'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(find.text('Moved to Trash'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    expect(find.text('Moved to Trash'), findsNothing);
  });

  testWidgets('deleting a note moves it to Trash with a "Moved to Trash" '
      'snackbar; Undo restores it', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(db, 'p1', title: 'Soup', folderId: 'f');
    await pumpHome(tester, db);
    await tester.tap(find.text('Soup'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Note menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    final trashed = await _doc(db, 'p1');
    expect(trashed.containsKey('deletedAt'), isTrue);
    expect(trashed['updatedAt'], Timestamp.fromDate(DateTime(2026, 1, 1)));
    expect(find.byKey(NoteScreen.titleFieldKey), findsNothing);
    expect(find.text('Moved to Trash'), findsOneWidget);
    expect(find.text('Soup'), findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect((await _doc(db, 'p1')).containsKey('deletedAt'), isFalse);
    expect(find.text('Soup'), findsOneWidget);
  });

  test('a page whose deletedAt is present but pending (null) is trashed', () {
    final db = FakeFirebaseFirestore();
    return db
        .collection('pages')
        .doc('a')
        .set({'kind': 'note', 'deletedAt': null})
        .then((_) async {
          final page = Page.fromSnapshot(
            await db.collection('pages').doc('a').get(),
          );
          expect(page.inTrash, isTrue);
          expect(page.deletedAt, isNull);
        });
  });

  test(
    'restorePage deletes the field; trashPage leaves updatedAt alone',
    () async {
      final db = FakeFirebaseFirestore();
      await seedNote(db, 'p1');
      final repo = PageRepository(db);
      await repo.trashPage('p1');
      var d = await _doc(db, 'p1');
      expect(d['deletedAt'], isA<Timestamp>());
      expect(d['updatedAt'], Timestamp.fromDate(DateTime(2026, 1, 1)));
      await repo.restorePage('p1');
      d = await _doc(db, 'p1');
      expect(d.containsKey('deletedAt'), isFalse);
      expect(d['updatedAt'], Timestamp.fromDate(DateTime(2026, 1, 1)));
    },
  );

  test('purgeExpired deletes pages trashed 30+ days ago and keeps newer ones '
      'and untrashed ones', () async {
    final db = FakeFirebaseFirestore();
    final now = DateTime(2026, 6, 1);
    for (final id in ['old', 'exact', 'new', 'live', 'pending', 'theirs']) {
      await seedNote(db, id);
    }
    await _trashedAt(db, 'old', now.subtract(const Duration(days: 45)));
    await _trashedAt(db, 'exact', now.subtract(const Duration(days: 30)));
    await _trashedAt(db, 'new', now.subtract(const Duration(days: 29)));
    await _trashedAt(db, 'theirs', now.subtract(const Duration(days: 45)));
    await db.collection('pages').doc('theirs').update({
      'ownerUid': 'other',
      'sharedWith': [uid],
    });
    await db.collection('pages').doc('pending').update({'deletedAt': null});

    final n = await PageRepository(db).purgeExpired(uid, now: now);

    expect(n, 2);
    final left = (await db.collection('pages').get()).docs.map((d) => d.id);
    expect(left.toSet(), {'new', 'live', 'pending', 'theirs'});
  });

  test('purgeExpired leaves a page of a kind this build has no screen for '
      '(recipe, trashed 45 days ago) alone', () async {
    final db = FakeFirebaseFirestore();
    final now = DateTime(2026, 6, 1);
    await seedNote(db, 'dish');
    await db.collection('pages').doc('dish').update({'kind': 'recipe'});
    await _trashedAt(db, 'dish', now.subtract(const Duration(days: 45)));

    final n = await PageRepository(db).purgeExpired(uid, now: now);

    expect(n, 0);
    expect((await db.collection('pages').doc('dish').get()).exists, isTrue);
  });

  group('emptying Trash of a shopping list', () {
    final now = DateTime(2026, 6, 1);
    final cutoff = now.subtract(const Duration(days: 30));

    /// A list with 2 aisles, 3 remembered items and [entries] entries.
    Future<void> seedList(
      FakeFirebaseFirestore db,
      String id, {
      int entries = 4,
      int? trashedDaysAgo,
    }) async {
      final page = db.collection('pages').doc(id);
      await page.set({
        'kind': 'shopping',
        'title': id,
        'ownerUid': uid,
        if (trashedDaysAgo != null)
          'deletedAt': Timestamp.fromDate(
            now.subtract(Duration(days: trashedDaysAgo)),
          ),
      });
      for (final (name, count) in [
        ('aisles', 2),
        ('rememberedItems', 3),
        ('shoppingEntries', entries),
      ]) {
        for (var i = 0; i < count; i++) {
          await page.collection(name).doc('d$i').set({'name': 'x$i'});
        }
      }
    }

    Future<int> childrenOf(FakeFirebaseFirestore db, String id) async {
      var n = 0;
      for (final name in ['aisles', 'rememberedItems', 'shoppingEntries']) {
        n += (await db.collection('pages/$id/$name').get()).docs.length;
      }
      return n;
    }

    test('deletes everything under it, then the page', () async {
      final db = FakeFirebaseFirestore();
      await seedList(db, 'old', entries: 250, trashedDaysAgo: 45);
      final n = await PageRepository(db).purgeExpired(uid, now: now);
      await pumpEventQueue();
      expect(n, 1);
      expect(await childrenOf(db, 'old'), 0);
      expect((await db.doc('pages/old').get()).exists, isFalse);
    });

    test('keeps a list trashed 29 days ago whole', () async {
      final db = FakeFirebaseFirestore();
      await seedList(db, 'new', trashedDaysAgo: 29);
      expect(await PageRepository(db).purgeExpired(uid, now: now), 0);
      expect(await childrenOf(db, 'new'), 9);
      expect((await db.doc('pages/new').get()).exists, isTrue);
    });

    test('keeps a list whole when the server says it was restored, or trashed '
        'again since', () async {
      final db = FakeFirebaseFirestore();
      await seedList(db, 'restored');
      await seedList(db, 'again', trashedDaysAgo: 1);
      final repo = PageRepository(db);
      for (final id in ['restored', 'again']) {
        expect(await repo.purgeList(id, cutoff), isFalse);
        expect(await childrenOf(db, id), 9);
        expect((await db.doc('pages/$id').get()).exists, isTrue);
      }
      expect(await repo.purgeList('gone', cutoff), isFalse);
    });

    test('stops when the list is restored while it is being emptied', () async {
      final db = FakeFirebaseFirestore();
      await seedList(db, 'l', entries: 450, trashedDaysAgo: 45);
      // Restored from another device as soon as the first entries go.
      var restored = false;
      final sub = db.collection('pages/l/shoppingEntries').snapshots().listen((
        snap,
      ) {
        if (snap.docs.length == 450 || restored) return;
        restored = true;
        db.doc('pages/l').update({'deletedAt': FieldValue.delete()});
      });
      await pumpEventQueue();
      expect(await PageRepository(db).purgeList('l', cutoff), isFalse);
      await pumpEventQueue();
      await sub.cancel();
      expect(restored, isTrue);
      expect(
        (await db.collection('pages/l/shoppingEntries').get()).docs,
        isNotEmpty,
      );
      expect((await db.doc('pages/l').get()).exists, isTrue);
    });

    // The device's clock is the real one, months past the server's time here.
    testWidgets(
      "the startup purge goes by the server's time, not the phone's",
      (t) async {
        final db = await memberDb();
        await seedList(db, 'l');
        await _trashedAt(db, 'l', DateTime(2026, 2, 1));
        final users = _ServerTime(db, DateTime(2026, 2, 10));
        await pumpHome(
          t,
          db,
          overrides: [userRepositoryProvider.overrideWithValue(users)],
        );
        expect(await childrenOf(db, 'l'), 9);
        expect((await db.doc('pages/l').get()).exists, isTrue);
      },
    );

    testWidgets('the startup purge empties what is past its 30 days, on a '
        'first sign-in too, once the user document is there', (t) async {
      final db = await memberDb();
      await seedList(db, 'l');
      await _trashedAt(db, 'l', DateTime(2026, 2, 1));
      final users = _ServerTime(db, DateTime(2026, 3, 10));
      await pumpHome(
        t,
        db,
        overrides: [userRepositoryProvider.overrideWithValue(users)],
      );
      expect(users.hadUserDoc, isTrue);
      expect(await childrenOf(db, 'l'), 0);
      expect((await db.doc('pages/l').get()).exists, isFalse);
    });

    test('a list that fails does not stop the others or the notes', () async {
      final db = FakeFirebaseFirestore();
      await seedList(db, 'bad', trashedDaysAgo: 45);
      await seedList(db, 'good', trashedDaysAgo: 45);
      await seedNote(db, 'note');
      await _trashedAt(db, 'note', now.subtract(const Duration(days: 45)));
      expect(await _OneBadList(db).purgeExpired(uid, now: now), 2);
      await pumpEventQueue();
      final left = (await db.collection('pages').get()).docs.map((d) => d.id);
      expect(left, ['bad']);
    });
  });

  testWidgets('Trash leaves out a page past its 30 days, which may be partly '
      'emptied already', (tester) async {
    final db = await memberDb();
    await seedNote(db, 'kept', title: 'Kept');
    await pumpHome(tester, db);
    await tester.tap(find.byTooltip('Trash'));
    await tester.pumpAndSettle();
    final now = DateTime.now();
    await _trashedAt(db, 'kept', now.subtract(const Duration(days: 29)));
    // Expired after the start's purge, so still in the database.
    await seedNote(db, 'expired', title: 'Expired');
    await _trashedAt(db, 'expired', now.subtract(const Duration(days: 31)));
    await tester.pumpAndSettle();
    expect(find.text('Kept'), findsOneWidget);
    expect(find.text('Expired'), findsNothing);
  });

  testWidgets("a shared page in its owner's Trash stays in its folder on my "
      "home, and isn't in my Trash", (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(db, 'a', title: 'Theirs', folderId: 'f');
    await db.doc('pages/a').update({
      'ownerUid': 'u2',
      'sharedWith': [uid],
    });
    final now = DateTime.now();
    await _trashedAt(db, 'a', now.subtract(const Duration(days: 2)));
    await pumpHome(tester, db);
    expect(find.text('Theirs'), findsOneWidget);
    expect(find.text('1 page'), findsOneWidget);
    await tester.tap(find.byTooltip('Trash'));
    await tester.pumpAndSettle();
    expect(find.text('Trash is empty'), findsOneWidget);
  });

  testWidgets('Trash lists trashed pages newest first, says "Pages in Trash '
      'are deleted after 30 days", and Restore puts one back in its folder', (
    tester,
  ) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(db, 'a', title: 'Older', folderId: 'f');
    await seedNote(db, 'b', title: 'Newer', folderId: 'f');
    await seedNote(db, 'c', title: 'Kept', folderId: 'f');
    final now = DateTime.now();
    await _trashedAt(db, 'a', now.subtract(const Duration(days: 5)));
    await _trashedAt(db, 'b', now.subtract(const Duration(days: 2)));
    await pumpHome(tester, db);
    expect(find.text('1 page'), findsOneWidget); // Ideas: only Kept
    await tester.tap(find.byTooltip('Trash'));
    await tester.pumpAndSettle();

    expect(find.text('Pages in Trash are deleted after 30 days'), findsOne);
    expect(
      tester.getTopLeft(find.text('Newer')).dy,
      lessThan(tester.getTopLeft(find.text('Older')).dy),
    );
    expect(find.text('Kept'), findsNothing);
    expect(find.text('Ideas · deleted 2 days ago'), findsOneWidget);

    await tester.tap(find.text('Restore').first);
    await tester.pumpAndSettle();
    expect((await _doc(db, 'b')).containsKey('deletedAt'), isFalse);
    expect(find.text('Newer'), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('2 pages'), findsOneWidget);
  });
}

/// A server whose clock says [now].
class _ServerTime extends UserRepository {
  _ServerTime(this._db, this.now) : super(_db);

  final FakeFirebaseFirestore _db;
  final DateTime now;

  /// Whether the user document was there when the time was asked for.
  bool? hadUserDoc;

  @override
  Future<DateTime> serverNow(String uid) async {
    hadUserDoc = (await _db.doc('users/$uid').get()).exists;
    await super.serverNow(uid);
    return now;
  }
}

/// A repository that can't empty the list called "bad" (offline, say).
class _OneBadList extends PageRepository {
  _OneBadList(super.db);

  @override
  Future<bool> purgeList(String id, DateTime cutoff) => id == 'bad'
      ? Future.error(StateError('offline'))
      : super.purgeList(id, cutoff);
}
