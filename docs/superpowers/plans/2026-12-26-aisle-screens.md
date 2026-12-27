# Aisle Screens (Stage 4, PR 12b) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add, rename, delete and reorder a list's aisles, give a store its own aisle order, and make a new aisle while choosing an item's aisle.

**Architecture:**
- One Aisles screen per list, with the list's store chips at the top. Dragging writes the list's order under All, or that store's order under its chip.
- New writes go in `ShoppingRepository`. `sectionsOf` and the item sheet already read each store's order.
- No change to Firestore rules or data shape. Task 2 adds rules tests for two writes the app hasn't made before.

**Tech Stack:** Dart/Flutter, Riverpod 3, go_router, `fake_cloud_firestore`. No new dependencies.

**Spec:** [Stage 4 design](../specs/2026-12-23-stage-4-shopping-design.md) ("Aisle screens", "Store data", "Rule aisles on a list"), [data model](../../data-model.md).

## Decisions

Owner, 2026-12-25 and 2026-12-26:
- **No "items in Other" view.** The list's Other section is enough: tap an item there and pick its aisle once.
- **Store orders are arranged on the Aisles screen,** under store chips. It opens on the store the list is filtered to, and a line of text says whose order is showing.
- **The item sheet's aisle picker ends with "New aisle…",** which makes the aisle and picks it for the item. The new aisle goes last until dragged.

My calls, for the owner to check:
- Choosing a chip on the Aisles screen doesn't change the list's filter.
- "Use the list's order" puts a store back to following the list, with Undo.
- Adding, renaming and deleting always act on the whole list, whichever chip is selected.
- Deleting an aisle needs no confirmation. The bar says how many items are now in Other, and Undo puts them back.
- An aisle you add with a starter aisle's name ("Frozen") gets that aisle's built-in rules, unless another aisle on the list has them. Without this, deleting Frozen and adding it again would leave its items going to Other.
- "Other" can't be used as an aisle name.
- One leftover from PR 12 is fixed here: a phone that never loaded the stores and has no signal can no longer make a duplicate store (Task 1). The price is that making a household's first store needs a signal.

## Global Constraints

- Items keep the ID of a deleted aisle, and so do the orders. Both are ignored, never cleaned up, so Undo restores everything.
- Aisle orders are written whole. Two people rearranging the same order at once: the last one wins (accepted in the data model).
- A store's order is written only when someone drags under that store's chip or taps Undo on its reset.
- Repository writes are never awaited.
- Lists and the Aisles screen work with no household, no stores, or a failed stores stream.
- Names match ignoring case and surrounding spaces.
- Bars go through `showListBar`.
- Widget tests also run with `--platform chrome`. Run that suite whole (about 1:30), never two shards at once.

## Review Focus

1. **The Aisles screen opens before the saved filter or its store has loaded:** nothing can be dragged until they have, so the wrong order is never changed. (Task 4)
2. **"New aisle…" is cancelled on an item whose aisle was deleted:** nothing is written, and Other isn't remembered as a choice. (Task 5)
3. **An aisle is deleted, the others are dragged, then Undo:** the aisle comes back in its old place, with its items. (Task 3)
4. **The store whose order is showing is deleted on the other phone:** the screen changes to All and says so, and the next drag changes the list's order. (Task 4)
5. **"frozen " or "other" is typed as a new aisle:** no second Frozen, and no aisle called Other. (Task 3)

---

### Task 1: No duplicate store without a signal

**Files:**
- Modify: `app/lib/data/household_repository.dart`, `app/lib/stores/new_store.dart`
- Test: `app/test/data/household_repository_test.dart`, `app/test/stores/stores_screen_test.dart`
- Commit with it: this plan and the doc edits already made (Stage 4 design, main design, roadmap, `docs/data-model.md`, `docs/data-model.html`)

