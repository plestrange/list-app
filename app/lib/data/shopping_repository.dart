import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../shopping/aisle_rules.dart';
import '../shopping/item_key.dart';
import 'firestore.dart';
import 'models.dart';
import 'pending_deletes.dart';
import 'positions.dart';
import 'retry_refused.dart';
import 'shopping_models.dart';

/// The most writes in one batch, and a batch never spans two lists: the rules look
/// each list's page up, and Firestore limits lookups per batch. Tested at this size
/// in rules-tests/shopping.test.ts.
const maxBatchWrites = 200;

/// Shopping lists: a page of kind shopping, with its aisles, remembered items and
/// entries under it.
///
/// Every write is sent at once and never waited for: offline, a write's Future
/// completes only when the server confirms it. [PendingDeletes.track] follows each,
/// for the "not synced yet" mark, and logs a refusal (an entry deleted meanwhile,
/// or already checked by the other person, which the screen then shows).
class ShoppingRepository {
  ShoppingRepository(this._db, {PendingDeletes? pending})
    : _pending = pending ?? PendingDeletes();

  final FirebaseFirestore _db;
  final PendingDeletes _pending;

  DocumentReference<Map<String, Object?>> _page(String listId) =>
      _db.collection('pages').doc(listId);
  CollectionReference<Map<String, Object?>> _aisles(String listId) =>
      _page(listId).collection('aisles');
  CollectionReference<Map<String, Object?>> _remembered(String listId) =>
      _page(listId).collection('rememberedItems');
  CollectionReference<Map<String, Object?>> _entries(String listId) =>
      _page(listId).collection('shoppingEntries');

