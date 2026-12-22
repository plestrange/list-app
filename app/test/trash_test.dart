import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/models.dart';
import 'package:lists/data/page_repository.dart';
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
  testWidgets('deleting a note moves it to Trash with a "Moved to Trash" '
      'snackbar; Undo restores it', (tester) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(db, 'p1', title: 'Soup', folderId: 'f');
    await pumpHome(tester, db);
    await tester.tap(find.text('Ideas'));
    await tester.pumpAndSettle();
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

  testWidgets('a folder row menu deletes with the same snackbar', (
    tester,
  ) async {
    final db = await memberDb();
    await seedFolder(db, 'f', 'Ideas', 1024);
    await seedNote(db, 'p1', title: 'Soup', folderId: 'f');
    await pumpHome(tester, db);
    await tester.tap(find.text('Ideas'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Page menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect((await _doc(db, 'p1')).containsKey('deletedAt'), isTrue);
    expect(find.text('Moved to Trash'), findsOneWidget);
    expect(find.text('Soup'), findsNothing);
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
    await db.collection('pages').doc('theirs').update({'ownerUid': 'other'});
    await db.collection('pages').doc('pending').update({'deletedAt': null});

    final n = await PageRepository(db).purgeExpired(uid, now: now);

    expect(n, 2);
    final left = (await db.collection('pages').get()).docs.map((d) => d.id);
    expect(left.toSet(), {'new', 'live', 'pending', 'theirs'});
  });

  test('purgeExpired leaves a page of a kind this build has no screen for '
      '(shopping, trashed 45 days ago) alone', () async {
    final db = FakeFirebaseFirestore();
    final now = DateTime(2026, 6, 1);
    await seedNote(db, 'list');
    await db.collection('pages').doc('list').update({'kind': 'shopping'});
    await _trashedAt(db, 'list', now.subtract(const Duration(days: 45)));

    final n = await PageRepository(db).purgeExpired(uid, now: now);

    expect(n, 0);
    expect((await db.collection('pages').doc('list').get()).exists, isTrue);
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
