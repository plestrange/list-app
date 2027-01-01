# List app: design

Date: 2026-12-18 · Status: approved. Updated 2026-12-19 after the data model walkthrough: notes are Markdown, aisles and remembered items belong to each list, "cards" are now notes and every note, list or recipe is a **page**. The full data model is in [docs/data-model.md](../../data-model.md).

## Intent

One app, on Android and the web, that replaces both Google Keep and AnyList for two people who share a household. The owner wants to control the app and change it as their needs change. Specifically:

- **From Keep:** quick notes and checklists. Keep's weak points: cards can't be sorted or grouped, a card's type can't change after it's created, and the owner doesn't like how it looks.
- **From AnyList:** the shopping list, with aisles, store tags and remembered items, and later recipes. AnyList's weak points: the owner dislikes its look, and sharing with a second person needs a paid plan.
- **Look:** Dead Bug's look (the owner's other app, `../deadbug`), which the owner likes.

Success: both phones use this app for the weekly grocery list, the owner's notes live here, and Keep and AnyList are no longer opened.

## Users

- **The owner and their partner**, both on Android, both signed in with Google.
- Both edit the shared grocery list during the week, sometimes at the same time, and sometimes in a store with poor signal.
- Each person has private pages (notes, lists, recipes) that the other never sees unless they're shared.
- **On the web (added 2026-12-18):** mostly the owner on a laptop, the partner now and then. Used to edit a shopping list or a note, and (once recipes exist) to type recipes in.

## Goals (first version)

