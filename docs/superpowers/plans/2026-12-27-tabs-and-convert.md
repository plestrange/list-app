# Tabs and Convert to Shopping List (Stage 4, PR 11b) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Split home into Everything, Notes and Lists tabs, show what's still to buy on shopping-list cards, and turn a note's checklist into a shopping list.

**Architecture:**
- The tabs are one `HomeScreen` with a selected `HomeTab`, not separate routes. The tab is kept on the device, like the collapsed folders. `HomeSections` takes the tab and filters by kind.
- A shopping list's card watches that list's aisles and entries, and reuses `sectionsOf` for the order.
- Convert is a pure function (note text to item names), an extended `ShoppingRepository.createList`, and a menu item on the note screen.
- No change to Firestore rules or data shape. Task 4 adds a rules test for a bigger batch than the app has made before.

**Tech Stack:** Dart/Flutter 3.47, Riverpod 3, go_router, `fake_cloud_firestore`. No new dependencies.

**Spec:** [Stage 4 design](../specs/2026-12-23-stage-4-shopping-design.md) ("Convert to shopping list", "Tabs"), [home cards design](../specs/2026-12-23-home-cards-design.md).

## Decisions

Owner, 2026-12-27:
- **+ on Everything asks which:** New note or New shopping list. On Notes it makes a note, and on Lists a shopping list.
- **Notes and Lists hide folders with nothing of that kind,** Unfiled included. Everything shows every folder.
- **The app opens on the tab last used** on that device.

My calls, for the owner to check:
- Collapsed folders and sort order are shared by all three tabs.
- New folder (top bar) shows only on Everything: a new folder is empty, so the other tabs would hide it at once.
- The top bar shows the tab's name instead of "Lists". On Notes and Lists, a folder's menu offers only that kind of page to make.
- A list's card has a small cart by its title, then up to 6 items in the list's own aisle order. With more than 6 it shows 5 and "+ N more". The store filter doesn't affect it.
- Convert is in the note's menu, between Move to folder and Delete, and only when the note has a checkbox with text.
- The Convert dialog is the new-list dialog with the note's title filled in, which you can change.
- After converting, the new list opens. A bar says "Converted. The note is in Trash", with Undo: the note comes back and the new list goes to Trash.
- Item text is copied as written, so `**milk**` keeps its asterisks.
- Two leftovers from PR 12b are fixed here (Task 1).

## Global Constraints

- A page's `kind` never changes. Convert makes a new page.
- Convert queues the list's batches before it trashes the note.
- No batch is over `maxBatchWrites` (200), and none spans two lists. Remembered items are written one at a time with `rememberItem`, never in a batch.
- Repository writes are never awaited, so everything works offline.
- Which lines are tasks is decided by `scanTasks` alone.
- A new page's position, and a folder delete, still count pages of every kind, whichever tab is showing.
- New bars go through `showListBar`.
- Widget tests also run with `--platform chrome`. Run that suite whole (about 1:30), never two shards at once.

## Review Focus

1. **A card is dragged on the Notes tab past a shopping list that tab hides:** the note lands next to the card it was dropped on, and the list keeps its place on Everything. (Task 2)
2. **Convert is tapped right after typing, before the autosave:** the new list has the typed lines, and so does the note in Trash. (Task 5)
3. **The note has more than 200 lines to convert:** every line arrives, in more than one batch. (Task 4)
4. **Undo is tapped on the Convert bar after going back home:** the note comes back, the list goes to Trash, and the screen stays on home. (Task 5)
5. **A folder is deleted from the Lists tab while it also holds notes:** the notes move to Unfiled too, and Undo puts everything back. (Task 2)

---

### Task 1: Two aisle fixes from PR 12b

**Files:**
- Modify: `app/lib/shopping/list_sections.dart` (`orderedAisles`), `app/lib/shopping/aisles_screen.dart` (`_delete`)
- Test: `app/test/shopping/list_sections_test.dart`, `app/test/shopping/aisles_screen_test.dart`
- Commit with it: this plan and the doc edits already made (Stage 4 design, roadmap)

**Interfaces:**
- Consumes: `aisleNamed(aisles, name)`, `ShoppingRepository.setEntryAisle(..., remember: false)`.
- Produces: nothing new. `orderedAisles` keeps its signature.

