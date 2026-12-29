# List app: roadmap

**Spec:** [docs/superpowers/specs/2026-12-18-list-app-design.md](../specs/2026-12-18-list-app-design.md)

The first version is built in five stages. Each stage gets its own detailed plan (`docs/superpowers/plans/`), written when the previous stage is merged so it can use what that stage taught us. Each numbered item below is **one pull request**, sized to be read in one sitting and reviewed by Claude (Opus) on open. Every PR leaves the app working and installable.

Rules for every PR (from the spec): own branch, CI green, Claude review read before merge, data/sync/rules/deploy changes never bundled with anything else, branch deleted after merge. Updates reach the phones only through App Distribution.

## Stage 1: Foundations: an empty app on your phone, signed in, in Deadbug's look
Plan: [2026-12-18-stage-1-foundations.md](2026-12-18-stage-1-foundations.md)

0. **Bootstrap (straight to main, not a PR):** repo, docs, actionlint, Claude review workflows, Dependabot. It has to land before any PR so that every PR afterwards gets reviewed (the review action skips a PR that changes its own workflow).
1. **App skeleton + theme:** Flutter app, Deadbug's theme ported, placeholder home screen, `flutter analyze`/`flutter test` in CI.
2. **Infrastructure:** Terraform for the new Firebase/GCP project: Firestore, Google sign-in, Android app, budget alert, App Distribution, signing-key secrets, GitHub deploy identity, nightly Firestore backups. You run `terraform apply`.
3. **Firestore rules gate:** deny-all rules, emulator tests in CI, rules deployed from main only after the tests pass.
4. **Sign-in + phone delivery:** Google sign-in, release build, emulator launch check, App Distribution on push to main. **Milestone: installed on your phone.**
4b. **Web foundations** (added 2026-12-18): the Firebase web app and Hosting in Terraform, the browser key restricted to the site and the Firebase services, popup sign-in on the web, a web build and deploy on main, web tests in CI. **Milestone: the same signed-in app in your browser.**

## Stage 2: Notes for one person
The database design was talked through on 2026-12-18 and 2026-12-19; the result is [docs/data-model.md](../../data-model.md). From here on, every feature PR is built and checked on both the phone and the web.
5. **Data layer:** Firestore repositories for folders and pages, with notes' `body`, `saveId` and `baseSaveId` (owner only), device-made IDs, `createdAt`/`updatedAt`, fractional positions, offline persistence (on the web it's off by default, so turn it on explicitly); rules + rule tests for owner-only access, **every rule also requiring `members/{uid}`** (a signed-in stranger is refused; no one can write to `members/`), pages created with `folderPos`, `newFor`, `sharedWith` present; rules tests for the owner's page query succeeding and a query over all pages refused, and a "This account isn't set up for Lists" screen for a signed-in account that isn't a member. Before this PR merges, the owner adds their own member document by hand (below).
6. **Folders + home screen:** create, rename, drag to reorder, sort mode per folder and for Unfiled (`users.views`), delete a folder (its pages go to Unfiled); a page whose folder no longer exists shows in Unfiled.
7. **Notes:** title + Markdown body; formatted view with raw-text editing, ticking checkboxes in the formatted view; saves guarded by `saveId`/`baseSaveId`, with the conflicted-copy path and unsaved text kept until a save is confirmed (rules tests for the save check, including two queued saves and `lastSaveBy`; the editor's `baseSaveId` stays put while the partner's save arrives).
8. **Trash, undo, search, sync mark:** undo snackbar, 30-day Trash for pages (`deletedAt` on the page; the app empties pages trashed 30+ days ago when it starts), search across titles and note text, "not synced yet" mark.
**Milestone: your notes live here.**

## Stage 3: Keep import
Plan: [2026-12-22-stage-3-keep-import.md](2026-12-22-stage-3-keep-import.md) · Design: [2026-12-22-keep-importer-design.md](../specs/2026-12-22-keep-importer-design.md)

9a. **Line breaks** (added 2026-12-22): a note's formatted view shows each line break as a new line (`softLineBreak`), so Keep's notes (and notes typed in the app) don't run together.
9. **Keep importer:** Python script reading the Takeout export (active notes only) into the Imported folder, safe to re-run, prints what it dropped; ruff, mypy, pytest in CI.
**Milestone: Keep can be retired for you.**

9b. **Home cards** (added 2026-12-23, after the import; design: [2026-12-23-home-cards-design.md](../specs/2026-12-23-home-cards-design.md), plan: [2026-12-23-home-cards.md](2026-12-23-home-cards.md)): home shows each folder as a collapsible section of two-column preview cards, replacing the separate folder screen. Display only.
9c. **Checked items in notes** (added 2026-12-23): in a note's formatted view, ticked lines grey out and move into a collapsed "N checked" section at the end of their checklist; the stored text keeps its order. Cards preview unticked items plus "+ N checked".
9d. **Checklist editing** (added 2026-12-27, before 11b; design: [2026-12-27-checklist-editing-design.md](../specs/2026-12-27-checklist-editing-design.md), plan: [2026-12-27-checklist-editing.md](2026-12-27-checklist-editing.md)): add, edit, indent and tick checklist items in the formatted view; a Checklist button starts one.
9e. **Dragging checklist items** (added 2026-12-27, same design and plan).