1. **Folders.** One level, simple categories, each person's own. Each note or shopping list sits in one of your folders, or in **Unfiled**; a shared page can sit in a different folder for each person. Folders are ordered by dragging their headings ([design](2026-12-30-easier-reordering-design.md)). Each folder (and Unfiled) has a sort option: manual (default), title, recently edited, recently created.
2. **Notes.** A title plus one **Markdown** text: paragraphs, headings, bullets, numbered lists, tables, checkboxes (`- [ ]`) and images by URL, mixed freely, so there are no note types to choose or convert. Typical use: woodworking project plans that mix notes and TODOs. The phone shows the note formatted and edits the raw text; a checkbox can be ticked in the formatted view. The web edits the raw text too. Checklists are edited in the formatted view on both, with sub-items and dragging (added 2026-12-27, see the [checklist editing design](2026-12-27-checklist-editing-design.md)). *(Changed 2026-12-19 from stacks of text and checklist sections: the owner preferred Markdown's simplicity to per-line checklist features.)*
3. **Shopping lists**, a separate kind of page from notes:
   - Items are grouped by **aisle** (Produce, Dairy, …) under headings. **Each list has its own aisles**, so Hardware's Lumber never shows on Grocery.
   - Each item can carry **zero or more store tags** (milk: Costco, Safeway).
   - A **store filter** at the top: All, or one store. Filtering shows items tagged with that store **plus untagged items**, so nothing gets missed because it was never tagged. The filter offers the stores used in this list, then a **+ Store** chip for the household's other stores (changed 2026-12-23, see the [Stage 4 design](2026-12-23-stage-4-shopping-design.md)).
   - **Aisle order:** each list has a default aisle order, used in the All view. Each store can have its own aisle order, used when filtered to that store. A store follows the default until you first rearrange its aisles on that list (changed 2026-12-24).
   - **Remembered items**, per list: typing suggests this list's past items first, newest first, each with its aisle, store chips and an "on list" mark if it's still to buy, then common items from the built-in catalog (the aisle rules' data). Matching works anywhere in the name, offline. Picking one restores its aisle and store tags, never the note. Changing an item's aisle or store tags updates what's remembered.
   - **Item note:** one optional line of free text shown under the item ("2 cans, for chili", "Tillamook only"). No quantity field.
   - There can be several shopping lists (Grocery, Hardware), because they barely overlap and the owner doesn't want to filter just to find things.
4. **Sharing** of any page with the partner. A page shared with you shows in your Unfiled with a "new" badge until you open it. Edits appear on the other phone within seconds when online, and edits made offline merge when signal returns. Shopping items merge one by one; two saves of the same note never overwrite each other (the later one becomes a conflicted copy, see Data model).
5. **Keep import:** a one-off import of the owner's Google Takeout export of Keep into a folder named **Imported**.
6. **Dead Bug's look** (see below).
7. **A web version** (added 2026-12-18) with the same features as the phone, from the same Flutter code, hosted on Firebase Hosting. Sign-in is a Google popup; the same members allowlist applies. Every feature from stage 2 on is built and checked on both. It caches what's been opened and syncs when back online, but it isn't held to the phone's "works in a store with no signal" standard. Layout: a centred column like Dead Bug's web build; a wider desktop layout can come later if it feels cramped.

## Second round (not in the first version)

In the order the owner is likely to want them:

1. **Store search links.** Each store has an optional search link pattern (Home Depot `https://www.homedepot.com/s/{item}`, Lowe's `https://www.lowes.com/search?searchTerm={item}`). Shopping items get a small button for each linked store. Tapping it opens the search, in the store's Android app if it accepts web links, otherwise in the browser. The purpose is to find the item's aisle in the store. Before building, check on the phone whether the Home Depot and Lowe's apps open these links.
2. **Recipes**, a third kind of page: mostly imported from recipe websites (schema.org Recipe), with Claude extracting one from a link as the fallback; ingredients keep the site's line plus a parsed amount, unit and name; steps; **½× / 1× / 2×** scaling; the screen stays on while a recipe is open; **Add ingredients to shopping list**, where you pick which ingredients and each one's scaled amount goes into the item note ("3 cups, for bread"). Recipes live in their **own Recipes view**, never in folders, and carry any number of **tags** (the partner's idea: baby, breakfast): filter by several tags at once (a recipe must have all of them), sort by title, added or edited, and optionally group under a heading per tag. Importing on the web needs a small server function (a browser can't fetch another site); decide then.
3. **Send to shopping list** from a checkbox line in a note (e.g. pocket screws from a project plan go to Hardware in their remembered aisle; the note's line stays).

## Non-goals

- iPhone, and a laptop app (macOS/Windows). The browser covers the laptop.
- Quantities as a field, reminders, uploaded photos, drawings and voice notes on notes, and colours on notes. Images by URL in a note's Markdown work, since nothing is stored. Uploaded photos would need Firebase Storage and are a separate, later decision.
- Real-time editing of the same note by two people at once with characters merging. If both save the same note from the same version, the later save becomes a conflicted copy (see Data model).
- Meal planning.
- Publishing to the Play Store, or any users beyond the household.

## Anti-goals (it fails if it does these, even if it works)

- **Losing an item or an edit**, especially one made offline in a store.
- A shopping list that is slower to use in the store than AnyList: adding, checking off and filtering must each take one or two taps.
- Looking like stock Material, Keep or AnyList instead of Dead Bug.
- A running cost beyond Firebase's free tier.

## Approaches considered

| | Approach | Trade-off |
|---|---|---|
| A | Dead Bug's stack as it is: Flutter + FastAPI + Neon Postgres on Cloud Run, with two-way sync built by hand | Full control and Python, but two-way multi-user offline sync (local DB, upload queue, merging, push to refresh) would be most of the work and the most bug-prone part. Dead Bug's sync only uploads one person's logs. |
| **B** | **Flutter + Cloud Firestore, no custom backend** | **Chosen by the owner.** Firestore provides offline use, merging and live updates out of the box. Sharing is a security rule. Free at this size. The cost: a document database instead of Postgres, closer ties to Firebase, no server-side Python. |
| C | Postgres + a sync service (Supabase, PowerSync) | Real Postgres and ready-made sync, but adds a third-party service and more moving parts than B, for little gain here. |

## How it is built (decided)

- **App:** Flutter (Dart) for Android and the web. Riverpod and go_router, as in Dead Bug.
- **Data and sync:** Cloud Firestore with its offline persistence on. No custom API.
- **Sign-in:** Firebase Authentication with Google sign-in.
- **Infrastructure:** a new, separate Firebase/GCP project managed with Terraform, with a $5/month budget alert, following Dead Bug's `infra/`. *Builder's call: separate from Dead Bug's project so the two apps can't affect each other.*
- **Web hosting:** Firebase Hosting on the default site (`lists-k7m2qp.web.app`), deployed by CI from main after the tests pass, as Dead Bug's web build is. Its own API key ("Lists web app", made by Terraform in place of Firebase's auto-made browser key) is restricted to that site's address, Firebase's sign-in pages and localhost, and the same Firebase services as the Android key.
- **Installing on phones:** Firebase App Distribution through CI on push to main, as Dead Bug does (`.github/workflows/app.yml`, `infra/phone.tf`). Both the owner and the partner are in the tester group.
- **Look:** port Dead Bug's `app/lib/theme.dart`: warm off-white ground `#F5F4EF`, white cards with soft corners, one green accent `#2E7D6B`, ink `#1C1E1D`, muted `#5E625F`, line `#E3E1DA`, soft accent `#E1EFEB`, Manrope throughout, and the matching dark theme. Leave out Dead Bug's workout-only colours (phase colours, resistance lines).

## Data model (decided 2026-12-19)

The full layout, every field and the reasons are in **[docs/data-model.md](../../data-model.md)** (working page: `docs/data-model.html`). In short:

```
members/{uid}                    name, householdId              (owner writes, in the console)
users/{uid}                      name, email, views{recipes, unfiled}
households/{hid}                 memberUids[]
  stores/{storeId}               name, position, searchUrl (round 2)
folders/{folderId}               ownerUid, name, position, sortMode
pages/{pageId}                   kind: note|shopping|recipe, title, ownerUid, sharedWith[],
                                 folderPos{uid: {folderId, position}}, newFor[]
                                 note:     body (Markdown), saveId, baseSaveId, lastSaveBy{uid: saveId}
                                 shopping: defaultAisleOrder[], storeAisleOrders{storeId: [aisleIds]}
                                 recipe:   servings, sourceUrl, tags[]
  aisles/{aisleId}               (shopping) name
  rememberedItems/{key}          (shopping) name, aisleId, storeIds[], lastUsed; key = cleaned-up name
  shoppingEntries/{entryId}      (shopping) storeIds[], name, aisleId, note, checked, checkedAt,
                                 position, addedBy, checkedBy
  ingredients/{ingredientId}     (recipe) text, amount, unit, name, position
  steps/{stepId}                 (recipe) text, position
```

- **Household:** the owner and partner, and the stores, shared so both see the same store tags. Aisles, walking orders and remembered items belong to each shopping list instead, so lists that share nothing (Grocery, Hardware) don't mix.
- **Folders are personal.** A shared page sits in a different folder for each person (`folderPos` keyed by user, each person changing only their own entry). The owner's folder layout never changes the partner's.
- **Each shopping item is its own document**, so two people checking off different items never overwrite each other.
- **A note is one document.** Each save carries a new `saveId` and the `baseSaveId` it was edited from; the rules refuse a save that didn't start from the latest version (even the second of two saves queued offline), and the app keeps the refused text, stored on the device until confirmed, as "Title (conflicted copy)" beside the original. Nothing is lost.
- **Device-made IDs, `createdAt` and `updatedAt` everywhere**, so offline-created things keep their identity when they sync. Order is a fractional `position`.
- **Security rules:** a page and everything under it can be read and written by `ownerUid` and anyone in `sharedWith`; only the owner shares and unshares, with people in the household, and the other person can only take themselves off; household data by its members; folders by their owner only. Rules need tests (the Firestore emulator).
- **Member allowlist (from the PR #3 review, 2026-12-18):** any Google account can sign in, and the API key can be copied out of the APK, so neither keeps strangers out. Every rule that allows anything also requires the signed-in account to have a document at `members/{uid}`. The owner adds those by hand in the Firebase console (theirs after first sign-in, the partner's in stage 5; steps in the roadmap); no rule lets anyone write to `members/`, and the list stays out of the public repo. A signed-in stranger sees a short "This account isn't set up for Lists" screen and nothing else.

## Behaviour details (builder's calls, shown to the owner for review)

- **Checked items** in shopping lists leave the list at once (changed 2026-12-23, see the [Stage 4 design](2026-12-23-stage-4-shopping-design.md)): no Checked group, no Clear checked; Undo (one at a time, newest first) or a suggestion brings one back, and they stay in remembered items. In a note, ticked lines fold into a collapsed group at the end of their checklist, view only (PR #21).
- **Adding to a shopping list:** a single input at the top or bottom with suggestions (remembered items, then the catalog). A new item's aisle comes from, in order: (1) this list's remembered item (unless its aisle was deleted; changed 2026-12-25), (2) the **aisle rules** below, (3) **Other**. Once you give an item an aisle, it's remembered from then on.

### Aisle rules (owner's request)

Common grocery items are put in the right aisle automatically; fruits and vegetables, for example, always land in **Produce**. The rules grow over time.

- Rules ship with the app as a data file in the repo (e.g. `app/assets/aisle_rules.json`): a list of aisles, each with the words that belong to it (`Produce: apple, banana, onion, cilantro, …`). The starter set covers the common aisles: Produce, Meat & seafood, Dairy & eggs, Bakery, Frozen, Pantry, Snacks, Beverages, Household, Personal care. Adding a rule is a one-line change to that file and a new build.
- Matching ignores case and plurals, and looks at the words of the item, so "red onions" and "Onion, yellow" both match `onion`. If several rules match, the longest wins ("onion powder" → Pantry beats "onion" → Produce).
- What you choose always beats a rule: once you move an item to another aisle, that's remembered for that list and the rule no longer applies to it.
- The rule aisles are a new list's starting aisles (or it starts with none). You can rename, add or reorder aisles as usual; a rule pointing at an aisle you deleted falls back to Other.
- Developing the rules over time: items that ended up in Other, or that someone moved away from a rule's aisle, are good candidates for new rules. The list's Other section shows them; the separate "items in Other" view was dropped (owner, 2026-12-26).
- **Deleting** anything shows an undo snackbar. Only pages go to a **Trash** view, for 30 days: deleting one sets `deletedAt` on the page alone (restoring clears it, one atomic write; owner only), writes under a trashed page still land (so offline edits survive a mistaken delete), and the owner's app permanently deletes pages that have been in Trash 30 days when it starts, children first and the page last, with no server. Your partner sees a shared page you've trashed read-only, with a banner "In <owner>'s Trash, deleted on <date>", until you restore it or it's emptied. Everything else (shopping items, aisles, remembered items, folders) is deleted for real once the snackbar is gone. Deleting a folder moves its pages to Unfiled, never deletes them.
- **Deleting a store:** its tags fall away (the app ignores IDs of stores that no longer exist, and leaves them stored; changed 2026-12-24); an item tagged only with it becomes any-store, so nothing vanishes from the list.
- **Sharing flow:** the owner of a page shares it by choosing the partner, who is already in the household. The household needs no invites: the owner puts `householdId` on each `members` document in the console, and signing in joins (or creates) that household. Unsharing removes the page from the partner's phone; what they were typing on it at that moment is kept in a private note of theirs. The person a page is shared with can also **leave** it (owner's decision, 2026-12-29): the app asks first, since only the page's owner can share it again. Sharing again puts it back where they had it, marked "new". Only the owner can convert a shared note (converting trashes it), and the new list is shared with the same person. On a shared list, an item's sheet says who added it.
- **Search:** one search box across titles and note text of all your pages (done on the phone over the cached data; the volume is small).
- **Theme:** follows the device's light or dark setting unless Light or Dark is picked in the Account menu ([design](2026-12-30-theme-choice-design.md)).
- **Offline:** everything works offline, including creating items. A small "not synced yet" mark on the home screen while writes are pending, like Dead Bug's pending-upload colour.

## Keep import

- Input: the owner's Google Takeout export of Keep (a folder of one JSON file per note, plus HTML and attachments).
- A one-off script run on the laptop that writes to Firestore as the owner. Builder's choice of language (the owner is comfortable with Python). Not a feature in the app.
- Each Keep note becomes a note in the **Imported** folder: the title becomes the title, text becomes the Markdown body as written, and a checklist becomes `- [ ]` / `- [x]` lines with the checked state kept.
- Keep's creation and edit times become `createdAt` and `updatedAt` so sorting by them is meaningful.
- Images, drawings, audio, reminders and colours are dropped. The script prints a count of what it dropped, for each note.
- **Only active notes are imported** (owner's decision). Archived and trashed notes are skipped. Pinned notes come in as normal notes. Labels are ignored (the owner doesn't use them), and everything goes into Imported.
- The script can be re-run safely (it skips notes it already imported, keyed by Keep's note ID).

## Testing

- Firestore security rules tested against the emulator: the partner can't see unshared pages, can't see the owner's folders, and can edit shared ones; each person can change only their own `folderPos` entry and remove only themselves from `newFor` and `sharedWith`, never adding or removing anyone else; a person who left can't read the page or add themselves back; a page can't be shared with someone outside the household; an item the other person added can be put back with its `addedBy`; a page can't be deleted within 30 days of its `deletedAt`; a note save whose `baseSaveId` isn't the stored `saveId` is refused (including the second of two queued saves, and a stale save that leaves the body unchanged); every body save sets `lastSaveBy.<your uid>` to its `saveId`, and nobody writes another person's entry; a page created without `folderPos`, `newFor` or `sharedWith`, or a note without `saveId` and its creator's `lastSaveBy` entry, is refused; `ownerUid` and `kind` never change; nothing can be written under a page that no longer exists; only the owner trashes, restores or deletes a page; a new note must carry a `saveId`; a household member can add only themselves to `memberUids` and never remove anyone; the two page queries (`ownerUid ==` and `sharedWith array-contains`) succeed and a query over all pages is refused; a list created in one batch with its aisles is accepted; repeating a household join is accepted; two phones writing the same new remembered item are both accepted, in either order, and the second doesn't erase the first's aisle; a conflicted copy created already shared with the original's owner is accepted (stage 5); only someone whose `members` document names a household can create or join it.
- Unit tests for aisle rules (plurals, multi-word items, longest match wins, your choice beats a rule), the store filter (tagged + untagged, deleted stores ignored), aisle ordering (store order falling back to list default), the remembered-item key (cleanup and plural exceptions), suggestions, fractional positions (respacing, ties), ticking a Markdown checkbox, and a `folderPos` entry naming a missing folder counting as Unfiled, a deleted aisle counting as Other, the remembered-item key (NFC normalization, cut on a character boundary), the 900,000-byte note cap, the conflicted-copy path (including a page that's gone or unshared), and the editor keeping its `baseSaveId` when the partner's save arrives during unsaved typing.
- The Keep importer tested on a small sample export, including a checklist note and a note with an image.
- A manual check on two phones before switching: both edit the Grocery list at once, one in airplane mode, then reconnect. Nothing is lost.

## Quality checks, deploy gates and reviews (owner's request: same as Dead Bug)

Copy Dead Bug's setup (`../deadbug/.github/`), adapted for Firestore instead of an API. Nothing reaches the phones without passing every gate.

**On every pull request**
- **App checks** (`app.yml`): `flutter analyze` with Dead Bug's strict analyzer settings (`strict-casts`, `strict-inference`, `strict-raw-types`) and `flutter test`.
- **Firestore rules tests** against the Firestore emulator. This takes the place of Dead Bug's API tests: the rules are this app's only server-side code, and they're what keeps private pages private.
- **Keep importer checks**, if it's written in Python: `ruff check`, `ruff format --check`, `mypy` and `pytest`, as in Dead Bug's `api.yml`.
- **Release launch check** (`android-build.yml`, called from `android-pr.yml` only when Android files, `pubspec` or the launch script change): build the release APK once and open it on an emulator with a `launch_check.sh` script, so a build that crashes on launch (as R8 once caused in Dead Bug) never reaches a phone.
- **Workflow lint** (`workflows.yml`): actionlint over the workflows and their scripts.
- **Claude review** (`claude-review.yml`): Opus 5.5 reviews each PR automatically when it opens, reopens or leaves draft, leaving inline and summary comments; commenting `/review` re-runs it on the latest commit. `claude.yml` answers `@claude` mentions. Both need the `CLAUDE_CODE_OAUTH_TOKEN` secret and the Claude GitHub app on the repo (the owner sets those up).
- Stale runs on the same PR are cancelled (per-PR concurrency) to save Actions minutes.

**On merge to main (deploy gates, in order)**
1. The same checks as above.
2. **Deploy Firestore rules and indexes** (`firebase deploy --only firestore`) only after the rules tests pass.
3. **Build once** (release-signed arm64 + x86_64 APK, cached Gradle with Dead Bug's memory caps), **launch check** on the emulator, then **distribute that same APK** to the `phone` tester group (the owner and partner) through Firebase App Distribution.

**Also carried over**
- **Dependabot** for pub, GitHub Actions (and pip if the importer is Python); Actions pinned to commit SHAs.
- **CodeQL** default setup (Actions, plus Python if the importer is Python), switched on by the owner in repo settings.
- **Nightly backup:** Firestore scheduled backups (managed in Terraform, a few days kept), the counterpart of Dead Bug's nightly Postgres dump. *Builder's call.*
- **Working rules:** feature branches and PRs, never straight to main; read the Claude review before asking to merge; bundle small housekeeping changes into one PR but keep data, sync, rules and deploy changes separate; delete branches after merging; updates reach phones only through App Distribution (never `adb install` over it, which wipes on-phone data).
- **Actions minutes:** a private repo gets 2,000 free minutes a month, and the emulator launch is the expensive part, which is why it runs on PRs only when Android files change. Dead Bug went public partly for unlimited minutes; whether this repo is public is the owner's decision later.

## Left to the builder

Screen layouts beyond the sketches agreed in conversation, widget structure, indexes, CI details, repo layout, and the importer's language. Field names and position encoding were settled in the data model walkthrough.

