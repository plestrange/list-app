import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_service.dart';
import 'firestore.dart';
import 'models.dart';

/// users/{uid}: the person's name, email and view settings.
class UserRepository {
  UserRepository(this._db);

  final FirebaseFirestore _db;

  DocumentReference<Map<String, Object?>> _doc(String uid) =>
      _db.collection('users').doc(uid);

  /// Creates the user document on first sign-in; later sign-ins refresh the name
  /// and email and keep `createdAt`.
  Future<void> ensureUser(AppUser user) async {
    final ref = _doc(user.uid);
    final existing = await ref.get();
    if (existing.exists) {
      await ref.update({
        'name': user.name,
        'email': user.email,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      await ref.set({
        'name': user.name,
        'email': user.email,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  /// The time by the server's clock, for what a phone with a wrong clock mustn't
  /// decide. Needs [uid]'s user document. Offline it waits until online.
  Future<DateTime> serverNow(String uid) async {
    await _doc(uid).update({'updatedAt': FieldValue.serverTimestamp()});
    final snap = await _doc(uid).get(const GetOptions(source: Source.server));
    // Null while another write of ours to the document is on its way.
    final at = snap.data()?['updatedAt'];
    if (at is! Timestamp) throw StateError('No server time yet');
    return at.toDate();
  }

  Stream<SortMode> watchUnfiledSort(String uid) => _doc(uid).snapshots().map((
    snap,
  ) {
    final views = snap.data()?['views'];
    final unfiled = views is Map ? views['unfiled'] : null;
    return SortMode.parse(unfiled is Map ? unfiled['sort'] as String? : null);
  });

  Future<void> setUnfiledSort(String uid, SortMode mode) => _doc(uid).update({
    'views.unfiled.sort': mode.name,
    'updatedAt': FieldValue.serverTimestamp(),
  });
}

final userRepositoryProvider = Provider<UserRepository>(
  (ref) => UserRepository(ref.watch(firestoreProvider)),
);
