# Shopping list screen (Stage 4, PR 11) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make, open and use a shopping list: add with suggestions, see items by aisle, check off, undo. Singular and plural names count as one item.

**Architecture:**
- Tasks 1–3 are pure Dart: the item key, the aisle rules, and the functions that pick an aisle and suggest items.
- Tasks 4–7 are the screen on top of PR 11a's `ShoppingRepository`, one stream provider per collection.
- No change to Firestore rules or data shape. The key function changes, which is safe only because no screen has stored a key yet.

**Tech Stack:** Dart/Flutter, Riverpod 3, go_router, `fake_cloud_firestore`. No new dependencies.

**Spec:** [Stage 4 design](../specs/2026-12-23-stage-4-shopping-design.md), [main design](../specs/2026-12-18-list-app-design.md) (Goal 3, Behaviour details, Aisle rules), [data model](../../data-model.md).

## The plurals problem

`itemKey` turns a name into the remembered item's document ID. When singular and plural get different keys, the list remembers two items, and an aisle chosen for one is unknown to the other. Measured on 2026-12-24 with 260 singular/plural pairs (many deliberately awkward): **90 split**, not just the five we knew of. Examples: chili, shelf, lens, brie, ceviche, bus, canvas, axe, horseshoe.

Two layers fix it:

1. **The key trims both forms to the same stem** (Task 1). It is never shown, so it needn't be a word: "axe" and "axes" both become `ax`. In a prototype this left 23 of the 260 split, nearly all things nobody shops for (mice, geese, aliases). Run over the Mac's dictionary, the words it newly merges are not shopping items ("haggis"/"haggy", "vase"/"vas").
2. **Choosing an aisle falls back to a looser match** (Task 3), so a pair the key still misses usually finds its aisle anyway. This layer can be improved at any time; the key can't.

**One pair must stay apart:** "pepper" is the spice (Pantry) and "peppers" are fresh (Produce), by the owner's decision, but they share a key today. "Bell pepper" and "bell peppers" still merge.

## Global Constraints

- **`itemKey` freezes when this PR merges.** After that, rows in its test may be added, never changed.
- Aisle order of precedence: remembered choice → aisle rules → Other. `RememberedItem.aisleId`: null = never chosen, `''` = chose Other.
- A rule whose aisle isn't on the list, or a remembered aisle since deleted, gives Other.
- "frozen" or "canned" anywhere in a name decides the aisle: Frozen or Pantry, whatever else matches.
- **Items are alphabetical within each aisle,** Other included (owner, 2026-12-24), ignoring case and accents; aisles keep the list's own order. `position` is still written because the rules require it, but nothing sorts by it: new entries get `positionGap`, and moving aisle keeps the entry's own.
- Checked entries are never shown. Re-adding always makes a new entry.
- Undo: own checks only, newest first, one per tap, the last 10 since the list was opened.
- Adding and checking off are each one or two taps. Writes are never awaited.
- `NoteScreen` keeps listening to `allMyPagesProvider`.
- Asset loading never completes under `flutter test --platform chrome`, so widget tests override the rules provider.
- Left for PR 12: stores, adding/renaming/reordering/deleting aisles, "items in Other". Left for 11b: card previews, tabs, Convert.

## Review Focus

1. **"pepper" then "peppers" on one list:** two remembered items, in Pantry and Produce; moving one doesn't move the other. (Tasks 1, 3)
2. **Undo after the entry was deleted, or checked by someone else since:** that step is skipped and the one before is undone. (Task 6)
3. **The aisle rules fail to load:** the list still opens and items can be added; they go to Other. (Task 4)
4. **The same item typed while it's still on the list:** no duplicate; a message says it's already there. (Task 5)
5. **An entry in an aisle that no longer exists:** it shows under Other, never disappears. (Task 4)

---

### Task 1: One key for singular and plural

