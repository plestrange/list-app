import '../data/models.dart';
import '../data/shopping_models.dart';
import 'aisle_rules.dart';

/// An aisle's items still to buy; a null [aisle] is Other.
typedef ListSection = ({Aisle? aisle, List<ShoppingEntry> entries});

/// The list as shown: the aisles with something to buy in the page's own order
/// (any missing from it after those, by name), then Other. Items are alphabetical
/// within each, ignoring case and accents (owner, 2026-12-24).
List<ListSection> sectionsOf(
  Page page,
  List<Aisle> aisles,
  List<ShoppingEntry> entries,
) {
  final place = {for (final (i, id) in page.defaultAisleOrder.indexed) id: i};
  String sortName(String name) => nameWords(name).join(' ');
  final ordered = [...aisles]
    ..sort((a, b) {
      final (pa, pb) = (place[a.id], place[b.id]);
      if (pa != null || pb != null) {
        return (pa ?? place.length).compareTo(pb ?? place.length);
      }
      final byName = sortName(a.name).compareTo(sortName(b.name));
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });

  final known = {for (final a in aisles) a.id};
  final byAisle = <String, List<(String, ShoppingEntry)>>{};
  for (final e in entries) {
    if (e.checked) continue;
    final aisle = known.contains(e.aisleId) ? e.aisleId : '';
    (byAisle[aisle] ??= []).add((sortName(e.name), e));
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
