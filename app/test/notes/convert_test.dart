import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/household_repository.dart';
import 'package:lists/data/models.dart' show Placement;
import 'package:lists/data/page_repository.dart';
import 'package:lists/data/shopping_repository.dart';
import 'package:lists/home_screen.dart';
import 'package:lists/notes/note_screen.dart';
import 'package:lists/shopping/aisle_rules.dart';
import 'package:lists/shopping/convert_note.dart';
import 'package:lists/shopping/shopping_list_screen.dart';

import '../fake_auth.dart';
import '../folders/helpers.dart';
import '../sharing/helpers.dart';
import '../shopping/helpers.dart' show entriesOf, open, topOf;
import 'helpers.dart';

const _text = '# Weekly\n- [ ] milk\n- [ ] rags\n- [x] eggs';

class _LoggedPages extends PageRepository {
  _LoggedPages(super.db, this.log);

  final List<String> log;

  @override
  Future<void> trashPage(String id) {
    log.add('trashPage');
    return super.trashPage(id);
  }
}

class _LoggedLists extends ShoppingRepository {
  _LoggedLists(super.db, this.log);

  final List<String> log;

  @override
  String createList(
    String uid, {
    required Placement placement,
    String title = '',
    List<RuleAisle> starterAisles = const [],
    List<({String name, String? ruleAisle})> toBuy = const [],
    List<String> remembered = const [],
    List<String> sharedWith = const [],
  }) {
    log.add('createList');
    return super.createList(
      uid,
      placement: placement,
      title: title,
      starterAisles: starterAisles,
      toBuy: toBuy,
      remembered: remembered,
      sharedWith: sharedWith,
    );
  }
}

