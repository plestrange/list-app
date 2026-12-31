import 'package:flutter/material.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/models.dart';
import 'package:lists/home/page_card.dart';
import 'package:lists/theme.dart';

import '../sharing/helpers.dart' show sharedMark;

Page _page({
  String title = '',
  String body = '',
  List<String> sharedWith = const [],
}) => Page(
  id: 'p1',
  kind: PageKind.note,
  title: title,
  ownerUid: 'u',
  sharedWith: sharedWith,
  folderPos: const {},
  newFor: const [],
  body: body,
  saveId: 's',
  lastSaveBy: const {},
  createdAt: null,
  updatedAt: null,
  deletedAt: null,
  inTrash: false,
);

Future<void> _pump(
  WidgetTester tester,
  Page page, {
  VoidCallback? onTap,
  bool isNew = false,
  double textScale = 1,
}) => tester.pumpWidget(
  MaterialApp(
    theme: buildLightTheme(),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 180,
          child: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            child: PageCard(page: page, isNew: isNew, onTap: onTap ?? () {}),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('titled card shows title then preview', (tester) async {
    await _pump(tester, _page(title: 'Workbench', body: '- Plane\n- Glue'));
    expect(find.text('Workbench'), findsOneWidget);
    expect(find.text('Plane\nGlue'), findsOneWidget);
  });

  testWidgets('untitled card starts with the preview', (tester) async {
    await _pump(tester, _page(body: 'eggs\nmilk'));
    expect(find.text('Untitled'), findsNothing);
    expect(find.text('eggs\nmilk'), findsOneWidget);
  });

  testWidgets('empty untitled card says Untitled', (tester) async {
    await _pump(tester, _page());
    expect(find.text('Untitled'), findsOneWidget);
  });

  testWidgets('a long unbroken line clips without overflow', (tester) async {
    await _pump(tester, _page(body: 'https://example.com/${'a' * 400}'));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(PageCard)).height, cardHeight);
  });

  testWidgets('tap calls onTap', (tester) async {
    var taps = 0;
    await _pump(tester, _page(title: 'T'), onTap: () => taps++);
    await tester.tap(find.byType(PageCard));
    expect(taps, 1);
  });

  testWidgets('a private card has no marks', (tester) async {
    await _pump(tester, _page(title: 'T', body: 'b'));
    expect(sharedMark, findsNothing);
    expect(find.text('New'), findsNothing);
  });

  for (final (name, title, body) in [
    ('titled', 'A very long title that does not fit on the card', 'eggs'),
    ('untitled', '', 'A long first line that reaches the edge of the card'),
    ('empty', '', ''),
  ]) {
    testWidgets('the marks are at the top right of a card: $name', (
      tester,
    ) async {
      await _pump(
        tester,
        _page(title: title, body: body, sharedWith: ['u2']),
        isNew: true,
        textScale: 1.5,
      );
      expect(tester.takeException(), isNull);
      expect(sharedMark, findsOneWidget);
      final card = tester.getRect(find.byType(PageCard));
      final text = tester.getRect(
        find.text(
          title.isNotEmpty
              ? title
              : body.isNotEmpty
              ? body
              : 'Untitled',
        ),
      );
      final marks = tester
          .getRect(find.text('New'))
          .expandToInclude(tester.getRect(sharedMark));
      expect(marks.right, greaterThan(card.right - 24));
      expect(marks.top, lessThan(card.top + 36));
      expect(text.right, lessThanOrEqualTo(marks.left));
    });
  }
}