**Interfaces:**
- Produces: `Future<List<Store>> HouseholdRepository.fetchStores(String hid)`: in `watchStores`' order, from the server only (`Source.server`). Throws when offline.

- [ ] **Step 1: Write the failing tests.**
  - `fetchStores gives the stores in order`.
  - In `stores_screen_test.dart`, override `storesProvider` with `Stream.value(const [])` (an empty offline cache) while the database has Costco:
    - `with none cached, a store the server has is found`: add `costco`. There are still two stores.
    - `with none cached and no signal, no store is made`: override `householdRepositoryProvider` with a subclass whose `fetchStores` throws `FirebaseException(plugin: 'cloud_firestore', code: 'unavailable')`. Add `Target`. There are still two stores, and the bar says "Couldn't check your stores. Try again when you're online".
- [ ] **Step 2: Run to see them fail.** In `app/`: `flutter test test/data/household_repository_test.dart test/stores`. Expected: compile error on `fetchStores`.
- [ ] **Step 3: Implement.** In `showNewStoreDialog`, after the name is given: if the cached stores are empty, use `fetchStores(hid)` with a 5-second timeout for both the name check and the position. On `FirebaseException` or `TimeoutException`, show the bar and return null.
- [ ] **Step 4: Run.** The same command, plus `test/shopping/store_chips_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit.** `fix: a first store is checked with the server, so none is made twice`

### Task 2: Aisle writes

**Files:**
- Modify: `app/lib/data/shopping_repository.dart`, `app/lib/data/shopping_models.dart`
- Test: `app/test/data/shopping_repository_test.dart`, `rules-tests/shopping.test.ts`, `rules-tests/pages.test.ts`

**Interfaces:**
- Produces:

```dart
// Aisle gains `final DateTime? createdAt;` (optional in the constructor; null while pending)
String createAisle(String listId, String name, {String? ruleAisle});  // returns its ID
void renameAisle(String listId, String aisleId, String name);
void deleteAisle(String listId, String aisleId);    // the aisle's document only
void restoreAisle(String listId, Aisle aisle);      // same ID, name, ruleAisle and createdAt
void setAisleOrder(String listId, List<String> aisleIds);     // defaultAisleOrder
void clearStoreAisleOrder(String listId, String storeId);     // follow the list's again
```

- [ ] **Step 1: Write the failing app tests.** Use a list with aisles `a1` and `a2`, and `storeAisleOrders: {'s1': ['a2', 'a1'], 's2': ['a1', 'a2']}`.
  - `createAisle adds the aisle, last in the list's order`: name ` Lumber ` is stored as `Lumber`, without a `ruleAisle` key. `defaultAisleOrder` is `['a1', 'a2', <id>]`, and `storeAisleOrders` is unchanged. With `ruleAisle: 'frozen'`, that is stored.
  - `a blank aisle name throws ArgumentError and writes nothing`, for create and rename.
  - `renameAisle keeps the rule aisle`.
  - `deleteAisle then restoreAisle gives back the same aisle`: entries, both kinds of order and `createdAt` are as before.
  - `setAisleOrder changes only the list's order`.
  - `clearStoreAisleOrder removes that store's order only`: `storeAisleOrders` is `{'s2': ['a1', 'a2']}`.
- [ ] **Step 2: Run to see them fail.** `flutter test test/data/shopping_repository_test.dart`. Expected: compile error.
- [ ] **Step 3: Implement.** `createAisle` is one batch: set the aisle, and update the page's `defaultAisleOrder` with `arrayUnion([id])`. `clearStoreAisleOrder` updates `storeAisleOrders.<storeId>` with `FieldValue.delete()`. Every page and aisle write sets `updatedAt`.
- [ ] **Step 4: Run.** The same command. Expected: PASS.
- [ ] **Step 5: Add the rules tests.** These should pass at once, since the rules don't change. If one fails, stop and tell the owner: a rules change needs its own PR.
  - `shopping.test.ts`, `an aisle is added to a list and to its order in one batch`: alice's batch succeeds and bob's is refused.
  - `pages.test.ts`, `a store's aisle order can be removed, leaving the others`: `updateDoc(ref, {'storeAisleOrders.s1': deleteField(), updatedAt})` succeeds, leaving `{s2: ['a1']}`.