**Files:**
- Modify: `app/lib/shopping/item_key.dart`, `docs/data-model.md`, `docs/data-model.html` (the key's description)
- Test: `app/test/shopping/item_key_test.dart`
- Commit with it: this plan, and the alphabetical-order decision already written in the Stage 4 design, `docs/data-model.md` and `docs/data-model.html`

**Interfaces:**
- Produces: `String itemKey(String name)`, unchanged signature; `bool isOwnItem(String name)`, true for names that never merge with their singular or plural (`pepper`, `peppers`, `glass`, `glasses`; whole name, after the key's clean-up).

- [ ] **Step 1: Change the tests.** These existing rows change (allowed this once): `quiches` → `i-quich`, `brioches` → `i-brioch`, `canoes` → `i-cano`. Add:

```dart
const _pairs = [
  ('chili', 'chilies'), ('chili', 'chilis'), ('chilli', 'chillies'),
  ('shelf', 'shelves'), ('bookshelf', 'bookshelves'), ('scarf', 'scarves'),
  ('lens', 'lenses'), ('brie', 'bries'), ('ceviche', 'ceviches'),
  ('quiche', 'quiches'), ('mousse', 'mousses'), ('axe', 'axes'),
  ('bus', 'buses'), ('gas', 'gases'), ('citrus', 'citruses'),
  ('canvas', 'canvases'), ('thermos', 'thermoses'), ('trellis', 'trellises'),
  ('horseshoe', 'horseshoes'), ('canoe', 'canoes'), ('shoe', 'shoes'),
  ('headache', 'headaches'), ('cheese', 'cheeses'), ('hose', 'hoses'),
  ('fuse', 'fuses'), ('pie', 'pies'), ('bell pepper', 'bell peppers'),
];
const _apart = [
  ('pepper', 'peppers'), ('glass', 'glasses'), ('valve', 'half'),
  ('mousse', 'mouse'), ('base', 'bass'), ('cloth', 'clothes'),
];
```

  One test per pair: `itemKey(a) == itemKey(b)`, and `!=` for `_apart`.
- [ ] **Step 2: Run to see them fail.** In `app/`: `flutter test test/shopping/item_key_test.dart`. Expected: the changed rows and the split pairs fail.
- [ ] **Step 3: Implement.** The last word goes through three steps. Everything else in `itemKey` stays.
  1. **Exceptions:** the whole name `peppers` stays `peppers`. By last word: `glasses`, `molasses`, `clothes`, `lens`, `canvas`, `iris`, `thermos`, `trellis`, `atlas`, `clevis`, `christmas` stay; `leaves, loaves, halves, shelves, bookshelves, scarves, calves, hooves, wolves` → their `-f` form; `knives` → `knife`. The `quiches`, `brioches` and `canoes` entries go.
  2. **Drop the plural:** today's rules in today's order, without the `-ie` rule (now in step 3). Words of 3 letters or fewer stay.
  3. **Trim the ending,** first match only (n = length now):

| Ends in | When | Becomes |
|---|---|---|
| `ie` | n > 3 | `y` |
| `i` | n > 3 | `y` |
| `oe` | n > 4 | `o` |
| `xe` | n > 2 | `x` |
| `che`, `she`, `se`, `ze` | n > 3 | without the `e` |

  Step 3 also applies to words step 2 left alone, but not to the exceptions.
- [ ] **Step 4: Run on both platforms.** `flutter test test/shopping/item_key_test.dart && flutter test --platform chrome test/shopping/item_key_test.dart`. Expected: PASS.
- [ ] **Step 5: Update the data model docs:** both forms are trimmed to one stem, with "pepper"/"peppers" and "glass"/"glasses" kept apart; frozen from PR 11.
- [ ] **Step 6: Commit.** `fix: singular and plural names share one key`

### Task 2: Frozen, canned and pepper in the aisle rules

**Files:**
- Modify: `app/lib/shopping/aisle_rules.dart`, `app/assets/aisle_rules.json`
- Test: `app/test/shopping/aisle_rules_test.dart`, `app/test/shopping/aisle_rules_asset_test.dart`

**Interfaces:**
- Produces:
  - Two optional lists per aisle in the JSON: `"always"` (a word that decides the aisle wherever it appears) and `"exact"` (a whole name, matched without the plural rule).
  - `bool sameName(String a, String b)`: same number of words, each pair a `sameWord`. The asset test's `clash` uses it.
  - `catalog` is computed once and unmodifiable, as is `RuleAisle.phrases`. It includes `exact` names, not `always` words.

- [ ] **Step 1: Write the failing tests.** On the shipped file, add to the spot checks:

```dart
'pepper': 'pantry', 'Pepper': 'pantry', 'peppers': 'produce',
'bell pepper': 'produce', 'red pepper': 'produce',
'frozen mango chunks': 'frozen', 'frozen orange juice': 'frozen',
'Peas, frozen': 'frozen', 'canned peaches': 'pantry',
'canned chicken': 'pantry', 'strawberry yogurt': 'dairy-eggs',
'tomato soup': 'pantry', 'tomato paste': 'pantry', 'Dr Pepper': 'beverages',
'ginger ale': 'beverages', 'hash browns': 'frozen', 'egg rolls': 'frozen',
'whipping cream': 'dairy-eggs', 'hand cream': 'personal-care',
'shaving cream': 'personal-care', 'ice cream': 'frozen',
'half&half': 'dairy-eggs', "M & M's": 'snacks', 'lemon juice': 'pantry',
```

  On small inline JSON: `always` beats a longer phrase in another aisle; with two `always` words the first in the name wins; `exact` doesn't match its plural or a longer name; a non-text entry in either list throws `FormatException`; `catalog` can't be modified; `nameWords('Košice')` folds `č š ž` like other accents.
- [ ] **Step 2: Run to see them fail.** `flutter test test/shopping/`
- [ ] **Step 3: Implement.** `match` checks `exact`, then `always`, then phrases as today.
- [ ] **Step 4: Add the data.** `always`: frozen → `frozen`; pantry → `canned`. `exact`: pantry → `pepper`. Phrases:
  - **Pantry:** soup, broth, stock, tomato paste, diced tomatoes, crushed tomatoes, egg noodles, evaporated milk, condensed milk, chocolate chips, pizza sauce, bread crumbs, cake mix, tuna, chili powder, pickles, olives, cayenne pepper, white pepper, lemon juice, applesauce, mac and cheese
  - **Dairy:** cream, creamer, whipping cream, half&half
  - **Beverages:** Dr Pepper, ginger ale
  - **Frozen:** hash browns, egg rolls
  - **Bakery:** pizza dough
  - **Snacks:** M and M's
  - **Personal care:** hand cream
- [ ] **Step 5: Run.** `flutter test test/shopping/`. Expected: PASS, including "no phrase is in two aisles".
- [ ] **Step 6: Commit.** `feat: frozen, canned and pepper decide the aisle`

Flavour words need no rule of their own: the rightmost match already wins, so "strawberry yogurt" is Dairy. The spot check pins it.

### Task 3: Picking an aisle and suggesting items

**Files:**
- Create: `app/lib/shopping/suggestions.dart`
- Test: `app/test/shopping/suggestions_test.dart`

**Interfaces:**
- Consumes: `itemKey`, `isOwnItem`, `sameName`, `nameWords`, `AisleRules`, `Aisle`, `RememberedItem`, `ShoppingEntry`.
- Produces:

```dart
String aisleFor(String name, {
  required List<RememberedItem> remembered, // newest first
  required List<Aisle> aisles,
  required AisleRules? rules,
}); // an aisle ID on this list, or '' for Other

class Suggestion {
  final String name;
  final String aisleId;
  final bool onList;
}

List<Suggestion> suggest(String query, {
  required List<RememberedItem> remembered,
  required List<ShoppingEntry> entries,
  required List<Aisle> aisles,
  required AisleRules? rules,
  int limit = 8,
});
```

- [ ] **Step 1: Write the failing tests.**
  - `aisleFor`: a remembered choice beats a rule; a remembered `''` stays Other although a rule matches; a null `aisleId` uses the rule; a remembered aisle no longer on the list gives `''`; a rule aisle not on the list gives `''`; a renamed starter aisle is still found through `ruleAisle`; null rules give `''`.
  - **The looser match:** "wives" uses the one remembered for "wife" (their keys differ). An exact key with a choice beats a looser match. "peppers" never uses the choice made for "pepper", nor "glasses" the one for "glass".
  - `suggest`: blank gives nothing; "on" finds "Red onions" and "Onion powder" but not "Lemons" (each typed word starts a word of the name); "red on" finds "Red onions"; "tomatoes" finds "Tomato"; "jalapeno" finds "Jalapeño"; remembered items come first, newest first, then the catalog in file order; a catalog name whose key is remembered isn't repeated; a checked entry isn't `onList`, an unchecked one with the same key is; never more than `limit`.
- [ ] **Step 2: Run to see them fail.** `flutter test test/shopping/suggestions_test.dart`
- [ ] **Step 3: Implement.** `aisleFor` tries, in order: the remembered item with the same key, if its `aisleId` isn't null; the newest remembered item with a non-null `aisleId` and `sameName`, unless `isOwnItem` is true of either name; the rules.
- [ ] **Step 4: Run.** Expected: PASS, also with `--platform chrome`.
- [ ] **Step 5: Commit.** `feat: suggestions and aisle choice for shopping items`

### Task 4: The list screen, grouped by aisle

**Files:**
- Create: `app/lib/shopping/list_providers.dart`, `app/lib/shopping/list_sections.dart`, `app/lib/shopping/shopping_list_screen.dart`
- Modify: `app/lib/router.dart`, `app/lib/data/models.dart`, `app/lib/home/home_sections.dart`, `app/lib/search/search_screen.dart`, `app/test/fake_auth.dart` (`pumpApp` overrides `aisleRulesProvider` with a small inline rule set)
- Test: `app/test/shopping/helpers.dart` (`seedList`, `seedEntry`), `app/test/shopping/list_sections_test.dart`, `app/test/shopping/shopping_list_screen_test.dart`

**Interfaces:**
- Produces:
  - `aisleRulesProvider` (`FutureProvider<AisleRules?>`): loaded once; a failure is logged and gives null.
  - `aislesProvider`, `rememberedItemsProvider`, `entriesProvider`: auto-disposed `StreamProvider.family` by list ID.
  - `List<({Aisle? aisle, List<ShoppingEntry> entries})> sectionsOf(Page page, List<Aisle> aisles, List<ShoppingEntry> entries)`; a null aisle is Other.
  - `ShoppingListScreen({required String pageId})` at `/list/:pageId`; `Page.path`, giving `/list/<id>` for a list and `/note/<id>` otherwise.

- [ ] **Step 1: Write the failing tests.**
  - `sectionsOf`: follows `defaultAisleOrder`; aisles missing from the order come after it, by name; deleted IDs in the order are ignored; empty aisles are left out; Other is last and takes `''` and unknown aisles; checked entries are left out; within an aisle "apples", "Éclairs", "Eggs", "milk" show in that order whatever their positions, and two entries with the same name are ordered by ID so both phones agree.
  - Screen: headings and items show in order, with each item's note under it; an empty list says "Nothing to buy"; an unknown ID says "List not found"; the menu has Rename, Move to folder and Delete (with the "Moved to Trash" Undo, as for a note); with `aisleRulesProvider` giving null the list still shows.
  - Opening a list deletes an entry checked two days ago and keeps one checked an hour ago.
  - A list's card on home, and its search result, open the list screen; a note's still open the note.
- [ ] **Step 2: Run to see them fail.** `flutter test test/shopping/`
- [ ] **Step 3: Implement.** Sort by `nameWords(name).join(' ')`, then ID. The title is in the app bar, changed through `showNameDialog`. It shows a spinner until the page and all three collections have arrived. `deleteOldChecked` runs once, when the screen opens, not awaited.
- [ ] **Step 4: Run.** `flutter analyze && flutter test`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat: shopping list screen`

### Task 5: Adding and editing items

**Files:**
- Create: `app/lib/shopping/add_box.dart`, `app/lib/shopping/entry_sheet.dart`
- Modify: `app/lib/shopping/shopping_list_screen.dart`
- Test: `app/test/shopping/add_box_test.dart`, `app/test/shopping/entry_sheet_test.dart`

**Interfaces:**
- Consumes: `suggest`, `aisleFor`, `ShoppingRepository.addEntry`, `setEntryAisle`, `setEntryNote`, `renameEntry`, `deleteEntry`, `restoreEntry`.
- Produces: `AddBox({required Page page})`, fixed above the list so the Undo bar never covers it; `showEntrySheet(BuildContext, {required Page page, required ShoppingEntry entry})`.

- [ ] **Step 1: Write the failing tests.**
  - Typing shows suggestions, each with its aisle's name, and "On list" where it applies. Tapping one adds it, clears the box and keeps the keyboard up.
  - Enter adds what was typed. Blank does nothing. A new item shows in its alphabetical place in its aisle, and so does a renamed one.
  - Adding something still on the list (same key), typed or tapped, makes no new entry and says `Milk is already on the list`. Something checked off a minute ago is added again as a new entry.
  - "pepper" and "peppers" are both added, under Pantry and Produce; moving one leaves the other's remembered aisle alone.
  - Tapping an item's text opens the sheet, with name, note, aisle (the list's aisles and Other) and Delete. Only changed fields are written. A blank name is not saved.
  - Choosing an aisle moves the item there, in alphabetical place, and is remembered: delete the item, add it again, and it goes there. The same holds for Other when a rule matches.
  - Delete shows `Deleted milk` with Undo, which brings the item back with its note.
- [ ] **Step 2: Run to see them fail.** `flutter test test/shopping/`
- [ ] **Step 3: Implement.** Snackbars with an action need `persist: false`: this Flutter version otherwise keeps them on screen until tapped.
- [ ] **Step 4: Run.** `flutter analyze && flutter test`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat: add and edit shopping items`

### Task 6: Checking off, with Undo

**Files:**
- Create: `app/lib/shopping/undo_history.dart`
- Modify: `app/lib/shopping/shopping_list_screen.dart`
- Test: `app/test/shopping/undo_history_test.dart`, `app/test/shopping/shopping_list_screen_test.dart`

**Interfaces:**
- Produces: `UndoHistory` with `void add(String entryId)` (keeps the last 10) and `ShoppingEntry? latest(List<ShoppingEntry> entries, String uid)`, the newest entry still checked by `uid`, dropping steps that no longer apply; `void remove(String entryId)`.

- [ ] **Step 1: Write the failing tests.**
  - `UndoHistory`: newest first; the 11th check drops the first; a deleted entry, an entry already put back, and one now checked by someone else are skipped.
  - Screen: ticking an item removes it at once and shows `Checked milk` with Undo; Undo puts it back in the same place, and the bar then offers the check before it; the bar goes after 5 seconds; the next check brings it back, still reaching older ones; checking three quickly shows only the newest bar; leaving the screen hides the bar.
- [ ] **Step 2: Run to see them fail.** `flutter test test/shopping/`
- [ ] **Step 3: Implement.** The bar is a `SnackBar` with `persist: false` and a 5-second duration. A new one replaces the old with `removeCurrentSnackBar`, so bars never queue.
- [ ] **Step 4: Run.** `flutter analyze && flutter test`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat: check items off, with Undo`

### Task 7: Making a new list

**Files:**
- Create: `app/lib/shopping/new_list_dialog.dart`
- Modify: `app/lib/home/home_sections.dart`
- Test: `app/test/shopping/new_list_test.dart`

**Interfaces:**
- Consumes: `ShoppingRepository.createList`, `aisleRulesProvider`.
- Produces: `Future<({String name, bool groceryAisles})?> showNewListDialog(BuildContext context)`.

- [ ] **Step 1: Write the failing tests.** The section menu has "New shopping list" under "New note". The dialog asks for a name and offers "Grocery aisles" (chosen at first) or "No aisles"; Create is disabled while the name is blank. Creating puts the list last in that section, counting pages this version can't show, and opens it. Grocery gives the 10 starter aisles in order; none gives none, and items there go to Other. If the rules didn't load, the grocery choice is disabled with "Couldn't load the grocery aisles".
- [ ] **Step 2: Run to see them fail.** `flutter test test/shopping/new_list_test.dart`
- [ ] **Step 3: Implement.** The + button stays "New note" in one tap. The Lists tab in 11b gets its own.
- [ ] **Step 4: Run everything CI runs.** In `app/`: `dart format --output=none --set-exit-if-changed lib test && flutter analyze && flutter test && flutter test --platform chrome && flutter build web --release`. Expected: all PASS.
- [ ] **Step 5: Check the web build by hand.** Serve `build/web` and confirm `assets/assets/aisle_rules.json` is served and parses. The tests can't load assets in Chrome.
- [ ] **Step 6: Commit.** `feat: make a shopping list from a folder's menu`

## Before pushing, and after merging

- Local review rounds as in CLAUDE.md (at most 3), then one push and the PR.
- After the deploy, the owner makes one real grocery list on the phone. It is the first write of a list with its aisles on the live service; the lookup limits were only measured on the emulator.
