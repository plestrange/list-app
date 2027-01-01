import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/page_repository.dart';
import 'package:lists/home/page_card.dart';
import 'package:lists/notes/link_opener.dart';
import 'package:lists/notes/note_screen.dart';
import 'package:lists/shopping/add_box.dart';
import 'package:lists/shopping/entry_sheet.dart';

import '../folders/helpers.dart';
import '../notes/helpers.dart';
import '../shopping/helpers.dart';
import 'helpers.dart';

void main() {
  late FakeFirebaseFirestore db;
  setUp(() async {
    db = await memberDb();
    await seedSam(db);
  });

  // Recent, or its time in Trash would be up.
  final deleted = DateTime.now().subtract(const Duration(days: 1));
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final banner = find.text(
    "In Sam's Trash, deleted on ${deleted.day} ${months[deleted.month - 1]}",
  );

  Future<void> trash() =>
      db.doc('pages/shared').update({'deletedAt': Timestamp.fromDate(deleted)});
  Future<void> restore() =>
      db.doc('pages/shared').update({'deletedAt': FieldValue.delete()});

  Future<void> openShared(WidgetTester t, Kind kind) async {
    await pumpHome(t, db);
    await open(t, kind.path);
  }

  Future<void> openMenu(WidgetTester t, Kind kind) async {
    await t.tap(find.byTooltip(kind.menu));
    await t.pumpAndSettle();
  }

  List<String> menuItems(WidgetTester t) => [
    for (final item in t.widgetList<PopupMenuItem<void>>(
      find.byType(PopupMenuItem<void>),
    ))
      (item.child! as Text).data!,
  ];

  for (final kind in Kind.values) {
    group("a ${kind.name} in Sam's Trash:", () {
      setUp(() async {
        await kind.seed(db, owner: sam, sharedWith: [uid]);
      });

      testWidgets('the banner says whose Trash, and since when', (t) async {
        await trash();
        await openShared(t, kind);
        expect(banner, findsOneWidget);
      });

      testWidgets('the banner has no date while it is on its way', (t) async {
        await db.doc('pages/shared').update({'deletedAt': null});
        await openShared(t, kind);
        expect(find.text("In Sam's Trash"), findsOneWidget);
      });

      testWidgets('there is no banner otherwise', (t) async {
        await openShared(t, kind);
        expect(find.textContaining("Sam's Trash"), findsNothing);
      });

      testWidgets('its menu has only Move to folder and Leave', (t) async {
        await trash();
        await openShared(t, kind);
        await openMenu(t, kind);
        expect(menuItems(t), ['Move to folder', 'Leave']);
      });

      testWidgets('its card says so', (t) async {
        await pumpHome(t, db);
        final mark = find.descendant(
          of: find.byType(PageCard),
          matching: find.text('In Trash'),
        );
        expect(mark, findsNothing);
        await trash();
        await t.pumpAndSettle();
        expect(mark, findsOneWidget);
      });
    });

    testWidgets('my own ${kind.name} in my Trash has no banner', (t) async {
      await kind.seed(db, sharedWith: [sam]);
      await trash();
      await openShared(t, kind);
      expect(find.textContaining('Trash,'), findsNothing);
      expect(find.textContaining("'s Trash"), findsNothing);
    });
  }

  group("a note in Sam's Trash", () {
    const body =
        '- [ ] milk\n- [ ] eggs\n- [x] tea\n\nSome *text*\n\n'
        '> - [ ] quoted';

    Future<void> openNote(WidgetTester t, {String text = body}) async {
      await seedNote(
        db,
        'shared',
        title: 'Grocery',
        body: text,
        owner: sam,
        sharedWith: [uid],
      );
      await openShared(t, Kind.note);
    }

    Future<String> stored() async => (await sharedDoc(db))['body']! as String;

    testWidgets("can't be edited", (t) async {
      await openNote(t);
      expect(find.byTooltip('Reorder'), findsNWidgets(2));
      await trash();
      await t.pumpAndSettle();
      expect(find.byTooltip('Edit'), findsNothing);
      expect(find.byTooltip('Reorder'), findsNothing);
      expect(find.text('Add item'), findsNothing);
      final title = t.widget<TextField>(find.byKey(NoteScreen.titleFieldKey));
      expect(title.readOnly, isTrue);
      await t.tap(find.text('✓ 1 checked'));
      await t.pumpAndSettle();
      expect(find.text('tea'), findsOneWidget);
      for (final box in t.widgetList<Checkbox>(find.byType(Checkbox))) {
        expect(box.onChanged, isNull);
      }
      expect(find.byType(Checkbox), findsNWidgets(4));
      for (final text in ['milk', 'tea', 'Some text']) {
        await t.tap(find.text(text, findRichText: true).first);
        await t.pumpAndSettle();
        expect(find.byKey(NoteScreen.itemFieldKey), findsNothing);
        expect(find.byKey(NoteScreen.bodyFieldKey), findsNothing);
      }
      expect(await stored(), body);
    });

    testWidgets("can't be reordered with a screen reader", (t) async {
      final semantics = t.ensureSemantics();
      await openNote(t);
      Iterable<String?> moves() => [
        for (final e in find.byType(Semantics).evaluate())
          ...?(e.widget as Semantics).properties.customSemanticsActions?.keys
              .map((CustomSemanticsAction a) => a.label),
      ];
      expect(moves(), isNotEmpty);
      await trash();
      await t.pumpAndSettle();
      expect(moves(), isEmpty);
      semantics.dispose();
    });

    testWidgets('still opens links', (t) async {
      await seedNote(
        db,
        'shared',
        body: '[text](https://a.example)\n\n- [ ] [item](https://b.example)',
        owner: sam,
        sharedWith: [uid],
      );
      await trash();
      final opened = <String>[];
      await pumpHome(
        t,
        db,
        overrides: [
          linkOpenerProvider.overrideWithValue((uri) async {
            opened.add(uri.host);
            return true;
          }),
        ],
      );
      await open(t, Kind.note.path);
      await t.tap(find.text('text'));
      await t.tap(find.text('item'));
      await t.pumpAndSettle();
      expect(opened, ['a.example', 'b.example']);
    });

    testWidgets('still scrolls', (t) async {
      await openNote(
        t,
        text: [for (var i = 0; i < 99; i++) 'L$i'].join('\n\n'),
      );
      await trash();
      await t.pumpAndSettle();
      final before = t.getTopLeft(find.text('L5')).dy;
      await t.drag(find.text('L5'), const Offset(0, -200));
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.text('L5')).dy, lessThan(before - 100));
    });

    testWidgets('and empty, says so rather than asking for text', (t) async {
      await openNote(t, text: '');
      await trash();
      await t.pumpAndSettle();
      expect(find.text('Tap to write'), findsNothing);
      expect(find.text('Empty note'), findsOneWidget);
    });

    testWidgets('while I was typing keeps what I typed, and is editable again '
        'once restored', (t) async {
      final pages = ScriptedPages(db)
        ..onSave = (_) => Completer<void>().future; // as if offline
      await seedNote(
        db,
        'shared',
        title: 'Grocery',
        body: 'old',
        owner: sam,
        sharedWith: [uid],
      );
      await pumpHome(
        t,
        db,
        overrides: [pageRepositoryProvider.overrideWithValue(pages)],
      );
      await open(t, Kind.note.path);
      await t.tap(find.byTooltip('Edit'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(NoteScreen.bodyFieldKey), 'mine');
      await t.enterText(find.byKey(NoteScreen.titleFieldKey), 'Food');
      await trash();
      await t.pump();
      await t.pump();
      expect([for (final s in pages.saves) s.body], ['mine']);
      expect((await sharedDoc(db))['title'], 'Food');
      await t.pumpAndSettle();
      expect(find.byKey(NoteScreen.bodyFieldKey), findsNothing);
      expect(find.text('mine'), findsOneWidget);
      expect(pages.saves, hasLength(1));

      await restore();
      await t.pumpAndSettle();
      expect(find.textContaining("Sam's Trash"), findsNothing);
      await t.tap(find.text('mine'));
      await t.pumpAndSettle();
      expect(find.byKey(NoteScreen.bodyFieldKey), findsOneWidget);
    });

    testWidgets('while I was typing an item keeps it', (t) async {
      final pages = ScriptedPages(db);
      await Kind.note.seed(db, owner: sam, sharedWith: [uid]);
      await pumpHome(
        t,
        db,
        overrides: [pageRepositoryProvider.overrideWithValue(pages)],
      );
      await open(t, Kind.note.path);
      await t.tap(find.text('milk', findRichText: true));
      await t.pumpAndSettle();
      await t.enterText(
        find.descendant(
          of: find.byKey(NoteScreen.itemFieldKey),
          matching: find.byType(TextField),
        ),
        ' milk and tea',
      );
      await trash();
      await t.pumpAndSettle();
      expect([for (final s in pages.saves) s.body], ['- [ ] milk and tea']);
      expect(find.byKey(NoteScreen.itemFieldKey), findsNothing);
    });
  });

  group("a list in Sam's Trash", () {
    Future<Map<String, Object?>> milk() async =>
        (await entriesOf(db, 'shared').doc('milk').get()).data()!;

    setUp(() async {
      await Kind.list.seed(db, owner: sam, sharedWith: [uid]);
      await seedStore(db, 'aldi', 'Aldi', 1);
      await seedStore(db, 'coop', 'Coop', 2);
      await seedEntry(db, 'milk', listId: 'shared', storeIds: ['aldi']);
      await seedEntry(db, 'soap', listId: 'shared', storeIds: ['coop']);
    });

    testWidgets("can't be added to, checked off or edited", (t) async {
      await openShared(t, Kind.list);
      expect(find.byKey(AddBox.fieldKey), findsOneWidget);
      await trash();
      await t.pumpAndSettle();
      expect(find.byKey(AddBox.fieldKey), findsNothing);
      await t.tap(find.byType(Checkbox).first, warnIfMissed: false);
      await t.tap(find.text('milk'));
      await t.pumpAndSettle();
      expect(find.byType(EntrySheet), findsNothing);
      expect((await milk())['checked'], isFalse);
    });

    testWidgets('keeps a half-typed item for when it is restored', (t) async {
      await openShared(t, Kind.list);
      await t.enterText(find.byKey(AddBox.fieldKey), 'brea');
      await trash();
      await t.pumpAndSettle();
      expect(find.byKey(AddBox.fieldKey), findsNothing);
      await restore();
      await t.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'brea'), findsOneWidget);
      final entries = await entriesOf(db, 'shared').get();
      expect([for (final e in entries.docs) e['name']], ['milk', 'soap']);
    });

    testWidgets('can still be filtered by store', (t) async {
      await trash();
      await openShared(t, Kind.list);
      await t.tap(storeChip('Coop'));
      await t.pumpAndSettle();
      expect(find.text('milk'), findsNothing);
      expect(find.text('soap'), findsOneWidget);
    });

    testWidgets('closes the item being edited, keeping what I typed', (
      t,
    ) async {
      await openShared(t, Kind.list);
      await t.tap(find.text('milk'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(EntrySheet.noteFieldKey), 'two');
      await trash();
      await t.pumpAndSettle();
      expect(find.byType(EntrySheet), findsNothing);
      expect(banner, findsOneWidget);
      expect((await milk())['note'], 'two');
    });

    testWidgets('closes the item with a new aisle being named over it', (
      t,
    ) async {
      await openShared(t, Kind.list);
      await t.tap(find.text('milk'));
      await t.pumpAndSettle();
      final sheet = t.element(find.byType(EntrySheet));
      // ignore: unawaited_futures
      showDialog<void>(
        context: sheet,
        builder: (_) => const AlertDialog(title: Text('New aisle')),
      );
      await t.pumpAndSettle();
      await trash();
      await t.pumpAndSettle();
      expect(find.text('New aisle'), findsNothing);
      expect(find.byType(EntrySheet), findsNothing);
      expect(banner, findsOneWidget);
    });

    testWidgets("has aisles that can't be changed", (t) async {
      await openShared(t, Kind.list);
      await open(t, '${Kind.list.path}/aisles');
      expect(find.text('Add an aisle'), findsOneWidget);
      await trash();
      await t.pumpAndSettle();
      expect(banner, findsOneWidget);
      expect(find.text('Add an aisle'), findsNothing);
      expect(find.byTooltip('Reorder'), findsNothing);
      await restore();
      await t.pumpAndSettle();
      expect(find.text('Add an aisle'), findsOneWidget);
    });
  });
}