- [ ] **Step 1: Write the failing tests.**
  - `aisles missing from the order come in the order they were added`: order `['b']`, plus Zebra (created 1 Jan), Apples (2 Jan) and Mango (`createdAt` null, still pending). The result is b, Zebra, Apples, Mango. The existing by-name test stays: equal or missing times fall back to the name, then the ID.
  - `Undo when the name is taken again moves the items there`: Dairy & eggs holds milk (note `2%`) and checked butter. Delete it, add `dairy & eggs`, then call the first bar's Undo (keep its `SnackBarAction.onPressed`, since "add" may outlast the bar). There are three aisles, milk's `aisleId` is the new aisle's ID, its note is unchanged, butter is unchanged, and no remembered item was written.
  - `Undo when another aisle was renamed to it moves the items there`: delete Pantry (holding rice), rename Produce to `Pantry`, Undo. There are two aisles, and rice is in `produce`.
- [ ] **Step 2: Run to see them fail.** In `app/`: `flutter test test/shopping/list_sections_test.dart test/shopping/aisles_screen_test.dart`. Expected: the three new tests FAIL.
- [ ] **Step 3: Implement.**
  - `orderedAisles`: aisles not in the order sort by `createdAt`, null last, then as now.
  - `_delete`'s Undo: read the list's current aisles. If `aisleNamed` finds one, call `setEntryAisle(remember: false, position: e.position)` for each unchecked entry whose `aisleId` is the deleted aisle's. Otherwise call `restoreAisle` as now, also when the aisles aren't loaded. The bar outlives the screen, so read through a `ProviderContainer` captured before the bar shows, not `ref`.
- [ ] **Step 4: Run.** The same command. Expected: PASS.
- [ ] **Step 5: Commit.** `fix: Undo never leaves two aisles with one name; new aisles go last in the order added`

### Task 2: The tabs

**Files:**
- Create: `app/lib/home/home_tab.dart`, `app/test/home/home_tab_test.dart`
- Modify: `app/lib/home_screen.dart`, `app/lib/home/home_sections.dart`, `app/lib/theme.dart` (`navigationRailTheme` matching `navigationBarTheme`), `app/test/fake_auth.dart`
- Test: `app/test/folders/home_test.dart`, `app/test/layout_test.dart`

**Interfaces:**
- Consumes: `newNoteIn`, `newListIn`, `pagesIn`, `reorderPages`.
- Produces:

```dart
// home/home_tab.dart
enum HomeTab {
  everything, notes, lists;
  String get label;           // Everything, Notes, Lists
  bool shows(PageKind kind);  // everything: any kind; notes: note; lists: shopping
  static HomeTab parse(String? name);  // unknown or null: everything
}
abstract class TabStore { Future<String?> read(); Future<void> write(String name); }
class MemoryTabStore implements TabStore { MemoryTabStore([String? initial]); }
class PrefsTabStore implements TabStore { ... }   // key 'home.tab.<uid>', as PrefsCollapsedStore
final tabStoreProvider;                           // Provider<TabStore>
final homeTabProvider;                            // AsyncNotifierProvider<HomeTabNotifier, HomeTab>
// HomeTabNotifier: Future<void> pick(HomeTab tab)  // on screen at once, then stored

// home_sections.dart
class HomeSections { const HomeSections({super.key, required this.tab}); final HomeTab tab; }

// test/fake_auth.dart: pumpApp gains `TabStore? tab`, by default a fresh MemoryTabStore
```

- [ ] **Step 1: Write the failing store tests** in `home_tab_test.dart`.
  - `parse`: `'lists'` gives lists; `'recipes'` and null give everything.
  - `a tab picked before the stored one has loaded wins`, and is what's stored.
  - `a failed read gives everything`.