- [ ] **Step 6: Run them.** In `rules-tests/`: `npx firebase emulators:exec --only firestore --project demo-lists "npm test"`. Expected: PASS.
- [ ] **Step 7: Commit.** `feat: add, rename, delete and order a list's aisles`

### Task 3: The Aisles screen

**Files:**
- Create: `app/lib/shopping/aisles_screen.dart`, `app/lib/shopping/new_aisle.dart`, `app/test/shopping/aisles_screen_test.dart`, `app/test/shopping/new_aisle_test.dart`
- Modify: `app/lib/shopping/list_sections.dart` (`reorderAisles`), `app/lib/router.dart` (`/list/:pageId/aisles`), `app/lib/shopping/shopping_list_screen.dart` (menu item **Aisles**, between Rename and Stores)
- Test: `app/test/shopping/list_sections_test.dart`

**Interfaces:**
- Consumes: Task 2, `orderedAisles`, `showNameDialog`, `showListBar`, `aisleRulesProvider`.
- Produces:

```dart
// list_sections.dart
/// The order to store after moving the aisle at [from] to [to] (its index after the
/// removal, as onReorderItem gives it) in [shown]. IDs in [order] that aren't shown
/// keep their index: a deleted aisle may come back with Undo.
List<String> reorderAisles(List<String> order, List<Aisle> shown, int from, int to);

// new_aisle.dart
Aisle? aisleNamed(List<Aisle> aisles, String name);
bool isOtherName(String name);  // "other", trimmed, any case
/// The starter aisle called [name], unless one of [aisles] already has its key.
String? ruleAisleFor(String name, List<Aisle> aisles, AisleRules? rules);
/// Asks for a name and makes the aisle, or finds the one already called that. The ID is
/// '' for Other. Null when cancelled, or when the aisles aren't loaded.
Future<({String id, bool existed})?> showNewAisleDialog(BuildContext context, WidgetRef ref, String listId);

// aisles_screen.dart
class AislesScreen extends ConsumerStatefulWidget { const AislesScreen({super.key, required this.pageId}); }
```

- [ ] **Step 1: Write the failing unit tests.**
  - `reorderAisles`, as a table. "Shown" is in display order:

| Order | Shown | Move | Result |
|---|---|---|---|
| `a b c` | `a b c` | 2 → 0 | `c a b` |
| `a gone b c` | `a b c` | 2 → 0 | `c gone a b` |
| `a` | `a x` (x missing from the order) | 1 → 0 | `x a` |
| empty | `a b` | 0 → 1 | `b a` |
| `a a b` | `a b` | 1 → 0 | `b a` |

  - `ruleAisleFor`, with `testRules`: `pantry ` gives `pantry`; `Lumber` gives null; `Produce` gives null when an aisle named Veg has `ruleAisle: 'produce'`; null rules give null.
