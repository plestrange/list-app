import '../data/models.dart';
import '../data/shopping_models.dart';
import 'aisle_rules.dart';

/// An aisle's items still to buy; a null [aisle] is Other.
typedef ListSection = ({Aisle? aisle, List<ShoppingEntry> entries});

String _sortName(String name) => nameWords(name).join(' ');

/// [aisles] in [order]; any missing from it after those, oldest first, then by name.
List<Aisle> orderedAisles(List<String> order, List<Aisle> aisles) {
  final place = {for (final (i, id) in order.indexed) id: i};
  return [...aisles]..sort((a, b) {
    final (pa, pb) = (place[a.id], place[b.id]);
    if (pa != null || pb != null) {
      return (pa ?? place.length).compareTo(pb ?? place.length);
    }
    // One still waiting for the server's time was only just added.
    final (at, bt) = (a.createdAt, b.createdAt);
    final byAge = at == null || bt == null
        ? (at == null ? 1 : 0) - (bt == null ? 1 : 0)
        : at.compareTo(bt);
    if (byAge != 0) return byAge;
    final byName = _sortName(a.name).compareTo(_sortName(b.name));
    return byName != 0 ? byName : a.id.compareTo(b.id);
  });
}

/// The order to store after moving the aisle at [from] in [shown] to [to] (its index
/// once it is taken out, as onReorderItem gives it). IDs in [order] that aren't shown
/// keep their index there: a deleted aisle may come back with Undo.
List<String> reorderAisles(
  List<String> order,
  List<Aisle> shown,
  int from,
  int to,
) {
  final ids = [for (final a in shown) a.id];
  final known = ids.toSet();
  ids.insert(to, ids.removeAt(from));
  var next = 0;
  return [
    for (final id in order.toSet()) known.contains(id) ? ids[next++] : id,
    ...ids.skip(next),
  ];
}

/// The list as shown: the aisles with something to buy, in the order used at
/// [storeId] (null = All), then Other. Items are alphabetical
/// within each, ignoring case and accents (owner, 2026-12-24).
List<ListSection> sectionsOf(
  Page page,
  List<Aisle> aisles,
  List<ShoppingEntry> entries, {
  String? storeId,
}) {
  final ordered = orderedAisles(page.aisleOrderFor(storeId), aisles);
  final known = {for (final a in aisles) a.id};
  final byAisle = <String, List<(String, ShoppingEntry)>>{};
  for (final e in entries) {
    if (e.checked) continue;
    final aisle = known.contains(e.aisleId) ? e.aisleId : '';
    (byAisle[aisle] ??= []).add((_sortName(e.name), e));
  }
  List<ShoppingEntry>? inAisle(String id) {
    final list = byAisle[id];
    if (list == null) return null;
    list.sort((a, b) {
      final byName = a.$1.compareTo(b.$1);
      return byName != 0 ? byName : a.$2.id.compareTo(b.$2.id);
    });
    return [for (final (_, e) in list) e];
  }

  return [
    for (final a in ordered)
      if (inAisle(a.id) case final entries?) (aisle: a, entries: entries),
    if (inAisle('') case final entries?) (aisle: null, entries: entries),
  ];
}