- [ ] **Step 2: Write the failing screen tests** in `home_test.dart`. Seed folder `a` (Home: note Plans, list Groceries), folder `b` (Work: note Minutes), folder `c` (Empty), and one Unfiled note. The tab names also appear in the top bar, so find tabs with `find.widgetWithText(NavigationDestination, 'Lists')`.
  - `Everything shows every folder and both kinds`.
  - `Notes shows notes only, and hides folders without one`: Home (1 page), Work and Unfiled show; Empty and Groceries don't.
  - `Lists shows lists only, and hides folders without one`: only Home, with "1 page" and Groceries. There is no Unfiled heading.
  - `a tab with nothing says so`: "No notes yet", "No shopping lists yet".
  - `the tab is remembered`: pick Lists, pump the app again with the same `MemoryTabStore`. It opens on Lists.
  - `a folder collapsed on one tab is collapsed on the others`.
  - `each tab keeps its place`: with 30 notes, scroll Notes, pick Lists, then Notes. The scroll offset is the same.
  - `+ on Everything asks which`: tapping the button with tooltip `New` shows "New note" and "New shopping list". Each one works.
  - `+ on Notes makes a note` (tooltip `New note`), and `+ on Lists asks for a new list's name` (tooltip `New shopping list`). Both go in Unfiled.
  - `a folder's menu offers only the tab's kind`: Notes has New note only, Lists has New shopping list only, Everything has both.
  - `New folder is offered on Everything only`.
  - `dragging a note past a hidden list` (Review Focus 1): folder `a` holds N1 (1024), list L (2048), N2 (3072). On Notes, drag N1 onto N2: the order on Everything is L, N2, N1, and only N1 was written. In a second test there is no room left: N1 is at 1, L at 1 + 1e-10, N2 at 1 + 2e-10 and N3 at 2048. On Notes, drag N3 onto N2: the order on Everything is N1, L, N3, N2, respaced to 1024, 2048, 3072 and 4096.
  - `deleting a folder on Lists moves its notes too, with Undo` (Review Focus 5).
- [ ] **Step 3: Write the failing layout tests** in `layout_test.dart`.
  - `a phone has the tabs along the bottom` (400×800): a `NavigationBar`, no `NavigationRail`.
  - `a wide window has them down the side` (1400×900, desktop): a `NavigationRail`, no `NavigationBar`, and the app is still 720 wide.
  - `a small phone turned sideways fits` (640×320, text scale 2, Android): the rail, and no exception.
- [ ] **Step 4: Run to see them fail.** `flutter test test/home test/folders test/layout_test.dart`. Expected: compile error.
- [ ] **Step 5: Implement.**
  - The rail shows when the space the app gets (`LayoutBuilder`, not the window) is 600 or wider. Set `scrollable: true` and `labelType: all`.
  - Until the stored tab answers, show Everything, as the collapsed folders do.
  - Give each tab's `CustomScrollView` a `PageStorageKey('home-<tab name>')`.
  - + on Everything is a `MenuAnchor` around the button.
  - When a card is dropped, find both cards by ID in the folder's full list (every supported kind, from `myPagesProvider`, in manual order), and pass that list to `reorderPages`. Don't use `allMyPagesProvider` here: the rules refuse a write to a kind they don't know.
  - Update the three existing `find.byTooltip('New note')` taps in `home_test.dart` for the new menu.
- [ ] **Step 6: Run.** `flutter test`. Expected: PASS.
- [ ] **Step 7: Commit.** `feat: Everything, Notes and Lists tabs`

### Task 3: Shopping-list cards

**Files:**
- Create: `app/lib/home/list_preview.dart`, `app/test/home/list_preview_test.dart`
- Modify: `app/lib/home/page_card.dart`
- Test: `app/test/folders/home_test.dart`

**Interfaces:**
- Consumes: `sectionsOf(page, aisles, entries)`, `aislesProvider(id)`, `entriesProvider(id)`.
- Produces:

```dart
// list_preview.dart
/// The names to show, in the list's order under All, and how many more there are.
({List<String> names, int more}) listPreview(Page page, List<Aisle> aisles, List<ShoppingEntry> entries);
class ListPreview extends ConsumerWidget { const ListPreview({super.key, required this.page}); }
```

- [ ] **Step 1: Write the failing tests.**
  - `listPreview`: 6 items to buy give 6 names and 0 more; 7 give 5 names and 2 more. Checked ones don't count. The order is the aisles' order, then Other, alphabetical within each.
  - Home: `a list's card shows what's still to buy`: Groceries with apples (Produce), milk (Dairy), rags (no aisle) and checked eggs shows `☐ apples`, `☐ milk`, `☐ rags` from top to bottom, and no eggs.
  - `the card follows the list`: after milk is checked in the database, `☐ milk` goes.
  - `a list with nothing to buy says so`: "Nothing to buy".
  - `a list whose items can't load says so`: override `entriesProvider` with an error. The title still shows, with "Couldn't load the items".
  - `an untitled list says Untitled`.
  - `only a list has the cart`: `Icons.shopping_cart_outlined` with the label "Shopping list" on Groceries' card, not on Plans'.
  - `a long item name stays on one line and the card keeps its height`.
- [ ] **Step 2: Run to see them fail.** `flutter test test/home test/folders`. Expected: compile error.
- [ ] **Step 3: Implement.** `PageCard` stays a `StatelessWidget` and puts `ListPreview` where a note's text goes, so note cards need no `ProviderScope`. Show nothing under the title while loading. If only the aisles fail, treat them as empty.
- [ ] **Step 4: Run.** `flutter test`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat: shopping-list cards show what's still to buy`