- [ ] **Step 2: Write the failing screen tests.** Use `seedList` (Produce, Dairy & eggs, Pantry), with no stores.
  - `the list's menu opens the aisles, in order`.
  - `aisles with nothing to buy show too`, and there is no row for Other.
  - `adds an aisle at the end`: tap "Add an aisle", type `Lumber`, tap Create. It shows last.
  - `a name already there adds nothing` (Review Focus 5): `pantry ` shows "Pantry is already there"; `other` shows "Other is already there". There are still three aisles.
  - `a starter aisle added again gets its rules back`: delete Pantry, add `Pantry`, then add `rice` on the list. Rice is under Pantry.
  - `renames an aisle`: tap Produce, save `Veg`; the ID and `ruleAisle` are the same. Renaming it to `PANTRY` or `Other` changes nothing and shows the "already there" bar. `PRODUCE` is allowed.
  - `deleting says how many items are now in Other`: with unchecked milk and eggs and checked butter in Dairy & eggs, the bar says "Deleted Dairy & eggs. 2 items are now in Other". With one item: "1 item is now in Other". With none: "Deleted Pantry".
  - `Undo after dragging brings the aisle back in its place` (Review Focus 3): delete Dairy & eggs, drag Pantry above Produce, tap Undo. The order is Pantry, Dairy & eggs, Produce, and milk is under Dairy & eggs.
  - `dragging changes the list's order, and the list follows`: drag Pantry to the top. `defaultAisleOrder` is `['pantry', 'produce', 'dairy']`, and the list shows Pantry's items first.
  - `a list with no aisles says so`: "No aisles yet", with the Add button.
  - `a list that is gone says List not found`.
- [ ] **Step 3: Run to see them fail.** `flutter test test/shopping/list_sections_test.dart test/shopping/new_aisle_test.dart test/shopping/aisles_screen_test.dart`. Expected: compile error.
- [ ] **Step 4: Implement.** Follow `stores_screen.dart` for the rows, tooltips ("Delete Pantry", "Reorder"), button and messages. Show a spinner until the page, aisles, entries and rules have loaded, and "Couldn't load the aisles" on an aisles or entries error. Under All, dragging calls `setAisleOrder`.
- [ ] **Step 5: Run.** `flutter test test/shopping test/stores`. Expected: PASS.
- [ ] **Step 6: Commit.** `feat: manage a list's aisles`

### Task 4: A store's own order

**Files:**
- Modify: `app/lib/shopping/store_filter.dart`, `app/lib/shopping/store_chips.dart`, `app/lib/shopping/shopping_list_screen.dart`, `app/lib/shopping/aisles_screen.dart`
- Test: `app/test/shopping/store_filter_test.dart`, `app/test/shopping/aisles_screen_test.dart`

**Interfaces:**
- Consumes: `setStoreAisleOrder`, `clearStoreAisleOrder`, `reorderAisles`, `Page.aisleOrderFor`, `Page.storeAisleOrders`.
- Produces:

```dart
// store_filter.dart: the list screen's own logic, moved here for both screens.
/// The store [picked] names, null for All or one that's gone. Not ready while the pick
/// is loading, or while a store is picked and the stores have neither a value nor an error.
({bool ready, Store? store}) pickedStore(AsyncValue<String?> picked, AsyncValue<List<Store>> stores);

// StoreChips gains `required void Function(String? storeId) onPick`, and no longer
// writes the filter itself. The list screen passes storeFilterProvider's pick.
```

- [ ] **Step 1: Write the failing tests.**

  `pickedStore`, as a table (the stores are s1 and s2):

| Picked | Stores | Ready | Store |
|---|---|---|---|
| loading | loaded | no | null |
| null | loading | yes | null |
| `s1` | loading | no | null |
| `s1` | error | yes | null |
| `s1` | loaded | yes | s1 |
| `gone` | loaded | yes | null |

  Aisles screen, with Costco (s1), Safeway (s2) and an entry tagged with each:
  - `it opens on the store the list is filtered to`: filter to Costco, open Aisles. Costco is selected.
  - `the first drag gives the store its own order`: under Costco it says "Same as the list's order. Drag to change it for Costco only". Drag Pantry to the top. `storeAisleOrders` is `{'s1': ['pantry', 'produce', 'dairy']}`, `defaultAisleOrder` is unchanged, and it says "Costco's own order". Safeway still shows Produce first.
  - `the list shows the store's order when filtered to it`, and the list's own order under All.
  - `changing the list's order leaves a store's own order alone, and moves the stores that follow it`.
  - `Use the list's order, with Undo`: the button shows only when the store has its own order. Tapping it removes `s1` from `storeAisleOrders`, and the bar says "Costco now uses the list's order". Undo restores the same order.
  - `a new aisle comes last in a store's own order`.
  - `choosing a chip here leaves the list's filter alone`: open from Costco, choose Safeway, go back. The list is still filtered to Costco.
  - `it waits for the saved filter and its store` (Review Focus 1): with `s1` saved and `storesProvider` not yet emitting, there is a spinner and no Reorder handle.
  - `the store showing is deleted: it goes to All` (Review Focus 4): delete `s1`'s document. All is selected and the text says "The list's order, for All and stores without their own". A drag changes `defaultAisleOrder` only.
  - `without a household there are no chips and no text about stores`, and dragging still works.
