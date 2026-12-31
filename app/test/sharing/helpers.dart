import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/widgets.dart' show Icon;
import 'package:flutter_test/flutter_test.dart';

import '../folders/helpers.dart';
import '../notes/helpers.dart';
import '../shopping/helpers.dart';

/// The other person in the household.
const sam = 'u2';

/// Puts [uid] and [sam] in the household [memberDb] names. Without a [name], Sam's
/// users document isn't there.
Future<void> seedSam(FakeFirebaseFirestore db, {String? name = 'Sam'}) async {
  await db.doc('households/home').set({
    'memberUids': [uid, sam],
  });
  if (name != null) await db.doc('users/$sam').set({'name': name});
}

/// The icon on the card of a page more than one person is on.
final sharedMark = find.byWidgetPredicate(
  (w) => w is Icon && w.semanticLabel == 'Shared',
);

/// A page to share: a note or a shopping list, with the same tests for both.
enum Kind {
  note('/note/shared', 'Note menu'),
  list('/list/shared', 'List menu');

  const Kind(this.path, this.menu);

  final String path;

  /// Its menu button's tooltip.
  final String menu;

  /// Seeds it as page "shared", called "Grocery".
  Future<void> seed(
    FakeFirebaseFirestore db, {
    String owner = uid,
    List<String> sharedWith = const [],
    List<String> newFor = const [],
  }) => switch (this) {
    note => seedNote(
      db,
      'shared',
      title: 'Grocery',
      body: '- [ ] milk',
      owner: owner,
      sharedWith: sharedWith,
      newFor: newFor,
    ),
    list => seedList(
      db,
      id: 'shared',
      title: 'Grocery',
      owner: owner,
      sharedWith: sharedWith,
      newFor: newFor,
    ),
  };
}

Future<Map<String, Object?>> sharedDoc(FakeFirebaseFirestore db) async =>
    (await db.doc('pages/shared').get()).data()!;
