import 'package:cloud_firestore/cloud_firestore.dart';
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

final _now = DateTime(2026, 6, 1);

List<SearchHit> _search(List<Page> pages, String query) =>
    searchPages(pages, query, uid: uid, now: _now);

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
    final hits = _search(pages, 'tomato');
    expect(hits.map((h) => h.page.id), ['t']);
    expect(
      _search(pages, 'needle').single.snippet,
      '…${'a' * 39} NEEDLE ${'b' * 39}…',
    );
    final short = _search([
      await _page(db, 's', body: 'buy milk today'),
    ], 'MILK');
    expect(short.single.snippet, 'buy milk today');
  });

  test("a shared page in its owner's Trash is still found", () async {
    final db = FakeFirebaseFirestore();
    await _page(db, 'theirs', title: 'Tomato');
    await db.doc('pages/theirs').update({
      'ownerUid': 'u2',
      'sharedWith': [uid],
      'deletedAt': Timestamp.fromDate(_now.subtract(const Duration(days: 2))),
    });
    final page = await loadPage(db, 'theirs');
    expect(_search([page], 'tomato').single.page.id, 'theirs');
  });

  test('a snippet never splits an emoji, and offsets survive İ', () async {
    final db = FakeFirebaseFirestore();
    for (var pad = 38; pad <= 42; pad++) {
      final body = '${'😀' * 30}${'x' * pad}milk${'x' * pad}${'😀' * 30}';
      final snippet = _search([
        await _page(db, 'e$pad', body: body),
      ], 'MILK').single.snippet;
      expect(snippet, contains('milk'));
      final units = snippet.codeUnits;
      for (var i = 0; i < units.length; i++) {
        final high = units[i] >= 0xD800 && units[i] <= 0xDBFF;
        final low = units[i] >= 0xDC00 && units[i] <= 0xDFFF;
        if (high) {
          expect(i + 1 < units.length && units[i + 1] >= 0xDC00, isTrue);
        }
        if (low) {
          expect(
            i > 0 && units[i - 1] >= 0xD800 && units[i - 1] <= 0xDBFF,
            isTrue,
          );
        }
      }
    }
    final istanbul = _search([
      await _page(db, 'i', body: '${'İ' * 60}stanbul ... milk'),
    ], 'milk');
    expect(istanbul.single.snippet, contains('milk'));
  });

  test('an empty query returns nothing', () async {
    final db = FakeFirebaseFirestore();
    final pages = [await _page(db, 'a', title: 'Soup')];
    expect(_search(pages, ''), isEmpty);
    expect(_search(pages, '   '), isEmpty);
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