  /// Makes a shopping list with [starterAisles] (or none) and returns its ID.
  ///
  /// It starts with the items [toBuy], each in the starter aisle whose key is its
  /// `ruleAisle` (else in Other). Those and the names in [remembered] are remembered,
  /// without an aisle: nobody chose one.
  ///
  /// It is made private, then shared with [sharedWith], and new for them, by writes of
  /// their own: the rules refuse sharing with someone who has left the household, and
  /// the list must be kept even then.
  String createList(
    String uid, {
    required Placement placement,
    String title = '',
    List<RuleAisle> starterAisles = const [],
    List<({String name, String? ruleAisle})> toBuy = const [],
    List<String> remembered = const [],
    List<String> sharedWith = const [],
  }) {
    final page = _db.collection('pages').doc();
    final aisles = [
      for (final rule in starterAisles) (_aisles(page.id).doc(), rule),
    ];
    var batch = _db.batch()
      ..set(page, {
        'kind': PageKind.shopping.name,
        'title': title,
        'ownerUid': uid,
        'sharedWith': <String>[],
        'newFor': <String>[],
        'folderPos': {uid: placement.toMap()},
        'defaultAisleOrder': [for (final (ref, _) in aisles) ref.id],
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    for (final (ref, rule) in aisles) {
      batch.set(ref, {
        'name': rule.name,
        'ruleAisle': rule.key,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    // The page goes first: the rules refuse items under a page that isn't there.
    var writes = 1 + aisles.length;
    final aisleIds = {for (final (ref, rule) in aisles) rule.key: ref.id};
    for (final item in toBuy) {
      if (writes == maxBatchWrites) {
        _pending.track(batch.commit());
        batch = _db.batch();
        writes = 0;
      }
      batch.set(
        _entries(page.id).doc(),
        _newEntry(
          uid,
          name: _cleanName(item.name),
          // Items are shown alphabetically; nothing sorts by this.
          position: positionGap,
          aisleId: aisleIds[item.ruleAisle] ?? '',
        ),
      );
      writes++;
    }
    _pending.track(batch.commit());
    for (final name in [for (final item in toBuy) item.name, ...remembered]) {
      rememberItem(page.id, _cleanName(name));
    }
    for (final person in sharedWith) {
      _pending.track(
        page.update({
          'sharedWith': FieldValue.arrayUnion([person]),
          'newFor': FieldValue.arrayUnion([person]),
        }),
      );
    }
    return page.id;
  }

  Stream<List<T>> _watch<T>(
    CollectionReference<Map<String, Object?>> collection,
    T Function(DocumentSnapshot<Map<String, Object?>>) read, [
    int Function(T, T)? compare,
  ]) => retryRefused(
    () => collection.snapshots().map(
      (snap) => [for (final d in snap.docs) read(d)]..sort(compare),
    ),
    _db.waitForPendingWrites,
  );

  /// The list's aisles, in no useful order: the page's `defaultAisleOrder` has it.
  Stream<List<Aisle>> watchAisles(String listId) => _watch(
    _aisles(listId),
    Aisle.fromSnapshot,
    (a, b) => a.id.compareTo(b.id),
  );

  /// Newest first; one still waiting for its server time counts as just used.
  Stream<List<RememberedItem>> watchRememberedItems(String listId) =>
      _watch(_remembered(listId), RememberedItem.fromSnapshot, (a, b) {
        final (at, bt) = (a.lastUsed, b.lastUsed);
        final c = at == null || bt == null
            ? (at == null ? 0 : 1) - (bt == null ? 0 : 1)
            : bt.compareTo(at);
        return c != 0 ? c : a.key.compareTo(b.key);
      });

  /// Every entry by position, checked ones included: the screen hides those.
  Stream<List<ShoppingEntry>> watchEntries(String listId) => _watch(
    _entries(listId),
    ShoppingEntry.fromSnapshot,
    (a, b) => comparePositioned(a.position, a.id, b.position, b.id),
  );

  /// Adds something to buy and returns its ID. Always a new entry, even when the
  /// same thing was just checked off. [aisleId] isn't remembered here, as it may
  /// come from the aisle rules; [setEntryAisle] is the person's own choice.
  ///
  /// [storeIds] are tags brought back from the remembered item, so they aren't
  /// remembered again. [filterStoreId] is the store the list is filtered to: it is
  /// added to the entry's tags and remembered.
  String addEntry(
    String listId,
    String uid, {
    required String name,
    required double position,
    String aisleId = '',
    String note = '',
    List<String> storeIds = const [],
    String? filterStoreId,
  }) {
    final clean = _cleanName(name);
    final tags = {...storeIds, ?filterStoreId}.toList();
    final ref = _entries(listId).doc();
    _pending.track(
      ref.set(
        _newEntry(
          uid,
          name: clean,
          position: position,
          aisleId: aisleId,
          note: note,
          storeIds: tags,
        ),
      ),
    );
    rememberItem(listId, clean, addStoreIds: [?filterStoreId]);
    return ref.id;
  }

  static Map<String, Object?> _newEntry(
    String uid, {
    required String name,
    required double position,
    String aisleId = '',
    String note = '',
    List<String> storeIds = const [],
  }) => {
    'name': name,
    'aisleId': aisleId,
    'note': note,
    'checked': false,
    'position': position,
    'addedBy': uid,
    'checkedBy': '',
    ..._storeIdsField(storeIds),
    'createdAt': FieldValue.serverTimestamp(),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  /// Moves [entry] to [position] in the aisle [aisleId] (empty = Other), and
  /// remembers that aisle for next time, unless [remember] is false.
  void setEntryAisle(
    String listId,
    ShoppingEntry entry,
    String aisleId, {
    required double position,
    bool remember = true,
  }) {
    _update(listId, entry.id, {'aisleId': aisleId, 'position': position});
    if (remember) rememberItem(listId, entry.name, aisleId: aisleId);
  }

  /// Tags [entry] with the stores [add] and untags it from [remove], and remembers
  /// the same change for next time, unless [remember] is false. Only the stores
  /// named change, so the other person's tags stay.
  void changeEntryStores(
    String listId,
    ShoppingEntry entry, {
    List<String> add = const [],
    List<String> remove = const [],
    bool remember = true,
  }) {
    final changes = _tagChanges(add, remove);
    if (changes.isEmpty) return;
    for (final change in changes) {
      _update(listId, entry.id, {'storeIds': change});
    }
    if (remember) {
      rememberItem(
        listId,
        entry.name,
        addStoreIds: add,
        removeStoreIds: remove,
      );
    }
  }

  /// Makes an aisle, last in the list's order, and returns its ID. [ruleAisle] is the
  /// key of the starter aisle whose rules it gets.
  String createAisle(String listId, String name, {String? ruleAisle}) {
    final clean = _cleanName(name);
    final ref = _aisles(listId).doc();
    final batch = _db.batch()
      ..set(ref, {
        'name': clean,
        'ruleAisle': ?ruleAisle,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      })
      ..update(_page(listId), {
        'defaultAisleOrder': FieldValue.arrayUnion([ref.id]),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    _pending.track(batch.commit());
    return ref.id;
  }

  void renameAisle(String listId, String aisleId, String name) =>
      _pending.track(
        _aisles(listId).doc(aisleId).update({
          'name': _cleanName(name),
          'updatedAt': FieldValue.serverTimestamp(),
        }),
      );

  /// Deletes the aisle only. Items and aisle orders keep its ID, which is ignored
  /// while there is no such aisle, so [restoreAisle] puts everything back.
  void deleteAisle(String listId, String aisleId) =>
      _pending.track(_aisles(listId).doc(aisleId).delete());

  /// Undoes [deleteAisle]: the same aisle under its old ID.
  void restoreAisle(String listId, Aisle aisle) => _pending.track(
    _aisles(listId).doc(aisle.id).set({
      'name': aisle.name,
      'ruleAisle': ?aisle.ruleAisle,
      'createdAt': aisle.createdAt == null
          ? FieldValue.serverTimestamp()
          : Timestamp.fromDate(aisle.createdAt!),
      'updatedAt': FieldValue.serverTimestamp(),
    }),
  );

  /// Sets the list's own aisle order, which stores without their own follow.
  void setAisleOrder(String listId, List<String> aisleIds) =>
      _updatePage(listId, {'defaultAisleOrder': aisleIds});

  /// Gives [storeId] its own aisle order on this list; other stores keep theirs.
  void setStoreAisleOrder(
    String listId,
    String storeId,
    List<String> aisleIds,
  ) => _updatePage(listId, {'storeAisleOrders.$storeId': aisleIds});

  /// Makes [storeId] follow the list's own aisle order again.
  void clearStoreAisleOrder(String listId, String storeId) =>
      _updatePage(listId, {'storeAisleOrders.$storeId': FieldValue.delete()});

  void _updatePage(String listId, Map<String, Object?> fields) =>
      _pending.track(
        _page(listId)
            .update({...fields, 'updatedAt': FieldValue.serverTimestamp()}),
      );

  void setEntryNote(String listId, String entryId, String note) =>
      _update(listId, entryId, {'note': note});

  /// Renames the entry and, unless [remember] is false, remembers the new name;
  /// the old one stays remembered.
  void renameEntry(
    String listId,
    String entryId,
    String name, {
    bool remember = true,
  }) {
    final clean = _cleanName(name);
    _update(listId, entryId, {'name': clean});
    if (remember) rememberItem(listId, clean);
  }

  void setEntryPosition(String listId, String entryId, double position) =>
      _update(listId, entryId, {'position': position});

  /// Checks the entry off for [uid]. Refused when it is already checked.
  void checkEntry(String listId, String entryId, String uid) =>
      _update(listId, entryId, {
        'checked': true,
        'checkedAt': FieldValue.serverTimestamp(),
        'checkedBy': uid,
      });

  /// Puts back an entry this person checked. Nothing happens when it has been
  /// deleted meanwhile, or when the check that counts is someone else's.
  void undoCheck(String listId, String entryId) => _update(listId, entryId, {
    'checked': false,
    'checkedAt': FieldValue.delete(),
    'checkedBy': '',
  });

  void deleteEntry(String listId, String entryId) =>
      _pending.track(_entries(listId).doc(entryId).delete());

  /// Undoes [deleteEntry] on an unchecked [entry]: the same entry under its old ID.
  /// [addedBy] must be the list's owner or someone it is shared with, or the rules
  /// refuse it.
  void restoreEntry(
    String listId,
    ShoppingEntry entry, {
    required String addedBy,
  }) => _pending.track(
    _entries(listId).doc(entry.id).set({
      'name': entry.name,
      'aisleId': entry.aisleId,
      'note': entry.note,
      'checked': false,
      'position': entry.position,
      'addedBy': addedBy,
      'checkedBy': '',
      ..._storeIdsField(entry.storeIds),
      'createdAt': entry.createdAt == null
          ? FieldValue.serverTimestamp()
          : Timestamp.fromDate(entry.createdAt!),
      'updatedAt': FieldValue.serverTimestamp(),
    }),
  );

  /// Deletes entries checked more than a day before [now], and returns how many.
  /// Asks the server, not the cache: an old cached copy could show as checked an
  /// entry that Undo has since put back. Offline it does nothing; the next time
  /// the list opens will do.
  Future<int> deleteOldChecked(String listId, {DateTime? now}) async {
    final cutoff = (now ?? DateTime.now()).subtract(const Duration(days: 1));
    final QuerySnapshot<Map<String, Object?>> checked;
    try {
      checked = await _entries(listId)
          .where('checked', isEqualTo: true)
          .get(const GetOptions(source: Source.server));
    } on FirebaseException catch (e) {
      debugPrint('Could not clear old checked items: $e');
      return 0;
    }
    final old = [
      for (final d in checked.docs)
        if (ShoppingEntry.fromSnapshot(d).checkedAt case final at?
            when at.isBefore(cutoff))
          d.reference,
    ];
    for (var i = 0; i < old.length; i += maxBatchWrites) {
      final batch = _db.batch();
      old.skip(i).take(maxBatchWrites).forEach(batch.delete);
      _pending.track(batch.commit());
    }
    return old.length;
  }

  void _update(String listId, String entryId, Map<String, Object?> fields) =>
      _pending.track(
        _entries(listId)
            .doc(entryId)
            .update({...fields, 'updatedAt': FieldValue.serverTimestamp()}),
      );

  /// The `storeIds` of a new entry: left out when empty. The rules and the app deploy
  /// separately, and rules from before stores refuse the field, losing the item.
  static Map<String, Object?> _storeIdsField(List<String> storeIds) => {
    if (storeIds.isNotEmpty) 'storeIds': storeIds,
  };

  /// The writes that make a change of tags: one write can't both add to and remove
  /// from the same array.
  static List<FieldValue> _tagChanges(List<String> add, List<String> remove) =>
      [
        if (add.isNotEmpty) FieldValue.arrayUnion(add),
        if (remove.isNotEmpty) FieldValue.arrayRemove(remove),
      ];

  /// Remembers [name] as just used, [aisleId] as its aisle when given, and the
  /// stores it is now tagged with or no longer tagged with.
  ///
  /// set(merge) naming only what changed: both phones may make the same item
  /// offline, and the second mustn't erase the first's aisle. Always a write of its
  /// own, so a refused entry write can't take it down too.
  void rememberItem(
    String listId,
    String name, {
    String? aisleId,
    List<String> addStoreIds = const [],
    List<String> removeStoreIds = const [],
  }) {
    final changes = _tagChanges(addStoreIds, removeStoreIds);
    for (final change in changes.isEmpty ? [null] : changes) {
      _pending.track(
        _remembered(listId).doc(itemKey(name)).set({
          'name': name,
          'lastUsed': FieldValue.serverTimestamp(),
          'aisleId': ?aisleId,
          'storeIds': ?change,
        }, SetOptions(merge: true)),
      );
    }
  }

  static String _cleanName(String name) {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw ArgumentError.value(name, 'name', 'must not be blank');
    }
    return clean;
  }
}

final shoppingRepositoryProvider = Provider<ShoppingRepository>(
  (ref) => ShoppingRepository(
    ref.watch(firestoreProvider),
    pending: ref.watch(pendingDeletesProvider),
  ),
);
