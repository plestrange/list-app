import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/page_repository.dart';

import '../fake_auth.dart';
import '../folders/helpers.dart';
import 'helpers.dart';

class _CountingPages extends PageRepository {
  _CountingPages(super.db);

  final opened = <(String, String)>[];

  @override
  Future<void> markOpened(String id, String uid) {
    opened.add((id, uid));
    return super.markOpened(id, uid);
  }
}

void main() {
  late FakeFirebaseFirestore db;
  late _CountingPages pages;
  setUp(() async {
    db = await memberDb();
    await seedSam(db);
    pages = _CountingPages(db);
  });

  Future<void> pump(WidgetTester t) => pumpApp(
    t,
    signedIn(),
    db: db,
    overrides: [pageRepositoryProvider.overrideWithValue(pages)],
  );

  final badge = find.text('New');

  for (final kind in Kind.values) {
    testWidgets('a ${kind.name} new for me says so until I open it', (t) async {
      await kind.seed(db, owner: sam, sharedWith: [uid], newFor: [uid]);
      await pump(t);
      expect(badge, findsOneWidget);
      await t.tap(find.text('Grocery'));
      await t.pumpAndSettle();
      expect(pages.opened, [('shared', uid)]);
      // Another change while it's open doesn't write it again.
      await db.doc('pages/shared').update({'title': 'Food'});
      await t.pumpAndSettle();
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.text('Food'), findsOneWidget);
      expect(badge, findsNothing);
      expect(pages.opened, hasLength(1));
      expect((await sharedDoc(db))['newFor'], isEmpty);
    });

    testWidgets("a ${kind.name} new for them isn't new for me", (t) async {
      await kind.seed(db, sharedWith: [sam], newFor: [sam]);
      await pump(t);
      expect(badge, findsNothing);
      expect(sharedMark, findsOneWidget);
      await t.tap(find.text('Grocery'));
      await t.pumpAndSettle();
      expect(pages.opened, isEmpty);
      expect((await sharedDoc(db))['newFor'], [sam]);
    });
  }
}
