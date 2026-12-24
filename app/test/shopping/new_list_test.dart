import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/shopping/add_box.dart';
import 'package:lists/shopping/shopping_list_screen.dart';

import '../fake_auth.dart';
import '../folders/helpers.dart';

void main() {
  late FakeFirebaseFirestore db;
  setUp(() async {
    db = await memberDb();
    await seedFolder(db, 'f1', 'Home', 1024);
  });

  /// Opens the dialog from the menu of the section [id].
  Future<void> openDialog(WidgetTester t, String id) async {
    await t.tap(
      find.descendant(
        of: find.byKey(ValueKey('section-$id')),
        matching: find.byTooltip('Section menu'),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('New shopping list'));
    await t.pumpAndSettle();
  }

  Future<void> create(WidgetTester t, String name) async {
    await t.enterText(find.byType(TextField), name);
    await t.pumpAndSettle();
    await t.tap(find.text('Create'));
    await t.pumpAndSettle();
  }

  Future<DocumentSnapshot<Map<String, Object?>>> list() async =>
      (await db.collection('pages').where('kind', isEqualTo: 'shopping').get())
          .docs
          .single;

  testWidgets('makes a list with the grocery aisles, and opens it', (t) async {
    // A page this version can't show still takes up its place.
    await db.collection('pages').doc('r').set({
      'kind': 'recipe',
      'title': 'Soup',
      'ownerUid': uid,
      'folderPos': {
        uid: {'folderId': 'f1', 'position': 4096},
      },
    });
    await pumpHome(t, db);
    await openDialog(t, 'f1');
    await create(t, ' Groceries ');

    expect(find.byType(ShoppingListScreen), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('Nothing to buy'), findsOneWidget);

    final page = await list();
    expect(page['folderPos'], {
      uid: {'folderId': 'f1', 'position': 5120},
    });
    final aisles = await page.reference.collection('aisles').get();
    final names = {for (final a in aisles.docs) a.id: a['name']};
    expect(
      [for (final id in page['defaultAisleOrder'] as List) names[id]],
      [for (final a in testRules.aisles) a.name],
    );
  });

  testWidgets('or with none: everything goes to Other', (t) async {
    await pumpHome(t, db);
    await openDialog(t, 'unfiled');
    await t.tap(find.text('No aisles'));
    await create(t, 'Hardware');

    final page = await list();
    expect((page['folderPos'] as Map)[uid]['folderId'], isNull);
    expect(page['defaultAisleOrder'], isEmpty);
    await t.enterText(find.byKey(AddBox.fieldKey), 'milk');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('Other'), findsOneWidget);
    expect(find.text('milk'), findsOneWidget);
  });

  testWidgets('a name is needed', (t) async {
    await pumpHome(t, db);
    await openDialog(t, 'f1');
    FilledButton button() =>
        t.widget(find.widgetWithText(FilledButton, 'Create'));
    expect(button().onPressed, isNull);
    await t.enterText(find.byType(TextField), '  ');
    await t.pumpAndSettle();
    expect(button().onPressed, isNull);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('Create'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(find.byType(ShoppingListScreen), findsNothing);
  });

  testWidgets('without the aisle rules only a plain list is offered', (
    t,
  ) async {
    await pumpApp(t, signedIn(), db: db, aisleRules: false);
    await openDialog(t, 'f1');
    expect(find.text("Couldn't load the grocery aisles"), findsOneWidget);
    await create(t, 'Groceries');
    expect((await list())['defaultAisleOrder'], isEmpty);
  });
}