## Stage 4: Shopping lists
Design: [2026-12-23-stage-4-shopping-design.md](../specs/2026-12-23-stage-4-shopping-design.md) (order changed 2026-12-23: stores before tabs; data and screens split).
10. **Aisle rules engine:** `aisle_rules.json` starter set and the matcher (case, plurals, word matching, longest match wins), pure Dart with unit tests. No UI.
11a. **Shopping data:** `pageShape()` split per kind; rules for aisles (with `ruleAisle`), remembered items and shopping entries; repositories; the remembered-item key; rules tests for two phones writing the same new remembered item in either order, and for batches at real size (a new list with its starter aisles, deleting 50 day-old checked items, a converted note's list, a purge batch), with the app's batch size set to what passes.
11. **Shopping list screen:** the list's own aisles (grocery starter set or none), items grouped by aisle, add box with suggestions (the list's remembered items, then the catalog; aisle from remembered → rule → Other), item notes, `addedBy`/`checkedBy`, checked items leave the list at once (deleted a day later), the Undo bar (one at a time, newest first), default aisle order.
12a. **Household and stores data:** the household (created on sign-in from your `members` document's `householdId`; add that field first), household stores, `storeIds` on entries and remembered items, `storeAisleOrders`; rules tests (create, join, repeat join, no removing the other member).
12. **Stores screens:** store tags on items (remembered too), the one-tap store filter (tagged + untagged, deleted stores ignored, remembered per list on the device; adding while filtered tags the item), store management. Plan: [2026-12-25-stores-screens.md](2026-12-25-stores-screens.md).
12b. **Aisle screens** (split from 12 on 2026-12-25): aisle management, per-store aisle order (follows the default until rearranged), new aisles from the item sheet. The "items in Other" view was dropped on 2026-12-26. Plan: [2026-12-26-aisle-screens.md](2026-12-26-aisle-screens.md).
**Milestone: a full grocery run here.**
11b. **Tabs and converting** (added 2026-12-23): bottom tabs like Dead Bug's (Everything, Notes, Lists; Lists shows shopping lists only), each with collapsible folder sections; shopping-list cards preview items still to buy; **Convert to shopping list** makes a new list from a note's `- [ ]` lines (ticked lines become remembered items only) and moves the note to Trash. Round 2 adds the Recipes tab (no folders, tag filter). Plan: [2026-12-27-tabs-and-convert.md](2026-12-27-tabs-and-convert.md).
**Milestone: your grocery and hardware lists live here.**

## Stage 5: Sharing
Plan: [2026-12-29-stage-5-sharing.md](2026-12-29-stage-5-sharing.md)

13. **Household:** your partner signs in once on the web (they don't have the phone app yet), you add their `members` document (below) with `householdId` exactly `home`, and signing in joins them to the household. Each of you can read the other's `users` document, for names; rule tests (join, repeat join, no removing the other member).
    - **13a. Trash age rule (own PR):** the rules refuse deleting a page within 30 days of its `deletedAt`.
14. **Share, unshare and leave**, in three PRs:
    - **14a. Rules and data:** access for the people in `sharedWith`; sharing only within the household; each person changes only their own `folderPos` entry and removes only themselves from `newFor` and `sharedWith`; pages created already shared (conflicted copies, Convert); putting back an item the other person added; the second page query, and the "not synced yet" mark counting shared pages; rule tests for each.
    - **14b. Screens:** Share, Stop sharing and Leave (which asks first), the "New" badge, a shared mark on cards, who added an item in its sheet, only the owner's Convert and Delete, and closing a page that is unshared while open.
    - **14c. Shared pages in Trash:** the read-only "In <owner>'s Trash" banner; links open only for http, https and mailto; a warning when signing out with unsynced changes.
15. **Two-phone check and fixes:** your partner joins the App Distribution group, then the manual two-phone test from the spec (both edit Grocery, one offline, reconnect, nothing lost) plus whatever it finds.
**Milestone: you both switch over from AnyList and Keep.**

## Adding a member (by hand, in the Firebase console)

Sign in on the phone once, then: Firebase console → Authentication → Users, copy the account's User UID → Firestore → Start collection `members` (first time) → Add document with that UID as the document ID and two string fields: `name`, and `householdId` (the same value for both of you, e.g. `home`; it can be added to an existing document later). The owner does this for themselves before PR 5 merges and for the partner in stage 5. Removing the document removes access.

## Second round (planned after switching over)
Store search links (Home Depot, Lowe's) → recipes (import, tags and the Recipes view, scaling, keep screen on, add to list) → Send to shopping list from a note's checkbox line.