### Task 4: Read a checklist, and make a list with items

**Files:**
- Create: `app/lib/shopping/convert_note.dart`, `app/test/shopping/convert_note_test.dart`
- Modify: `app/lib/data/shopping_repository.dart` (`createList`)
- Test: `app/test/data/shopping_repository_test.dart`, `rules-tests/shopping.test.ts`

**Interfaces:**
- Consumes: `scanTasks(body)`, `itemKey(name)`, `rememberItem`.
- Produces:

```dart
// convert_note.dart
/// What a note's text becomes: names to buy, names only remembered, and how many lines
/// aren't copied.
({List<String> toBuy, List<String> remembered, int leftBehind}) readChecklist(String body);

// ShoppingRepository.createList gains:
//   List<({String name, String? ruleAisle})> toBuy = const [],
//   List<String> remembered = const [],
// ruleAisle is a starter aisle's key (AisleRules.match). One not in starterAisles, or
// null, means Other. Everything in toBuy is remembered too.
```

- [ ] **Step 1: Write the failing `readChecklist` tests,** as a table.

| Body | To buy | Remembered | Left behind |
|---|---|---|---|
| `- [ ] milk` / `- [x] eggs` / `- [X] tea` | milk | eggs, tea | 0 |
| `# Costco` / blank / `call first` / `- [ ] milk` | milk | none | 2 |
| `- [ ] Red onions` / `- [ ] red onion` | Red onions | none | 0 |
| `- [x] milk` / `- [ ] Milk` / `- [x] milk` | Milk | none | 0 |
| `- [ ] ` with only spaces after the box / `- [ ] milk` | milk | none | 0 |
| `- [ ] fruit` / `  - [ ] apples` / `1. [ ] rice` / `> - [ ] salt` | fruit, apples, rice, salt | none | 0 |
| a code fence around `- [ ] no`, then `- [ ] yes` | yes | none | 3 |
| `- [ ] milk\r\n- [ ] eggs\r\n` | milk, eggs | none | 0 |
| empty | none | none | 0 |

- [ ] **Step 2: Write the failing repository tests.**
  - `createList with items puts each in its rule's aisle`: `testRules.aisles`, with milk (`dairy-eggs`) and rags (null) to buy, and eggs remembered. Milk's `aisleId` is the ID of the aisle whose `ruleAisle` is `dairy-eggs`; rags' is `''`. Both are unchecked, `addedBy` me, with no `storeIds`. Milk, rags and eggs are remembered without an `aisleId`, and eggs has no entry.
  - `a rule aisle the list doesn't have means Other`: no starter aisles.
  - `450 items all arrive, in batches of at most 200` (Review Focus 3): with 3 starter aisles there are 450 entries and 450 remembered items. Count the writes per batch with a small wrapper around the fake database's `batch()`: 200, 200, 54, and the first holds the page and the aisles.
- [ ] **Step 3: Run to see them fail.** `flutter test test/shopping/convert_note_test.dart test/data/shopping_repository_test.dart`. Expected: compile error.
- [ ] **Step 4: Implement.** `leftBehind` counts non-blank lines that aren't tasks. Names are trimmed, and the first spelling of a key wins. In `createList`, commit the batch holding the page and aisles first, filled up with entries. The later batches hold the rest. Then call `rememberItem` for each name. Entries use `positionGap`, as `AddBox` does.
- [ ] **Step 5: Run.** The same command. Expected: PASS.
- [ ] **Step 6: Add the rules test.** `a 250-item list is created in a full batch, then the rest`: the page, 10 aisles and 189 entries in one batch, then 61 entries in a second. Both succeed. In `rules-tests/`: `npx firebase emulators:exec --only firestore --project demo-lists "npm test"`. Expected: PASS at once, since the rules don't change. If it fails, stop and tell the owner.
- [ ] **Step 7: Commit.** `feat: make a shopping list with items already on it`

### Task 5: Convert to shopping list

**Files:**
- Modify: `app/lib/shopping/convert_note.dart`, `app/lib/shopping/new_list_dialog.dart`, `app/lib/notes/note_screen.dart`, `app/lib/home/home_sections.dart` (`_placementAfter` becomes public `placementAfter`)
- Create: `app/test/notes/convert_test.dart`

