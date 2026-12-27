# Stage 4: shopping lists, stores, tabs: design

Date: 2026-12-23 · Status: draft, for the owner's approval.

This adds to the main design ([2026-12-18-list-app-design.md](2026-12-18-list-app-design.md), Goal 3, "Behaviour details" and "Aisle rules") and the data model ([docs/data-model.md](../../data-model.md)). Where they already decide something, they still stand; this document records what was decided at the start of Stage 4 and the order of work.

## Intent

Move the household's grocery and hardware lists out of AnyList and Keep. How a trip works today (owner, 2026-12-23): both people add items on their own phones during the week; in the store, one person walks and checks items off. What matters most:

- **Filtering to one store takes one tap.**
- **A mistaken check-off is easy to undo.** In AnyList it's hard.

Success for the stage: a full grocery run in this app (adding during the week, filtering to a store in one tap, checking off, undoing a slip), then the imported Keep store lists converted and the home screen split into tabs.

## Goals

1. **Aisle rules:** the starter `aisle_rules.json` and the matcher, as in the main design's "Aisle rules".
2. **Shopping lists:** everything in the main design's Goal 3 except stores. That means the list's own aisles (grocery starter set or none), items grouped by aisle in the default aisle order, the add box with suggestions, remembered items, item notes, and `addedBy`/`checkedBy`. **Checked items leave the list at once** (below); there is no Checked group and no Clear checked.
3. **Undo for check-offs** (new, below).
4. **Stores:** the household, household stores, store tags on items (remembered too), the one-tap store filter, an aisle order for each store, and aisle and store management.
5. **Tabs and Convert to shopping list** (roadmap 11b, decisions below).

## Non-goals for this stage

- Importing from AnyList (owner, 2026-12-23): those lists are retyped by hand, and remembered items build up again after a few trips.

- Sharing with the partner and the two-phone check (Stage 5). The data is already built for two people: each item is its own document, and `addedBy`/`checkedBy` are recorded.
- The Recipes tab, store search links, and Send to shopping list (round 2).

## Anti-goals

- Losing an item or an edit, especially offline in a store.
- A list slower than AnyList in the store: adding, checking off, filtering and undoing are each one or two taps.
- An undo that silently reverses someone else's check.

## Decisions made at the start of Stage 4

### Checked items leave the list (owner, 2026-12-23)

This replaces the main design's collapsed "Checked (n)" group and Clear checked.

- **Checking an item takes it off the list straight away.** Nothing shows checked items.
- **Two ways back:** a checked item returns only through **Undo** (below), or by adding it again from the suggestions, which restore its aisle and store tags. **Re-adding always makes a new entry**; it never unchecks the old one. So the day-old cleanup only ever deletes entries nobody will touch again, and Undo is the only write that sets `checked` back to false.
- **How it's stored** (builder's call): checking sets `checked`, `checkedAt` (`serverTimestamp()`) and `checkedBy` as before. The list hides checked entries at once. When the list opens, the app deletes entries whose confirmed `checkedAt` is more than a day before the device's clock, never one whose server time is still pending. (A device clock a day or more fast would delete early; accepted.) Why:
  - Undo is a field update, which merges safely while the partner edits the same list.
  - In Stage 5, a partner's offline edit to an item just checked isn't lost.
  - Nothing piles up.
- **Suggestions** mark a remembered item "on list" when an unchecked entry with its key exists. An item checked within the last day counts as not on the list.

### Undo for check-offs (owner, 2026-12-23)

- **The bar:** checking an item off shows an Undo bar, "Checked milk · Undo".
- **One at a time, newest first:** each Undo puts back the most recent check. The bar then offers the one before ("Checked eggs · Undo"), so repeated taps keep going back.
- **How far back:** the history holds about the last 10 checks made on this list since it was opened, and lives on the phone only. Nothing new is stored. The bar fades after a few seconds without a tap; the next check brings it back, still reaching the older checks.
- **Own checks only:** Undo reverses only your own checks, never the partner's (Stage 5).
- **What Undo writes:** one `update()` setting `checked` false and clearing `checkedAt` and `checkedBy`. If the entry has been deleted meanwhile, or someone else has checked it since, that step is skipped quietly.
- **Later slips:** a slip noticed after the undo history is gone is fixed by adding the item again from the suggestions.

Owner's choice over the alternatives offered: an item that stays in place greyed for a few seconds, or both. A single "Undo all" for a burst was also turned down.

### Order within an aisle (owner, 2026-12-24)

Items are alphabetical within each aisle, and in Other, ignoring case and accents. There is no dragging of items. Aisles keep their own order. Entries still carry `position` (the rules require it), but nothing sorts by it.

### Stores and the filter (owner and builder, 2026-12-23)

