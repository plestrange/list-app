# Stores Screens (Stage 4, PR 12) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Filter a shopping list to one store with one tap, tag items with stores, and add, rename, reorder and delete the household's stores.

**Architecture:**
- Filtering is a few pure functions over the streams the list screen already watches. The chosen store is kept on the device, per list.
- The screens sit on PR 12a's `HouseholdRepository`, `storesProvider`, `addEntry(filterStoreId:)` and `changeEntryStores`, all unchanged.
- No change to Firestore rules or data shape.

**Tech Stack:** Dart/Flutter, Riverpod 3, go_router, `shared_preferences`, `fake_cloud_firestore`. No new dependencies.

**Spec:** [Stage 4 design](../specs/2026-12-23-stage-4-shopping-design.md) ("Stores and the filter", "Store data"), [main design](../specs/2026-12-18-list-app-design.md) (Goal 3), [data model](../../data-model.md).

## Decisions

Owner, 2026-12-25:
- **PR 12 is split.** This PR is stores. PR 12b is managing a list's aisles, a separate aisle order per store, and "items in Other". Until then every store follows the list's aisle order.
- **Adding something the filter is hiding** (milk is tagged Safeway, you're filtered to Costco) tags the existing item with the store too. The bar says "milk was already on the list, now also for Costco". If the item is already showing, untagged ones included, nothing changes and today's message stays.
- **A store gets a chip once any item on the list has been tagged with it,** remembered items included, so the row doesn't change from week to week.
- **Renaming an item carries its tags** to what's remembered under the new name. The old name's memory is untouched.

My calls, for the owner to check:
- The chips sit above the add box, so they stay visible while typing. The box then reads "Add an item for Costco".
- Under All, an item's stores show in small text after its note. When filtered they don't.
- **+ Store** lists the other stores and ends with **New store…**, which makes one and filters to it.
- Stores are managed on their own screen, opened from the list's menu.
- Making a store whose name already exists, ignoring case, uses the existing one.
- Without a household there are no chips, and the Stores screen explains why.

## Global Constraints

- A tag naming a store that no longer exists is ignored, never removed. An item with no other tags counts as any store.
- An item shows under a store when it's tagged with it or counts as any store.
- Never write a whole `storeIds` list to an existing item: use `changeEntryStores` or `rememberItem`.
- Writes are never awaited. Filtering, adding and checking off are each one or two taps.
- The stored filter changes only when the person picks a chip or a store. A missing store is treated as All, without erasing the choice.
- Lists work with no household, no stores, or a failed stores stream. Nothing may depend on `memberUids`: a refused join isn't retried until restart.
- `itemKey` is frozen.
- Bars go through `showListBar`, except the two older ones in Task 2.
- Widget tests also run with `--platform chrome`. Run that suite whole (about 1:30), never two shards at once.

## Review Focus

1. **The store you're filtered to is deleted, perhaps on the other phone:** the list shows All, nothing disappears, and new items get no tag. Undoing the delete brings the filter back. (Task 5)
2. **The list opens before the saved filter or the stores have loaded:** nothing can be added until they have, so no item misses its tag. (Task 5)
3. **"costco " is typed when Costco exists:** no second Costco. (Task 3)
4. **Your partner tags an item while you have it open:** both tags stay. (Task 7)
5. **The last Costco item is checked off while filtered to Costco:** the chip and the filter stay, and Undo brings the item back. (Task 5)

---

### Task 1: The household ID, checked and waited for

**Files:**
- Modify: `app/lib/data/membership.dart`, `app/lib/data/household_repository.dart` (`storesProvider`)
- Test: `app/test/data/household_repository_test.dart`, `app/test/members_gate_test.dart`
- Commit with it: this plan and the doc edits already made to both designs, the roadmap, `docs/data-model.md` and `docs/data-model.html`

**Interfaces:**
- Produces: `storesProvider`, same type, now loading until the household is known.

```dart
// membership.dart; watchHouseholdId maps its snapshots into this.
@visibleForTesting
Stream<String?> householdIdsFrom(
  Stream<({bool exists, bool fromCache, Object? householdId})> snaps);
```

- [ ] **Step 1: Write the failing tests.**
  - In `an unusable householdId means no household`, add `' home'`, `'home '` and `'home\n'` to the bad values. A typo would otherwise quietly put you in a household of your own.
  - `a members document missing from the offline cache only says nothing`: `(exists: false, fromCache: true, householdId: null)`, then `(exists: true, fromCache: true, householdId: 'home')`, emits exactly `['home']`. With `fromCache: false` first, it emits `[null, 'home']`.
  - `storesProvider is loading until the household is known`: override `householdIdProvider` with a `StreamController`'s stream. `isLoading` is true and `hasValue` false; after adding null, the value is `[]`.
  - `storesProvider has no stores when the household can't be read`: the overriding stream gives an error; the value is `[]`.
  - In `members_gate_test.dart`, `a corrected householdId is joined without a restart`: start with `'hoem'`, update to `'home'` and settle. Both households have `memberUids: ['u1']`.
- [ ] **Step 2: Run to see them fail.** In `app/`: `flutter test test/data/household_repository_test.dart test/members_gate_test.dart`. Expected: compile error on `householdIdsFrom`. The corrected-ID test covers existing behaviour and should pass once it compiles.
- [ ] **Step 3: Implement.** An ID is usable only if `id == id.trim()`, besides today's checks. While `householdIdProvider` has neither a value nor an error, `storesProvider` returns a stream that never emits and never closes.
- [ ] **Step 4: Run.** The same command. Expected: PASS.
- [ ] **Step 5: Commit.** `fix: refuse a householdId with stray spaces; stores wait for the household`

### Task 2: Fixes carried over from PR 11

**Files:**
- Modify: `app/lib/shopping/list_sections.dart`, `app/lib/shopping/suggestions.dart`, `app/lib/shopping/entry_sheet.dart`, `app/lib/folders/trash_undo.dart`, `app/lib/home/home_sections.dart` ("Folder deleted")
- Test: `app/test/shopping/list_sections_test.dart`, `app/test/shopping/suggestions_test.dart`, `app/test/shopping/entry_sheet_test.dart`, `app/test/trash_test.dart`, `app/test/folders/home_test.dart`

**Interfaces:**
- Produces, in `list_sections.dart`:

```dart
/// [aisles] in [order]; any missing from it after those, by name.
List<Aisle> orderedAisles(List<String> order, List<Aisle> aisles);
List<ListSection> sectionsOf(Page page, List<Aisle> aisles, List<ShoppingEntry> entries, {String? storeId});
```

  - `sectionsOf` orders by `page.aisleOrderFor(storeId)`. It doesn't filter.
  - `showEntrySheet` and `EntrySheet` gain `required List<String> aisleOrder`. The list screen passes `page.defaultAisleOrder` until Task 5.

- [ ] **Step 1: Write the failing tests.**
  - `sectionsOf uses the store's own aisle order, else the list's`: with order `['a', 'b']` and `storeAisleOrders: {'s1': ['b', 'a']}`, `s1` gives b then a; `s2` and null give a then b.
  - `the aisle picker follows the list's aisle order`: `seedList` with aisles in the order Pantry, Dairy & eggs, Produce. The opened dropdown shows them in that order from the top, then Other.
  - Replace `a remembered aisle that is gone means Other` with `a remembered aisle that is gone: the rules decide`: `aisle('onions', [_item('onions', 'gone')])` is `'a1'`, and `aisle('screws', [_item('screws', 'gone')])` is `''`. `choosing Other is remembered too` must pass unchanged.
  - `the Moved to Trash bar goes by itself`, in `trash_test.dart`, and `the Folder deleted bar goes by itself`, in `home_test.dart`: gone after `pump(const Duration(seconds: 6))` and settling.
- [ ] **Step 2: Run to see them fail.** `flutter test test/shopping test/trash_test.dart test/folders/home_test.dart`. Expected: compile error; without the new parameters, the picker order, the rules fallback and both bars fail.
- [ ] **Step 3: Implement.** Both bars get `persist: false` and `duration: barTime`.
- [ ] **Step 4: Run.** The same command. Expected: PASS.
- [ ] **Step 5: Commit.** `fix: aisle picker order, deleted aisles fall back to the rules, Undo bars that go away`

### Task 3: The Stores screen

**Files:**
- Create: `app/lib/stores/stores_screen.dart`, `app/lib/stores/new_store.dart`, `app/test/stores/stores_screen_test.dart`
- Modify: `app/lib/router.dart` (`/stores`), `app/lib/shopping/shopping_list_screen.dart` (menu item **Stores**, after Rename), `app/lib/data/positions.dart`, `app/lib/folders/folder_list.dart`, `app/test/shopping/helpers.dart`

**Interfaces:**
- Consumes: `HouseholdRepository`, `storesProvider`, `householdIdProvider`, `showNameDialog`, `showListBar`.
- Produces:

```dart
// positions.dart: folder_list.dart's private _move, made public and moved here as it is.
// A null position means there is no room: respace the whole group.
({List<T> order, double? position}) moveItem<T>(List<T> ordered, double Function(T) positionOf, int from, int to);

// new_store.dart
Store? storeNamed(List<Store> stores, String name);  // trimmed, ignoring case
/// Asks for a name and makes the store, or finds the one already called that.
/// Null when cancelled.
Future<({String id, bool existed})?> showNewStoreDialog(BuildContext context, WidgetRef ref);

// test/shopping/helpers.dart
Future<void> seedStore(FakeFirebaseFirestore db, String id, String name, double position);  // household 'home'
```

  `moveItem` takes `to` before the item is removed, but `onReorderItem` gives it after: convert as `reorder_folders_dialog.dart` does.

- [ ] **Step 1: Write the failing tests.** Seed Costco (`s1`, 1024) and Safeway (`s2`, 2048).
  - `the list's menu opens the stores, in order`: Costco above Safeway.
  - `adds a store at the end`: "Add a store", type ` Target `, Create. The document has `name: 'Target'`, `position: 3072`, and it shows last.
  - `a name already there adds nothing` (Review Focus 3): `costco ` leaves two stores and shows "Costco is already there".
  - `renames a store`: tap Safeway, save `Vons`; same ID. Renaming it to `COSTCO` changes nothing and shows "Costco is already there"; renaming Costco to `COSTCO` is allowed.
  - `deletes a store, with Undo`: tooltip "Delete Costco", bar "Deleted Costco"; Undo brings `s1` back in first place.
  - `dragging a store changes its position only`: drag Safeway's handle above Costco; `s2`'s position is less than 1024 and `s1` is unchanged.
  - `no stores yet`: "No stores yet" and the Add a store button show.
  - `without a household it says so`: with `{'name': 'Test'}` as the members document, "Stores need a household, set up in the Firebase console" shows, and no Add a store button.
- [ ] **Step 2: Run to see them fail.** `flutter test test/stores`. Expected: compile error.
- [ ] **Step 3: Implement.** Rows as in `reorder_folders_dialog.dart` (`ReorderableListView`, `onReorderItem`, a drag handle), full screen; tapping a row renames. Delete needs no confirmation, since Undo restores everything. A new store's position is `positionAfter` the last one. The screen shows a spinner while `householdIdProvider` or `storesProvider` is loading, and "Couldn't load your stores" on an error.
- [ ] **Step 4: Run.** `flutter test test/stores test/folders test/home test/data/positions_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat: add, rename, reorder and delete stores`

### Task 4: Filter logic and the remembered filter

**Files:**
- Create: `app/lib/shopping/store_filter.dart`, `app/test/shopping/store_filter_test.dart`
- Modify: `app/test/fake_auth.dart` (`pumpApp` gains `FilterStore? filter`, default a fresh `MemoryFilterStore`, overriding `filterStoreProvider`)

**Interfaces:**
- Produces:

```dart
/// The [tags] whose stores exist, in the stores' order.
List<Store> taggedStores(List<String> tags, List<Store> stores);
/// Whether an item with [tags] shows when filtered to [storeId]; null = All.
bool showsAt(String? storeId, List<String> tags, List<Store> stores);
/// The stores to give chips: tagged on any entry or remembered item, in the stores' order.
List<Store> storesUsed(List<Store> stores, List<ShoppingEntry> entries, List<RememberedItem> remembered);

abstract class FilterStore {
  Future<String?> read(String listId);
  Future<void> write(String listId, String? storeId);  // null = All, removes the key
}
class MemoryFilterStore implements FilterStore { MemoryFilterStore([Map<String, String> initial]); }
class PrefsFilterStore implements FilterStore { PrefsFilterStore(String uid, [SharedPreferencesAsync? prefs]); }
final filterStoreProvider;   // Provider<FilterStore>, for the signed-in person
/// The store ID picked on a list, as stored: its store may be gone. Null = All.
final storeFilterProvider;   // AsyncNotifierProvider.autoDispose.family<StoreFilter, String?, String>
// StoreFilter: void pick(String? storeId): changes at once, then stores without being awaited.
```

- [ ] **Step 1: Write the failing tests.** Stores s1 and s2.
  - `showsAt`, as a table:

| Filter | Tags | Shows |
|---|---|---|
| null | `['s2']` | yes |
| `s1` | `[]` | yes |
| `s1` | `['s1', 's2']` | yes |
| `s1` | `['s2']` | no |
| `s1` | `['gone']` | yes |
| `s1` | `['gone', 's2']` | no |

  - `storesUsed counts checked entries and remembered items, and keeps the stores' order`: a checked entry tagged `s2` and a remembered item tagged `['gone', 's1']` give s1, s2. No tags give none.
  - `each list remembers its own store, per person`: with `PrefsFilterStore`, using the in-memory prefs setup from `collapsed_sections_test.dart`. Writing `s1` for `a` leaves `b` null; another uid reads null; writing null clears it. The key is `list.store.<uid>.<listId>`.
  - `pick changes the filter at once and stores it`.
  - `a filter that can't be read means All`: a store whose `read` throws gives `AsyncData(null)`.
- [ ] **Step 2: Run to see them fail.** `flutter test test/shopping/store_filter_test.dart`. Expected: compile error.
- [ ] **Step 3: Implement.** Follow `collapsed_sections.dart` for the stores and the provider. A failed read or write is only logged.
- [ ] **Step 4: Run.** The same command. Expected: PASS.
- [ ] **Step 5: Commit.** `feat: store filter logic, remembered per list on the device`

### Task 5: The filter chips on the list

**Files:**
- Create: `app/lib/shopping/store_chips.dart`, `app/test/shopping/store_chips_test.dart`
- Modify: `app/lib/shopping/shopping_list_screen.dart`, `app/test/shopping/helpers.dart`

**Interfaces:**
- Consumes: Tasks 2 to 4.
- Produces:

```dart
class StoreChips extends ConsumerWidget {
  const StoreChips({super.key, required this.listId, required this.selected});
  final String listId;
  final Store? selected;  // null = All
}
// helpers.dart: seedEntry gains List<String>? storeIds (null leaves the field out), and
Future<void> seedRemembered(FakeFirebaseFirestore db, String name,
    {String listId = 'groceries', String? aisleId, List<String>? storeIds});  // ID is itemKey(name)
```

  - The list screen works out `Store? store`: the picked store if it still exists, else null. It passes `store` to the chips, `store?.id` to `sectionsOf`, and `page.aisleOrderFor(store?.id)` to the entry sheet.

- [ ] **Step 1: Write the failing tests.** Seed Costco (s1), Safeway (s2), Target (s3); entries milk `[s1]`, bread `[s2]`, eggs untagged.
  - `one tap filters: tagged and untagged items`: tapping Costco shows milk and eggs, not bread. Tapping All shows all three.
  - `chips are All, the stores used here, then + Store`: Target has no chip. With a remembered item tagged s3 it has one.
  - `+ Store filters to another store and gives it a chip`: choose Target from the sheet; its chip is selected, and only eggs shows.
  - `+ Store can make a new store and filter to it`: "New store…", `Aldi`; the Aldi chip is selected.
  - `the filter is still set when the list is reopened`: pick Costco, go back, open again. Another list still shows All.
  - `under All, items show their stores after the note`: milk with note `2%` and tags `['s1', 's2', 'gone']` reads `2% · Costco, Safeway`. Filtered to Costco it reads `2%`.
  - `nothing to buy at the chosen store says which`: with only bread on the list, Costco shows "Nothing to buy at Costco".
  - `deleting the chosen store shows everything; Undo brings the filter back` (Review Focus 1): delete `s1`'s document; All is selected and all three items show. Set it again; Costco is selected.
  - `the list waits for the saved filter and its store` (Review Focus 2): with a filter saved and `storesProvider` overridden by a stream that hasn't emitted, there's a spinner and no add box; once it emits, both appear. With no filter saved, the list shows without waiting for the stores.
  - `if the stores can't load, the list still opens`: `storesProvider` gives an error; all items show, filter saved or not.
  - `checking off the last item keeps the chip and the filter` (Review Focus 5): only milk is on the list; check it off under Costco. Costco is still selected, and Undo brings milk back.
  - `without a household there are no chips`.
- [ ] **Step 2: Run to see them fail.** `flutter test test/shopping/store_chips_test.dart`. Expected: compile error.
- [ ] **Step 3: Implement.**
  - One horizontally scrolling row of `ChoiceChip`s, above `AddBox`. The selected store always has a chip, used here or not. **+ Store** is an `ActionChip` opening a bottom sheet.
  - Wait for `storeFilterProvider`, and for `storesProvider` only when a filter is saved and the stores haven't errored: with no stores cached and a poor signal, their first answer can take seconds.
- [ ] **Step 4: Run.** `flutter test test/shopping`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat: filter a shopping list to one store`

### Task 6: Adding while filtered

**Files:**
- Modify: `app/lib/shopping/suggestions.dart`, `app/lib/shopping/add_box.dart`, `app/lib/shopping/shopping_list_screen.dart`
- Test: `app/test/shopping/suggestions_test.dart`, `app/test/shopping/add_box_test.dart`

**Interfaces:**
- Consumes: `showsAt`, `taggedStores`, `addEntry(storeIds:, filterStoreId:)`, `changeEntryStores`.
- Produces:

```dart
/// The tags to give [name] when it's added: the exact item's own, even if empty,
/// else those of the newest item [aisleFor] would also match. Deleted stores' IDs included.
List<String> storeIdsFor(String name, List<RememberedItem> remembered);
// Suggestion gains `final List<String> storeIds;`   AddBox gains `final Store? store;` (null = All)
```

- [ ] **Step 1: Write the failing tests.**

  `storeIdsFor`:
  - `the exact item's tags`: `Milk` finds `milk` with `['s1', 'gone']` and gives both.
  - `a plural the key misses still finds the tags`: `wives` finds `wife`'s. `an exact item without tags means any store`: with both remembered, untagged `wives` gives `[]`.
  - `pepper and peppers keep their own tags`.

  Add box, with the stores from Task 5:
  - `adding while filtered tags the item, and it's remembered`: under Costco add `yogurt`; the entry and the remembered item have `['s1']`.
  - `a remembered item keeps its tags and gains the store`: remembered `yogurt` `['s2']`, added under Costco; the entry has `['s2', 's1']`.
  - `under All, a remembered item gets its tags back`: the entry has `['s2']`.
  - `an item hidden by the filter gains the store instead of a second entry`: bread is `['s2']`; under Costco add `Bread`. There's one entry, tagged `['s2', 's1']`, now showing, and the bar says "bread was already on the list, now also for Costco".
  - `an item already showing is left alone`: under Costco add `eggs`, untagged. Nothing is written, and the bar says "eggs is already on the list".
  - `with the same item on the list twice, one of them showing, nothing changes`: entries `bread` `['s2']` and `Bread` `['s1']`; add `bread` under Costco.
  - `suggestions show their stores`: under All, `yogurt` reads `Dairy & eggs · Safeway`.
  - `the box says which store it adds for`: hint "Add an item for Costco"; under All, "Add an item".
- [ ] **Step 2: Run to see them fail.** `flutter test test/shopping/suggestions_test.dart test/shopping/add_box_test.dart`. Expected: compile error.
- [ ] **Step 3: Implement.** Look through every unchecked entry with the key before deciding: if any shows, it's "already on the list"; otherwise tag the first.
- [ ] **Step 4: Run.** `flutter test test/shopping`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat: items added while filtered are tagged with the store`

### Task 7: Store tags on an item

**Files:**
- Modify: `app/lib/shopping/entry_sheet.dart`
- Test: `app/test/shopping/entry_sheet_test.dart`

**Interfaces:**
- Consumes: `storesProvider`, `taggedStores`, `changeEntryStores`, `rememberItem`, `ShoppingEntry.edited(storeIds:)`.

- [ ] **Step 1: Write the failing tests.** Stores s1 and s2; milk is tagged `['s1', 'gone']`.
  - `tapping stores tags and untags, and is remembered`: tap Safeway on and Costco off, then Done. The entry has `['gone', 's2']`. The remembered item, seeded with `['s1']`, has `['s2']` and keeps its `aisleId`.
  - `a tag the other phone added meanwhile stays` (Review Focus 4): with the sheet open, add `s3` to the entry in the database, tap Safeway on, then Done: `s1`, `gone`, `s3` and `s2` are all there.
  - `on and off again writes nothing`.
  - `renaming remembers the tags under the new name`: rename to `oat milk`. Its remembered item has `['s1', 'gone']`, and milk's is unchanged. If `oat milk` already had `['s2']`, it has all three.
  - `renamed and untagged at once: the new name learns what's left`: rename and tap Costco off; `oat milk` has `['gone']`.
  - `a new spelling of the same item remembers only what changed`: rename `milk` to `Milk` with no taps; the remembered `storeIds` are unchanged.
  - `tags are saved when the app goes to the background, and remembered on close`.
  - `Delete then Undo keeps the tags shown in the sheet`: tap Safeway on, Delete, Undo; the entry has all three.
  - `with no store chosen it says Any store`, also when the only tag is `gone`.
  - `with no stores there is no stores section`.
- [ ] **Step 2: Run to see them fail.** `flutter test test/shopping/entry_sheet_test.dart`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement.**
  - A "Stores" section of `FilterChip`s under the aisle, one per household store.
  - Save tags as the sheet saves the aisle: `_save` writes the difference since the last save with `remember: false`; `_remember` compares with the entry as it was opened.
  - When `itemKey` has changed, `_remember` adds all of the entry's tags to the new name, plus any removals made here. Otherwise it passes only what was added and removed.
- [ ] **Step 4: Run everything.** `flutter test && flutter test --platform chrome && flutter analyze`. Expected: PASS, no issues.
- [ ] **Step 5: Look at it.** Save screenshots to the git-ignored `tmp/`, at phone width and wide, light and dark: the list under All, filtered with the keyboard up, the item sheet, the Stores screen.
- [ ] **Step 6: Commit.** `feat: choose an item's stores`

---

## Before merging

- **Owner, in the Firebase console:** your `members` document's `householdId` must have no spaces around it. The app now ignores one that does, and stores won't show.
- Run the local review loop, then push once and open the PR.

## After deploying

On the phone, on your real grocery list: add your stores, tag a few items, filter with one tap, add something while filtered, check it off and undo it. Close the app and reopen the list: the filter is still set.

## Left for PR 12b

- Add, rename, reorder and delete a list's aisles.
- A store's own aisle order. `sectionsOf` and the item sheet already use it once it exists.
- "Items in Other". What this view is for, now that the list has an Other section, is a question for the owner.