**Interfaces:**
- Consumes: Task 4, `showListBar`, `PageRepository.trashPage` and `restorePage`, `placementAfter`, `pagesIn`.
- Produces:

```dart
// new_list_dialog.dart: showNewListDialog gains
//   String title = 'New shopping list', String action = 'Create',
//   String initialName = '', String? details   // details: a line of text under the name

// convert_note.dart
/// The dialog's line, e.g. "12 items to buy. 5 ticked items come back as suggestions.
/// 3 other lines stay in the note."
String convertDetails({required int toBuy, required int remembered, required int leftBehind});
```

- [ ] **Step 1: Write the failing tests.** The note is "Costco" in folder `a` at position 2048, with the body `# Weekly` / `- [ ] milk` / `- [ ] rags` / `- [x] eggs`.
  - `convertDetails`: `(12, 5, 3)` gives the text above. `(1, 1, 1)` gives "1 item to buy. 1 ticked item comes back as a suggestion. 1 other line stays in the note." Parts that are 0 are left out, except the first: "No items to buy."
  - `the menu offers it only when there is a checkbox with text`: not for plain text, nor for a lone `- [ ] `. It also goes while the note is too long to save.
  - `converting makes the list in the note's place and trashes the note`: the dialog shows "Costco", Grocery aisles picked, and the details. Tap Convert. The new list has the title Costco, `folderPos` `{folderId: 'a', position: 2048}`, milk under Dairy & eggs and rags under Other. Eggs is remembered only. The note is in Trash with its body unchanged. The list screen shows, and Back goes home.
  - `No aisles puts everything in Other`, and a changed name is the list's title.
  - `Cancel changes nothing`.
  - `an untitled note needs a name first`: Convert is disabled until one is typed.
  - `typing just before converting is kept` (Review Focus 2): type `- [ ] tea` and convert before `bodyPause`. Tea is on the list and in the trashed note's body.
  - `the list is written before the note is trashed`: repositories that log their calls give `createList`, then `trashPage`.
  - `Undo brings the note back and opens it`: the list is in Trash, the note isn't, and the note screen shows.
  - `Undo from home stays on home` (Review Focus 4).
  - `a note with no place of its own goes last in Unfiled`.
  - `without the aisle rules, only No aisles is offered`.
- [ ] **Step 2: Run to see them fail.** `flutter test test/notes/convert_test.dart`. Expected: compile error.
- [ ] **Step 3: Implement** `_convert()` in `note_screen.dart`, in this order:
  1. Await `aisleRulesProvider`, then show the dialog. Return if it's cancelled or the screen has gone.
  2. End checklist item editing first (PR 9d), as `_delete` does, so an item still being typed counts; add a test for it. Then save the body and title, as `_delete` does. Read `_body.text` again: the text may have changed under the dialog.
  3. `createList` with the note's own `Placement`, or `placementAfter` over every unfiled page if it has none. Each `ruleAisle` is `rules.match(name)`, and none is passed for No aisles.
  4. `trashPage`, not awaited, with errors logged.
  5. `router.pushReplacement('/list/<id>')`, then the bar.

  Capture the messenger, router and repositories before leaving, since the bar outlives the screen. Undo calls `restorePage(note)` and `trashPage(list)`, then `pushReplacement('/note/<id>')` only if `router.state.uri.path` is still the new list's.
- [ ] **Step 4: Run everything.** `flutter test && flutter test --platform chrome && flutter analyze`. Expected: PASS, no issues.
- [ ] **Step 5: Look at it.** Save screenshots to the git-ignored `tmp/`, at phone width and wide, light and dark: each tab, the + menu, list cards beside note cards, and the Convert dialog. For the wide ones set `TargetPlatformVariant.only(TargetPlatform.macOS)`; otherwise the phone layout is drawn.
- [ ] **Step 6: Commit.** `feat: convert a note to a shopping list`

---

## Before merging

Run the local review loop, then push once and open the PR.

## After deploying

On the phone, convert one Keep store list. Check that the items and aisles look right, tap Undo, and check that the note is back. Then convert it again and do the rest. Close and reopen the app on the Lists tab, and check that it opens there.

## Left for later

- Round 2: the Recipes tab.
- Minors still open from PR 12b: no sign of progress for up to 5 s when adding a first store on a weak signal; double-size text squeezes the Aisles screen on a small landscape phone; a drag can put an aisle just added on the other phone at the end.
- Minors still open from PR 12: the selected chip can be off screen with many stores, and the item sheet overflows at 320 px with double-size text.
