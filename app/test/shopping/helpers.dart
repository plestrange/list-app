import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:lists/shopping/item_key.dart';

import '../folders/helpers.dart';

/// The aisles [seedList] makes: ID, name and rule, in walking order.
const listAisles = [
  ('produce', 'Produce', 'produce'),
  ('dairy', 'Dairy & eggs', 'dairy-eggs'),
  ('pantry', 'Pantry', 'pantry'),
];

Future<void> seedList(
  FakeFirebaseFirestore db, {
  String id = 'groceries',
  String title = 'Groceries',
  List<(String, String, String)> aisles = listAisles,
  String? folderId,
  double position = 1024,
  String owner = uid,
  List<String> sharedWith = const [],
  List<String> newFor = const [],
}) async {
  final page = db.collection('pages').doc(id);
  final at = Timestamp.fromDate(DateTime(2026, 1, 1));
  await page.set({
    'kind': 'shopping',
    'title': title,
    'ownerUid': owner,
    'sharedWith': sharedWith,
    'newFor': newFor,
    'folderPos': {
      uid: {'folderId': folderId, 'position': position},
    },
    'defaultAisleOrder': [for (final (id, _, _) in aisles) id],
    'createdAt': at,
    'updatedAt': at,
  });
  for (final (id, name, rule) in aisles) {
    await page.collection('aisles').doc(id).set({
      'name': name,
      'ruleAisle': rule,
      'createdAt': at,
      'updatedAt': at,
    });
  }
}

/// Seeds an entry whose ID is its name.
Future<void> seedEntry(
  FakeFirebaseFirestore db,
  String name, {
  String listId = 'groceries',
  String aisleId = '',
  String note = '',
  DateTime? checkedAt,
  String checkedBy = uid,
  List<String>? storeIds,
  String addedBy = uid,
  DateTime? createdAt,
}) => entriesOf(db, listId).doc(name).set({
  'name': name,
  'aisleId': aisleId,
  'note': note,
  'checked': checkedAt != null,
  if (checkedAt != null) 'checkedAt': Timestamp.fromDate(checkedAt),
  'position': 1024,
  'addedBy': addedBy,
  'checkedBy': checkedAt == null ? '' : checkedBy,
  'storeIds': ?storeIds,
  'createdAt': Timestamp.fromDate(createdAt ?? DateTime(2026, 1, 1)),
  'updatedAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
});

CollectionReference<Map<String, Object?>> entriesOf(
  FakeFirebaseFirestore db, [
  String listId = 'groceries',
]) => db.collection('pages').doc(listId).collection('shoppingEntries');

/// Seeds something added to the list before.
Future<void> seedRemembered(
  FakeFirebaseFirestore db,
  String name, {
  String listId = 'groceries',
  String? aisleId,
  List<String>? storeIds,
}) => db.doc('pages/$listId/rememberedItems/${itemKey(name)}').set({
  'name': name,
  'lastUsed': Timestamp.fromDate(DateTime(2026, 1, 1)),
  'aisleId': ?aisleId,
  'storeIds': ?storeIds,
});

/// The filter chip for [store] (or All).
Finder storeChip(String store) => find.widgetWithText(ChoiceChip, store);

bool chipSelected(WidgetTester t, String store) =>
    t.widget<ChoiceChip>(storeChip(store)).selected;

/// Seeds a store of the household `home`, the one [memberDb] puts [uid] in.
Future<void> seedStore(
  FakeFirebaseFirestore db,
  String id,
  String name,
  double position,
) => db.doc('households/home/stores/$id').set({
  'name': name,
  'position': position,
  'createdAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
  'updatedAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
});

/// Opens [path] from home.
Future<void> open(WidgetTester t, String path) async {
  final router = GoRouter.of(t.element(find.byType(Scaffold).first));
  router.push(path).ignore();
  await t.pumpAndSettle();
}

/// Where [text] is shown, from the top.
double topOf(WidgetTester t, String text) => t.getTopLeft(find.text(text)).dy;
