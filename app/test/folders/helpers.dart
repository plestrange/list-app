import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../fake_auth.dart';

const uid = 'u1';

/// A fake database holding a members doc for [uid].
Future<FakeFirebaseFirestore> memberDb() async {
  final db = FakeFirebaseFirestore();
  await db.collection('members').doc(uid).set({
    'name': 'Test',
    'householdId': 'home',
  });
  return db;
}

Future<void> seedFolder(
  FakeFirebaseFirestore db,
  String id,
  String name,
  double position, {
  String sortMode = 'manual',
}) => db.collection('folders').doc(id).set({
  'ownerUid': uid,
  'name': name,
  'position': position,
  'sortMode': sortMode,
  'createdAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
  'updatedAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
});

/// Seeds a note. [folderId] null = Unfiled; [position] null = no placement.
Future<void> seedPage(
  FakeFirebaseFirestore db,
  String id,
  String title, {
  String? folderId,
  double? position,
  DateTime? updatedAt,
  bool trashed = false,
  bool pending = false,
}) => db.collection('pages').doc(id).set({
  'kind': 'note',
  'title': title,
  'ownerUid': uid,
  'body': '',
  'saveId': 's',
  'sharedWith': <String>[],
  'newFor': <String>[],
  if (position != null)
    'folderPos': {
      uid: {'folderId': folderId, 'position': position},
    },
  'createdAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
  if (!pending)
    'updatedAt': Timestamp.fromDate(updatedAt ?? DateTime(2026, 1, 1)),
  if (trashed) 'deletedAt': Timestamp.fromDate(DateTime(2026, 2, 1)),
});

FakeAuth signedIn() => FakeAuth(user: FakeAuth.signedInUser);

Future<void> pumpHome(
  WidgetTester tester,
  FakeFirebaseFirestore db, {
  List<Override> overrides = const [],
}) => pumpApp(tester, signedIn(), db: db, overrides: overrides);

/// Home's tab called [name], along the bottom or down the side.
Finder tabNamed(String name) => find.descendant(
  of: find.byWidgetPredicate((w) => w is NavigationBar || w is NavigationRail),
  matching: find.text(name),
);

Future<void> pickTab(WidgetTester t, String name) async {
  await t.tap(tabNamed(name));
  await t.pumpAndSettle();
}

/// Taps + on Everything and picks [item] ("New note" or "New shopping list").
Future<void> tapNew(WidgetTester t, String item) async {
  await t.tap(find.byTooltip('New'));
  await t.pumpAndSettle();
  await t.tap(find.text(item));
  await t.pumpAndSettle();
}
