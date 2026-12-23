import 'package:flutter/material.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/models.dart';
import 'package:lists/home/page_card.dart';
import 'package:lists/theme.dart';

Page _page({String title = '', String body = ''}) => Page(
  id: 'p1',
  kind: PageKind.note,
  title: title,
  ownerUid: 'u',
  sharedWith: const [],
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

Future<void> _pump(WidgetTester tester, Page page, {VoidCallback? onTap}) =>
    tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 180,
              child: PageCard(page: page, onTap: onTap ?? () {}),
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
}
