import '../data/shopping_models.dart';

/// The last checks made on one list since it was opened, on this device only.
class CheckHistory {
  static const _kept = 10;

  /// Entry IDs, newest last.
  final _checks = <String>[];

  void add(String entryId) {
    _checks
      ..remove(entryId)
      ..add(entryId);
    if (_checks.length > _kept) _checks.removeAt(0);
  }

  void remove(String entryId) => _checks.remove(entryId);

  /// The newest check that can still be undone: its entry exists and is still
  /// checked, by [uid]. Newer ones that can't be are forgotten.
  ShoppingEntry? latest(List<ShoppingEntry> entries, String uid) {
    while (_checks.isNotEmpty) {
      for (final e in entries) {
        if (e.id == _checks.last && e.checked && e.checkedBy == uid) return e;
      }
      _checks.removeLast();
    }
    return null;
  }
}
