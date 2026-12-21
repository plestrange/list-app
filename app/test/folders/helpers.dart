import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';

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

Future<void> pumpHome(WidgetTester tester, FakeFirebaseFirestore db) =>
    pumpApp(tester, signedIn(), db: db);