- **Adding while filtered tags the item** with that store (owner). A suggestion picked while filtered keeps its remembered tags and gains the store. The remembered item learns the tag, as with any tag change.
- **The chips** show All plus the stores used on this list. A last **+ Store** chip lists the household's other stores; picking one filters to it, so you can start tagging a new store's items by adding while filtered (builder's call, from the PR #22 review).
- **The filter is remembered on the device, per list** (builder's call), so it's still set when the list is reopened mid-trip. Nothing synced, so `users` doesn't change.
- **A `members` document without `householdId`** (builder's call): lists work without stores, and store management shows a short "Stores need a household, set up in the Firebase console" note instead of an error.

### Store data (owner, 2026-12-24, from the data model walkthrough)

- **Adding while filtered always tags the item,** even one you had set to any store. It's then hidden under other stores' filters until you change its tags. So on a remembered item, no `storeIds` and an empty list mean the same: any store. Turned down: leaving an item you had set to any store untagged.
- **A store follows the list's own aisle order** until you first rearrange that store's aisles on that list; from then on it keeps its own. Turned down: copying the order when the store is added, which would mean writing to every list, the partner's private ones included.

Builder's calls, approved by the owner the same day:

- **`storeIds` is optional** on entries and remembered items. Items made before PR 12a don't have it and stay editable; absent means any store.
- **Tags are added and removed one at a time** (`arrayUnion`, `arrayRemove`), never written as a whole list, so two people tagging the same item both keep their tag.
- **A deleted store's tags are ignored, not cleaned up.** A phone that hasn't yet heard of a store the partner just added would mistake it for a deleted one and erase a good tag. Undoing the delete also brings its tags back.
- **Your `members` document decides access to the household and its stores,** not `memberUids`. Stores work before the join has reached the server, and removing someone takes one edit in the console.

### Stores screens (owner, 2026-12-25)

- **PR 12 is split:** stores first, then managing aisles and per-store aisle order in PR 12b ("items in Other" was dropped on 2026-12-26, below).
- **Adding an item the filter is hiding** tags the existing entry with the store too, and says so. An entry already showing, untagged ones included, is left alone. Turned down: a second entry, or only saying where it is.
- **"Used on this list" means ever tagged here,** remembered items included, so the chips stay the same from week to week.
- **Renaming an item** remembers its store tags under the new name; the old name's memory stays as it was.
- **A remembered aisle that was deleted** no longer means Other: the aisle rules decide, as if none had been chosen. A remembered choice of Other still stands. (Builder's call, from the PR #25 review.)

### Aisle screens (owner, 2026-12-26)

- **No "items in Other" view.** The list's Other section replaces it: tap an item there and pick its aisle once, and it's remembered. Turned down: a screen for sorting everything that would land in Other, and a list of candidates for new rules.
- **One Aisles screen per list,** with the store chips at the top. It opens on the store the list is filtered to; dragging changes that store's order, or the list's own under All. Turned down: a separate screen per store.
- **The item sheet's aisle picker ends with "New aisle…",** so an aisle can be made without leaving the item. New aisles go last until dragged.

Builder's calls: a store can go back to following the list's order; an aisle added with a starter aisle's name gets its rules, unless another aisle on the list has them.

### Rule aisles on a list (builder's call, from the builder check)

- **Each starter aisle records its rule aisle**, so a rule still finds it after a rename ("Produce" to "Veg"). This is a new optional field on `aisles`, `ruleAisle`: the rule aisle's key, set only at creation, never changed. Aisles made from the starter set have it, and so does one added with a starter aisle's name (changed 2026-12-26, above). It goes in PR 11a with its rules tests and an entry in `docs/data-model.md`.
- **A matched word whose rule aisle isn't on the list** (a list made with none, or the aisle was deleted) goes to Other.

### Convert to shopping list (owner, 2026-12-23)

A page's `kind` never changes, so converting does not change the note. Instead:

- **A new shopping list** is made in the note's folder for you, at the note's position, with the note's title. It looks to you as if the note turned into a list.
- **Unticked lines** (`- [ ] milk`) become items to buy, with aisles from the rules (else Other). Each also becomes a remembered item, as any added item does.
- **Ticked lines** (`- [x] eggs`) become **remembered items only**. They come back as suggestions but aren't on the list (in Keep they were usually already bought).
- **Headings and plain text** aren't copied. The convert dialog says how many lines stay behind.
- **Aisles:** the dialog asks for the grocery starter aisles or none, as for a new list.
- **Duplicates:** lines with the same remembered-item key become one entry. A ticked line whose key matches an unticked line adds nothing.
- **How it writes:**
  - The page, its aisles and its entries are created in batches no bigger than the size PR 11a's tests settle on.
  - Remembered items are separate `set(merge)` writes, as always.
- **The note** goes to Trash only after the list's batches are queued, so the note is never gone before the list exists. It stays restorable for 30 days.

Alternatives turned down: changing `kind` in place (it needs a rules exception, and a partner's offline save would become a conflicted copy), and leaving the note in place.

Which lines count is decided by the same task scan the note view uses (`scanTasks` in `app/lib/notes/markdown_tasks.dart`: fences skipped, quoted tasks included), so what you saw as a checklist is what converts.

### Tabs (owner, 2026-12-23, from the home-cards discussion)

- **Bottom tabs** like Dead Bug's (`../deadbug/app/lib/app_tabs.dart`): a NavigationBar on the phone, a NavigationRail when wide. The tabs are **Everything**, **Notes** and **Lists**.
- **Lists** shows shopping lists only. Each tab shows the same collapsible folder sections as home today, holding only that tab's kind. Everything is today's home.
- **Shopping-list cards** preview the items still to buy.
- **+ on Everything asks which** to make, a note or a shopping list; on Notes and Lists it makes that tab's kind (owner, 2026-12-27).
- **Notes and Lists hide folders with nothing of that kind,** Unfiled included; Everything shows every folder (owner, 2026-12-27). Turned down: every folder on every tab.
- **The app opens on the tab last used,** remembered on each device (owner, 2026-12-27). Turned down: always Everything.
- **Round 2:** the Recipes tab (no folders, tag filter).

### Order of work (owner, 2026-12-23)

Stores come before tabs, so a real store trip works as early as possible. Data and rules changes go in their own PRs (repo rule), so the roadmap's items 11 and 12 each split into a data PR and a screens PR:

| PR | What | Kind |
|---|---|---|
| 10 | Aisle rules: `aisle_rules.json` and the matcher, pure Dart, unit tests. No UI | code |
| 11a | Shopping data: `pageShape()` split per kind; rules for `aisles`, `rememberedItems`, `shoppingEntries`; repositories; the remembered-item key; rules tests (see below) | data + rules |
| 11 | Shopping list screen: aisles, add box and suggestions, item notes, checking off (hidden at once, deleted after a day), Undo bar, new-list flow (grocery aisles or none) | screens |
| 12a | Household and stores data: household created or joined on sign-in from `members.householdId` (the owner adds that field in the console first), stores, `storeIds` on entries and remembered items, `storeAisleOrders`; rules tests | data + rules |
| 12 | Stores screens: store tags on items, the store filter chips (one tap, tagged plus untagged, deleted stores ignored; the stores used in this list, then + Store for the others; remembered on the device per list), adding while filtered tags the item with that store, store management | screens |
| 12b | Aisle screens (split from 12 on 2026-12-25): aisle management, per-store aisle order, new aisles from the item sheet | screens |
| 11b | Tabs and Convert to shopping list; shopping-list cards | screens |

**Milestone after PR 12:** a full grocery run here. **After 11b:** your Keep store lists have moved in.

## Carried over from earlier stages (must be handled in this stage)

- **PR 11a:**
  - `pageShape()` in the rules requires note fields on every page; split it per kind.
  - `PageKind.isSupported` widens to shopping.
  - `watchMyPages` hides unsupported kinds, but positions and folder delete treat its result as the full set; make them agree.
- **PR 11a or 11:**
  - Purging a trashed shopping list deletes its subcollections first, in batches, then the page.
  - `purgeExpired` skips kinds it doesn't know.
- **PR 11a rules tests**, from the main design's Testing section:
  - two phones writing the same new remembered item, in either order, without the second erasing the first's aisle;
  - a list created in one batch with its starter aisles;
  - batches at real size (a new list with its aisles, deleting 50 day-old checked items, a converted 100-line note's list, a purge batch), with the app's batch size set to what passes.
- **PR 12a rules tests:** household create, join and repeat join, and that no member can remove the other.

## Approaches considered (order of work)

| | Order | Trade-off |
|---|---|---|
| A | The roadmap's: rules → shopping → tabs + Convert → stores | Imported lists move in sooner; the one-tap store filter comes last |
| **B** | **Rules → shopping → stores → tabs + Convert** | **Chosen.** A full store trip works after PR 12; new lists sit among notes on home, and Keep lists wait, until 11b |
| C | Tabs first | No data work, but the Lists tab is empty until shopping lists exist |

## Left to the builder

- Screen layouts beyond the sketches agreed in conversation.
- How long the Undo bar shows, and the exact cap on the undo history.
- What a shopping-list card previews (how many items, and whether grouped by aisle).
- How tab state is kept.
- Where Convert lives in the note's menu.
- How each PR's plan splits into tasks.

Each PR's detailed plan is written when the one before it is merged, as in earlier stages.