void main() {
  test('convertDetails', () {
    expect(
      convertDetails(toBuy: 12, remembered: 5, leftBehind: 3),
      '12 items to buy. 5 ticked items come back as suggestions. '
      '3 other lines stay in the note.',
    );
    expect(
      convertDetails(toBuy: 1, remembered: 1, leftBehind: 1),
      '1 item to buy. 1 ticked item comes back as a suggestion. '
      '1 other line stays in the note.',
    );
    expect(
      convertDetails(toBuy: 0, remembered: 0, leftBehind: 0),
      'No items to buy.',
    );
  });

  late FakeFirebaseFirestore db;
  setUp(() async {
    db = await memberDb();
    await seedFolder(db, 'a', 'Home', 1024);
  });

  Future<void> seedCostco({
    String title = 'Costco',
    String body = _text,
    List<String> sharedWith = const [],
  }) => seedNote(
    db,
    'costco',
    title: title,
    body: body,
    folderId: 'a',
    position: 2048,
    sharedWith: sharedWith,
  );

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Future<void> openNote(
    WidgetTester t, {
    List<Override> overrides = const [],
    bool aisleRules = true,
  }) async {
    await pumpApp(
      t,
      signedIn(),
      db: db,
      overrides: overrides,
      aisleRules: aisleRules,
    );
    await open(t, '/note/costco');
  }

  final item = find.text('Convert to shopping list');
  final button = find.widgetWithText(FilledButton, 'Convert');

  Future<void> openDialog(WidgetTester t) async {
    await tap(t, find.byTooltip('Note menu'));
    await tap(t, item);
  }

  /// The one shopping list there is.
  Future<QueryDocumentSnapshot<Map<String, Object?>>> list() async =>
      (await db.collection('pages').where('kind', isEqualTo: 'shopping').get())
          .docs
          .single;
  Future<Map<String, Object?>> note() async =>
      (await db.doc('pages/costco').get()).data()!;
  Future<Set<Object?>> namesIn(String collection) async => {
    for (final d
        in (await (await list()).reference.collection(collection).get()).docs)
      d['name'],
  };

  testWidgets("converting makes the list in the note's place and trashes the "
      'note', (t) async {
    await seedCostco();
    await openNote(t);
    await openDialog(t);
    expect(find.widgetWithText(TextField, 'Costco'), findsWidgets);
    expect(
      find.text(
        '2 items to buy. 1 ticked item comes back as a suggestion. '
        '1 other line stays in the note.',
      ),
      findsOneWidget,
    );
    await tap(t, button);

    expect(find.byType(ShoppingListScreen), findsOneWidget);
    expect(find.text('Converted. The note is in Trash'), findsOneWidget);
    expect(topOf(t, 'Dairy & eggs'), lessThan(topOf(t, 'milk')));
    expect(topOf(t, 'milk'), lessThan(topOf(t, 'Other')));
    expect(topOf(t, 'Other'), lessThan(topOf(t, 'rags')));
    expect(find.text('eggs'), findsNothing);

    final made = await list();
    expect(made['title'], 'Costco');
    expect(made['folderPos'], {
      uid: {'folderId': 'a', 'position': 2048},
    });
    expect(await namesIn('shoppingEntries'), {'milk', 'rags'});
    expect(await namesIn('rememberedItems'), {'milk', 'rags', 'eggs'});
    final old = await note();
    expect(old, contains('deletedAt'));
    expect((old['kind'], old['body']), ('note', _text));

    await tap(t, find.byType(BackButton));
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('it is offered only when there is a checkbox with text', (
    t,
  ) async {
    await seedCostco(body: 'plain\n- [ ] ');
    await openNote(t);
    await tap(t, find.byTooltip('Note menu'));
    expect(find.text('Move to folder'), findsOneWidget);
    expect(item, findsNothing);
  });

  testWidgets('it is not offered while the note is too long to save', (
    t,
  ) async {
    await seedCostco();
    await openNote(t);
    await tap(t, find.byTooltip('Edit'));
    await t.enterText(
      find.byKey(NoteScreen.bodyFieldKey),
      '- [ ] milk\n${'€' * 300001}',
    );
    await t.pump();
    expect(find.text('This note is too long to save.'), findsOneWidget);
    await t.tap(find.byTooltip('Note menu'));
    await t.pumpAndSettle();
    expect(find.text('Move to folder'), findsOneWidget);
    expect(item, findsNothing);
  });

  testWidgets('No aisles puts everything in Other, under the name given', (
    t,
  ) async {
    await seedCostco();
    await openNote(t);
    await openDialog(t);
    await t.enterText(find.byType(TextField).last, 'Bulk run');
    await tap(t, find.text('No aisles'));
    await tap(t, button);
    final made = await list();
    expect(made['title'], 'Bulk run');
    expect(made['defaultAisleOrder'], isEmpty);
    final entries = await entriesOf(db, made.id).get();
    expect({for (final d in entries.docs) d['aisleId']}, {''});
  });

  testWidgets('Cancel changes nothing', (t) async {
    await seedCostco();
    await openNote(t);
    final before = await note();
    await openDialog(t);
    await tap(t, find.text('Cancel'));
    expect(find.byType(NoteScreen), findsOneWidget);
    expect(await note(), before);
    expect((await db.collection('pages').get()).docs, hasLength(1));
  });

  testWidgets('an untitled note needs a name first', (t) async {
    await seedCostco(title: '');
    await openNote(t);
    await openDialog(t);
    expect(t.widget<FilledButton>(button).onPressed, isNull);
    await t.enterText(find.byType(TextField).last, 'Costco');
    await t.pumpAndSettle();
    await tap(t, button);
    expect((await list())['title'], 'Costco');
  });

  testWidgets('typing just before converting is kept', (t) async {
    await seedCostco();
    await openNote(t);
    await tap(t, find.byTooltip('Edit'));
    const typed = '$_text\n- [ ] tea';
    await t.enterText(find.byKey(NoteScreen.bodyFieldKey), typed);
    // Only as long as the menu and the dialog take, well inside the pause.
    await t.pump();
    for (final next in [find.byTooltip('Note menu'), item]) {
      await t.tap(next);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }
    expect((await note())['body'], _text, reason: 'not saved yet');
    await tap(t, button);
    expect(await namesIn('shoppingEntries'), {'milk', 'rags', 'tea'});
    expect((await note())['body'], typed);
  });

  testWidgets('a checklist item being typed is kept', (t) async {
    await seedCostco();
    await openNote(t);
    await tap(t, find.text('Add item').last);
    // The field's first space is a guard, not part of the item.
    await t.enterText(find.byKey(NoteScreen.itemFieldKey), ' tea');
    await t.pump();
    await openDialog(t);
    await tap(t, button);
    expect(await namesIn('shoppingEntries'), {'milk', 'rags', 'tea'});
    expect((await note())['body'], contains('- [ ] tea'));
  });

  testWidgets('the list is written before the note is trashed', (t) async {
    await seedCostco();
    final log = <String>[];
    await openNote(
      t,
      overrides: [
        pageRepositoryProvider.overrideWithValue(_LoggedPages(db, log)),
        shoppingRepositoryProvider.overrideWithValue(_LoggedLists(db, log)),
      ],
    );
    await openDialog(t);
    await tap(t, button);
    expect(log, ['createList', 'trashPage']);
  });

  testWidgets('Undo brings the note back and opens it', (t) async {
    await seedCostco();
    await openNote(t);
    await openDialog(t);
    await tap(t, button);
    await tap(t, find.text('Undo'));
    expect(find.byType(NoteScreen), findsOneWidget);
    expect(find.byType(ShoppingListScreen), findsNothing);
    expect(await note(), isNot(contains('deletedAt')));
    expect((await list()).data(), contains('deletedAt'));
    await tap(t, find.byType(BackButton));
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('Undo from home stays on home', (t) async {
    await seedCostco();
    await openNote(t);
    await openDialog(t);
    await tap(t, button);
    await tap(t, find.byType(BackButton));
    await tap(t, find.text('Undo'));
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(NoteScreen), findsNothing);
    expect(await note(), isNot(contains('deletedAt')));
    expect((await list()).data(), contains('deletedAt'));
  });

  testWidgets('a note with no place of its own goes last in Unfiled', (
    t,
  ) async {
    await seedPage(db, 'other', 'Other note', position: 4096);
    await seedCostco();
    await db.doc('pages/costco').update({
      'folderPos.$uid': FieldValue.delete(),
    });
    await openNote(t);
    await openDialog(t);
    await tap(t, button);
    expect((await list())['folderPos'], {
      uid: {'folderId': null, 'position': 5120},
    });
  });

  testWidgets('the list of a shared note is shared with the same people, and '
      'with no one after Undo', (t) async {
    await seedSam(db);
    // u3 has left the household: the rules would refuse sharing it with them.
    await seedCostco(sharedWith: [sam, 'u3']);
    await openNote(t);
    await openDialog(t);
    await tap(t, button);
    var made = await list();
    expect(
      [made['sharedWith'], made['newFor']],
      [
        [sam],
        [sam],
      ],
    );
    await tap(t, find.text('Undo'));
    made = await list();
    expect([made['sharedWith'], made['newFor']], [isEmpty, isEmpty]);
    expect(made.data(), contains('deletedAt'));
    expect((await note())['sharedWith'], [sam, 'u3']);
  });

  testWidgets('a shared note can be converted only once it is known who is in '
      'the household', (t) async {
    await seedCostco(sharedWith: [sam]);
    final others = StreamController<List<Person>>();
    addTearDown(() => others.close().ignore());
    await openNote(
      t,
      overrides: [othersProvider.overrideWith((ref) => others.stream)],
    );
    await tap(t, find.byTooltip('Note menu'));
    expect(find.text('Move to folder'), findsOneWidget);
    expect(item, findsNothing);
    await t.tapAt(const Offset(5, 500));
    await t.pumpAndSettle();
    others.add(const [Person(uid: sam, name: 'Sam')]);
    await t.pumpAndSettle();
    await openDialog(t);
    await tap(t, button);
    expect((await list())['sharedWith'], [sam]);
  });

  testWidgets('without the aisle rules only No aisles is offered', (t) async {
    await seedCostco();
    await openNote(t, aisleRules: false);
    await openDialog(t);
    expect(find.text("Couldn't load the grocery aisles"), findsOneWidget);
    await tap(t, button);
    expect((await list())['defaultAisleOrder'], isEmpty);
    expect(await namesIn('shoppingEntries'), {'milk', 'rags'});
  });
}
