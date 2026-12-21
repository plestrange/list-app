import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/models.dart';
import 'package:lists/search/search.dart';

import 'folders/helpers.dart';
import 'notes/helpers.dart';

Future<Page> _page(
  FakeFirebaseFirestore db,
  String id, {
  String title = '',
  String body = '',
  bool trashed = false,
}) async {
  await db.collection('pages').doc(id).set({
    'kind': 'note',
    'title': title,
    'body': body,
    'ownerUid': 'u1',
    if (trashed) 'deletedAt': null,
  });
  return Page.fromSnapshot(await db.collection('pages').doc(id).get());
}

void main() {
  test('searchPages matches title or body ignoring case, skips trashed '
      'pages, and returns a snippet around the first match', () async {
    final db = FakeFirebaseFirestore();
    final long = '${'a' * 100} NEEDLE ${'b' * 100} needle';
    final pages = [
      await _page(db, 't', title: 'Tomato Soup'),
      await _page(db, 'b', title: 'Misc', body: long),
      await _page(db, 'x', title: 'No hit', body: 'nothing'),
      await _page(db, 'gone', title: 'Tomato', trashed: true),
    ];
    final hits = searchPages(pages, 'tomato');
    expect(hits.map((h) => h.page.id), ['t']);
    expect(
      searchPages(pages, 'needle').single.snippet,
      '…${'a' * 39} NEEDLE ${'b' * 39}…',
    );
    final short = searchPages([
      await _page(db, 's', body: 'buy milk today'),
    ], 'MILK');
    expect(short.single.snippet, 'buy milk today');
  });

  test('an empty query returns nothing', () async {
    final db = FakeFirebaseFirestore();
    final pages = [await _page(db, 'a', title: 'Soup')];
    expect(searchPages(pages, ''), isEmpty);
    expect(searchPages(pages, '   '), isEmpty);
  });

  testWidgets('typing finds notes and tapping one opens it', (tester) async {
    final db = await memberDb();
    await seedNote(db, 'p1', title: 'Soup', body: 'add basil at the end');
    await seedNote(db, 'p2', title: 'Other', body: 'nothing');
    await pumpHome(tester, db);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'BASIL');
    await tester.pumpAndSettle();
    expect(find.text('Other'), findsNothing);
    await tester.tap(find.text('Soup'));
    await tester.pumpAndSettle();
    expect(find.text('add basil at the end'), findsWidgets);
    expect(find.byTooltip('Note menu'), findsOneWidget);
  });
}
