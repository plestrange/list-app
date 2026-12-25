import '../data/shopping_models.dart';
import 'aisle_rules.dart';
import 'item_key.dart';

/// The aisle [name] goes in on this list: the one chosen for it before, else (also
/// when that one has been deleted) the one the aisle rules give. Empty for Other, which is
/// also the answer when the rules' aisle isn't on the list.
///
/// [remembered] is newest first. A choice made for the same thing under another
/// key (a plural [itemKey] doesn't know) counts too, after the exact item's own.
String aisleFor(
  String name, {
  required List<RememberedItem> remembered,
  required List<Aisle> aisles,
  required AisleRules? rules,
}) {
  final chosen = _chosenAisle(name, remembered);
  if (chosen != null && (chosen.isEmpty || aisles.any((a) => a.id == chosen))) {
    return chosen;
  }
  final rule = rules?.match(name);
  if (rule == null) return '';
  for (final a in aisles) {
    if (a.ruleAisle == rule) return a.id;
  }
  return '';
}

String? _chosenAisle(String name, List<RememberedItem> remembered) {
  final key = itemKey(name);
  for (final item in remembered) {
    if (item.key == key && item.aisleId != null) return item.aisleId;
  }
  if (isOwnItem(name)) return null;
  for (final item in remembered) {
    if (item.aisleId != null &&
        !isOwnItem(item.name) &&
        sameName(item.name, name)) {
      return item.aisleId;
    }
  }
  return null;
}

/// The tags to give [name] when it's added: the exact item's own, even when it has
/// none (any store), else those of the newest item that is the same thing under
/// another key, as in [aisleFor]. IDs of deleted stores are kept.
List<String> storeIdsFor(String name, List<RememberedItem> remembered) {
  final key = itemKey(name);
  for (final item in remembered) {
    if (item.key == key) return item.storeIds;
  }
  if (isOwnItem(name)) return const [];
  for (final item in remembered) {
    if (!isOwnItem(item.name) && sameName(item.name, name)) {
      return item.storeIds;
    }
  }
  return const [];
}

/// One line under the add box.
class Suggestion {
  const Suggestion({
    required this.name,
    required this.aisleId,
    required this.storeIds,
    required this.onList,
  });

  final String name;

  /// Where it would go; empty for Other.
  final String aisleId;

  /// The tags it would get back; may hold IDs of deleted stores.
  final List<String> storeIds;

  /// It is still to buy on this list.
  final bool onList;
}

/// What to offer for [query]: this list's [remembered] items in the order given
/// (newest first), then the rules' catalog. Every word typed must start a word of
/// the name, or be its singular or plural.
List<Suggestion> suggest(
  String query, {
  required List<RememberedItem> remembered,
  required List<ShoppingEntry> entries,
  required List<Aisle> aisles,
  required AisleRules? rules,
  int limit = 8,
}) {
  final typed = nameWords(query);
  if (typed.isEmpty) return const [];
  bool matches(String name) {
    final words = nameWords(name);
    return typed.every(
      (t) => words.any((w) => w.startsWith(t) || sameWord(w, t)),
    );
  }

  final toBuy = {
    for (final e in entries)
      if (!e.checked) itemKey(e.name),
  };
  final known = {for (final r in remembered) r.key};
  final names =
      [
        for (final r in remembered)
          if (matches(r.name)) r.name,
      ].followedBy([
        for (final c in rules?.catalog ?? const <Never>[])
          if (matches(c.phrase) && !known.contains(itemKey(c.phrase))) c.phrase,
      ]);
  return [
    for (final name in names.take(limit))
      Suggestion(
        name: name,
        aisleId: aisleFor(
          name,
          remembered: remembered,
          aisles: aisles,
          rules: rules,
        ),
        storeIds: storeIdsFor(name, remembered),
        onList: toBuy.contains(itemKey(name)),
      ),
  ];
}
