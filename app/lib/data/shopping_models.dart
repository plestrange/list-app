import 'package:cloud_firestore/cloud_firestore.dart';

import 'models.dart';
import 'positions.dart';

String _text(Object? raw) => raw is String ? raw : '';

/// One of a shopping list's own aisles.
class Aisle {
  const Aisle({
    required this.id,
    required this.name,
    required this.ruleAisle,
    this.createdAt,
  });

  factory Aisle.fromSnapshot(DocumentSnapshot<Map<String, Object?>> snap) {
    final d = snap.data() ?? const <String, Object?>{};
    final rule = d['ruleAisle'];
    return Aisle(
      id: snap.id,
      name: _text(d['name']),
      ruleAisle: rule is String ? rule : null,
      createdAt: readTime(d['createdAt']),
    );
  }

  final String id;
  final String name;

  /// The key of the starter aisle this was made from, so the aisle rules still
  /// find it after a rename. Null for one the person added, unless they gave it a
  /// starter aisle's name.
  final String? ruleAisle;

  /// Null while the server's time is on its way.
  final DateTime? createdAt;
}

/// Something added to this list before: its suggestion, and the aisle chosen for it.
class RememberedItem {
  const RememberedItem({
    required this.key,
    required this.name,
    required this.aisleId,
    required this.lastUsed,
    this.storeIds = const [],
  });

  factory RememberedItem.fromSnapshot(
    DocumentSnapshot<Map<String, Object?>> snap,
  ) {
    final d = snap.data() ?? const <String, Object?>{};
    final aisle = d['aisleId'];
    return RememberedItem(
      key: snap.id,
      name: _text(d['name']),
      aisleId: aisle is String ? aisle : null,
      lastUsed: readTime(d['lastUsed']),
      storeIds: readStrings(d['storeIds']),
    );
  }

  /// The document ID: `itemKey(name)`.
  final String key;
  final String name;

  /// The aisle the person chose, empty for Other; null when they never have, and
  /// the aisle rules decide.
  final String? aisleId;

  /// Null while the server's time is on its way (treat that as now).
  final DateTime? lastUsed;

  /// The stores it was last tagged with; empty means any store. May hold IDs of
  /// deleted stores: ignore those, but never remove them, as Undo may bring the
  /// store back.
  final List<String> storeIds;
}

/// One thing to buy.
class ShoppingEntry {
  const ShoppingEntry({
    required this.id,
    required this.name,
    required this.aisleId,
    required this.note,
    required this.checked,
    required this.checkedAt,
    required this.position,
    required this.addedBy,
    required this.checkedBy,
    required this.createdAt,
    this.storeIds = const [],
  });

  factory ShoppingEntry.fromSnapshot(
    DocumentSnapshot<Map<String, Object?>> snap,
  ) {
    final d = snap.data() ?? const <String, Object?>{};
    final position = d['position'];
    return ShoppingEntry(
      id: snap.id,
      name: _text(d['name']),
      aisleId: _text(d['aisleId']),
      note: _text(d['note']),
      checked: d['checked'] == true,
      checkedAt: readTime(d['checkedAt']),
      position: position is num ? position.toDouble() : positionGap,
      addedBy: _text(d['addedBy']),
      checkedBy: _text(d['checkedBy']),
      createdAt: readTime(d['createdAt']),
      storeIds: readStrings(d['storeIds']),
    );
  }

  /// The same entry with what a person can edit replaced. Null [storeIds] keeps the
  /// tags it has.
  ShoppingEntry edited({
    required String name,
    required String note,
    required String aisleId,
    List<String>? storeIds,
  }) => ShoppingEntry(
    id: id,
    name: name,
    aisleId: aisleId,
    note: note,
    checked: checked,
    checkedAt: checkedAt,
    position: position,
    addedBy: addedBy,
    checkedBy: checkedBy,
    createdAt: createdAt,
    storeIds: storeIds ?? this.storeIds,
  );

  final String id;
  final String name;

  /// Empty, or naming an aisle that no longer exists, means Other.
  final String aisleId;
  final String note;

  /// A checked entry has left the list; Undo is the only way back.
  final bool checked;

  /// Null when unchecked, and while the server's time is on its way.
  final DateTime? checkedAt;

  /// Its place within its aisle.
  final double position;
  final String addedBy;
  final String checkedBy;
  final DateTime? createdAt;

  /// The stores to buy it at; empty means any store. As with
  /// [RememberedItem.storeIds], IDs of deleted stores are ignored, never removed.
  final List<String> storeIds;
}