- [ ] **Step 2: Run to see them fail.** `flutter test test/shopping`. Expected: compile error.
- [ ] **Step 3: Implement.** The screen keeps its own pick, separate from the list's. Until a chip is tapped, use `storeFilterProvider`'s value. A tap on All must count as a pick, so null alone can't mean "not tapped". The text shows only when the household has stores.
- [ ] **Step 4: Run.** The same command. Expected: PASS, with `store_chips_test.dart` unchanged.
- [ ] **Step 5: Commit.** `feat: a store can have its own aisle order`

### Task 5: New aisle from the item sheet

**Files:**
- Modify: `app/lib/shopping/entry_sheet.dart`
- Test: `app/test/shopping/entry_sheet_test.dart`

**Interfaces:**
- Consumes: `showNewAisleDialog` (Task 3).

- [ ] **Step 1: Write the failing tests.**
  - `New aisle… is last in the picker`, after Other.
  - `a new aisle is made and picked`: choose "New aisle…", create `Deli`, tap Done. Milk's `aisleId` is the new aisle's ID, it's remembered, and the list shows milk under Deli.
  - `the picker shows the new aisle before Done`.
  - `a name already there is picked, not made again`: `pantry ` picks Pantry; `other` picks Other. There are still three aisles.
  - `cancelling keeps the aisle picked before`: pick Pantry, choose "New aisle…", cancel. The picker shows Pantry, and Done saves it.
  - `cancelling on an item whose aisle is gone writes nothing` (Review Focus 2): rags has `aisleId: 'gone'`. After cancel and Done, it's still `gone`, and there is no remembered item for rags.
  - `a list with no aisles can make its first here`.
- [ ] **Step 2: Run to see them fail.** `flutter test test/shopping/entry_sheet_test.dart`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement.** "New aisle…" is a menu item with a value no aisle can have, and it must never reach `_aisleId`. `DropdownButtonFormField` keeps the tapped value, and its `didChange` and `reset` both call `onChanged`. So put the shown value back by rebuilding the field under a new key, such as a counter on a `KeyedSubtree` around it, leaving `aisleFieldKey` on the field.
- [ ] **Step 4: Run everything.** `flutter test && flutter test --platform chrome && flutter analyze`. Expected: PASS, no issues.
- [ ] **Step 5: Look at it.** Save screenshots to the git-ignored `tmp/`, at phone width and wide, light and dark: the Aisles screen under All, under a store with its own order, and under one without, plus the open aisle picker. For the wide ones set `TargetPlatformVariant.only(TargetPlatform.macOS)`; otherwise the phone layout is drawn.
- [ ] **Step 6: Commit.** `feat: make a new aisle while choosing an item's`

---

## Before merging

Run the local review loop, then push once and open the PR.

## After deploying

On the phone, on your real grocery list: open Aisles, choose a store and drag its aisles into the order you walk them. Filter the list to that store and check the order, then check that All hasn't changed. Move one item from Other into a new aisle.

## Left for later

- PR 11b: tabs and Convert to shopping list.
- Minors still open from PR 12: the selected chip can be off screen with many stores, and the item sheet overflows at 320 px with double-size text.
