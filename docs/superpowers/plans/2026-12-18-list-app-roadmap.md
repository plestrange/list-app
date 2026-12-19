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
**Before planning this stage:** talk through the database design together (the owner asked for this on 2026-12-18). From here on, every feature PR is built and checked on both the phone and the web.
5. **Data layer:** Firestore repositories for folders, items, sections and entries (owner only), device-made IDs, `updatedAt`/`deletedAt`, offline persistence (on the web it's off by default, so turn it on explicitly); rules + rule tests for owner-only access, **every rule also requiring `members/{uid}`** (a signed-in stranger is refused; no one can write to `members/`), and a "This account isn't set up for Lists" screen for a signed-in account that isn't a member. Before this PR merges, the owner adds their own member document by hand (below).
6. **Folders + home screen:** create, rename, drag to reorder, sort mode per folder, delete a folder (contents go to Unfiled).
7. **Cards:** title + text and checklist sections; add, reorder, remove sections; checked entries drop to the bottom of their section.
8. **Trash, undo, search, sync mark:** undo snackbar, 30-day Trash, search across titles and text, "not synced yet" mark.
**Milestone: your notes live here.**

## Stage 3: Keep import
9. **Keep importer:** Python script reading the Takeout export (active notes only) into the Imported folder, safe to re-run, prints what it dropped; ruff, mypy, pytest in CI.
**Milestone: Keep can be retired for you.**

## Stage 4: Shopping lists
10. **Aisle rules engine:** `aisle_rules.json` starter set and the matcher (case, plurals, word matching, longest match wins), pure Dart with unit tests. No UI.
11. **Shopping list basics:** household aisles, items grouped by aisle, add box with remembered-item suggestions (remembered → rule → Other), item notes, "Checked (n)" group, Clear checked, default aisle order.
12. **Stores:** household stores, store tags on items, store filter (tagged + untagged), per-store aisle order (copied from default), aisle and store management, "items in Other" view.
**Milestone: your grocery and hardware lists live here.**

## Stage 5: Sharing
13. **Household:** your partner signs in once, you add them to `members/` (above) and invite them by Google email, and they join; household data moves under rules for members; rule tests.
14. **Share and unshare:** share a card or list with your partner, per-person folder placement, unsharing removes it from their phone; rule tests; partner added to the App Distribution group.
15. **Two-phone check and fixes:** the manual two-phone test from the spec (both edit Grocery, one offline, reconnect, nothing lost) plus whatever it finds.
**Milestone: you both switch over from AnyList and Keep.**

## Adding a member (by hand, in the Firebase console)

Sign in on the phone once, then: Firebase console → Authentication → Users, copy the account's User UID → Firestore → Start collection `members` (first time) → Add document with that UID as the document ID and one field `name` (string). The owner does this for themselves before PR 5 merges and for the partner in stage 5. Removing the document removes access.

## Second round (planned after switching over)
Store search links (Home Depot, Lowe's) → recipes (scaling, keep screen on, add to list) → Send to shopping list from a card.
