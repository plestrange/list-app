import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'firestore.dart';
import 'membership.dart';
import 'models.dart';
import 'pending_deletes.dart';
import 'positions.dart';

/// A store the household shops at. Items are tagged with its [id].
class Store {
  const Store({
    required this.id,
    required this.name,
    required this.position,
    required this.createdAt,
  });

  factory Store.fromSnapshot(DocumentSnapshot<Map<String, Object?>> snap) {
    final d = snap.data() ?? const <String, Object?>{};
    final name = d['name'];
    final position = d['position'];
    return Store(
      id: snap.id,
      name: name is String ? name : '',
      position: position is num ? position.toDouble() : positionGap,
      createdAt: readTime(d['createdAt']),
    );
  }

  final String id;
  final String name;
  final double position;

  /// Null while the server's time is on its way.
  final DateTime? createdAt;
}

/// households/{hid}: who has joined, and the stores they share.
///
/// Store writes are sent at once and never waited for; [PendingDeletes.track]
/// follows each.
class HouseholdRepository {
  HouseholdRepository(this._db, {PendingDeletes? pending})
    : _pending = pending ?? PendingDeletes();

  final FirebaseFirestore _db;
  final PendingDeletes _pending;

  DocumentReference<Map<String, Object?>> _household(String hid) =>
      _db.collection('households').doc(hid);
  CollectionReference<Map<String, Object?>> _stores(String hid) =>
      _household(hid).collection('stores');

  /// Records [uid] as a member of [hid], making the household if it's new. One
  /// merged write with no read first, so it works offline and may be repeated.
  Future<void> join(String hid, String uid) => _household(hid).set({
    'memberUids': FieldValue.arrayUnion([uid]),
    'updatedAt': FieldValue.serverTimestamp(),
  }, SetOptions(merge: true));

  /// The household's stores in order, ties by ID.
  Stream<List<Store>> watchStores(String hid) =>
      _stores(hid).snapshots().map(_read);

  /// The stores the server has, in order. Throws when it can't be reached.
  Future<List<Store>> fetchStores(String hid) async =>
      _read(await _stores(hid).get(const GetOptions(source: Source.server)));

  static List<Store> _read(QuerySnapshot<Map<String, Object?>> snap) =>
      [for (final d in snap.docs) Store.fromSnapshot(d)]
        ..sort((a, b) => comparePositioned(a.position, a.id, b.position, b.id));

  /// Makes a store and returns its ID.
  String createStore(String hid, String name, {required double position}) {
    final clean = _cleanName(name);
    final ref = _stores(hid).doc();
    _pending.track(
      ref.set({
        'name': clean,
        'position': position,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }),
    );
    return ref.id;
  }

  void renameStore(String hid, String storeId, String name) =>
      _update(hid, storeId, {'name': _cleanName(name)});

  void setStorePosition(String hid, String storeId, double position) =>
      _update(hid, storeId, {'position': position});

  /// Deletes the store only. Items keep its ID among their tags, which is ignored
  /// while there is no such store, so [restoreStore] brings every tag back.
  void deleteStore(String hid, String storeId) =>
      _pending.track(_stores(hid).doc(storeId).delete());

  /// Undoes [deleteStore]: the same store under its old ID.
  void restoreStore(String hid, Store store) => _pending.track(
    _stores(hid).doc(store.id).set({
      'name': store.name,
      'position': store.position,
      'createdAt': store.createdAt == null
          ? FieldValue.serverTimestamp()
          : Timestamp.fromDate(store.createdAt!),
      'updatedAt': FieldValue.serverTimestamp(),
    }),
  );

  void _update(String hid, String storeId, Map<String, Object?> fields) =>
      _pending.track(
        _stores(hid)
            .doc(storeId)
            .update({...fields, 'updatedAt': FieldValue.serverTimestamp()}),
      );

  static String _cleanName(String name) {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw ArgumentError.value(name, 'name', 'must not be blank');
    }
    return clean;
  }
}

final householdRepositoryProvider = Provider<HouseholdRepository>(
  (ref) => HouseholdRepository(
    ref.watch(firestoreProvider),
    pending: ref.watch(pendingDeletesProvider),
  ),
);

/// The household's stores, in order; none without a household. Loading until it is
/// known whether there is one.
final storesProvider = StreamProvider<List<Store>>((ref) {
  final (known, hid) = ref.watch(
    householdIdProvider.select((h) => (h.hasValue || h.hasError, h.value)),
  );
  if (!known) {
    final never = StreamController<List<Store>>();
    ref.onDispose(never.close);
    return never.stream;
  }
  if (hid == null) return Stream.value(const []);
  return ref.watch(householdRepositoryProvider).watchStores(hid);
});

/// Whether [storesProvider] has its answer for the household as it is now. While it
/// loads its value is missing or an old one, so a store that exists can look new: no
/// store is made until this is true.
final storesKnownProvider = Provider<bool>((ref) {
  final stores = ref.watch(storesProvider);
  return stores.hasValue && !stores.isLoading;
});
