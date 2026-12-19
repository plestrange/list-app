# List app: design

Date: 2026-12-18 · Status: draft for review

## Intent

One app, on Android and the web, that replaces both Google Keep and AnyList for two people who share a household. The owner wants to control the app and change it as their needs change. Specifically:

- **From Keep:** quick notes and checklists. Keep's weak points: cards can't be sorted or grouped, a card's type can't change after it's created, and the owner doesn't like how it looks.
- **From AnyList:** the shopping list, with aisles, store tags and remembered items, and later recipes. AnyList's weak points: the owner dislikes its look, and sharing with a second person needs a paid plan.
- **Look:** Dead Bug's look (the owner's other app, `../deadbug`), which the owner likes.

Success: both phones use this app for the weekly grocery list, the owner's notes live here, and Keep and AnyList are no longer opened.

## Users

- **The owner and their partner**, both on Android, both signed in with Google.
- Both edit the shared grocery list during the week, sometimes at the same time, and sometimes in a store with poor signal.
- Each person has private cards and lists that the other never sees unless they're shared.
- **On the web (added 2026-12-18):** mostly the owner on a laptop, the partner now and then. Used to edit a shopping list or a note, and (once recipes exist) to type recipes in.

## Goals (first version)

1. **Folders.** One level, simple categories. Each card or list lives in exactly one folder. The order is set by dragging. Each folder also has a sort option: manual (default), recently edited, A–Z.
2. **Cards.** A title plus a stack of sections, each either **text** or a **checklist**. Sections can be added, reordered and removed freely, so there are no card types to choose or convert. Typical use: woodworking project plans that mix notes and TODOs.
3. **Shopping lists**, a separate kind of item from cards:
   - Items are grouped by **aisle** (Produce, Dairy, …) under headings.
   - Each item can carry **zero or more store tags** (milk: Costco, Safeway).
   - A **store filter** at the top: All, or one store. Filtering shows items tagged with that store **plus untagged items**, so nothing gets missed because it was never tagged. The filter only offers stores used in this list.
   - **Aisle order:** each list has a default aisle order, used in the All view. Each store can have its own aisle order, used when filtered to that store. A new store starts with a copy of the default.
   - **Remembered items:** typing suggests past items. Picking one restores its aisle and store tags.
   - **Item note:** one optional line of free text shown under the item ("2 cans, for chili", "Tillamook only"). No quantity field.
   - There can be several shopping lists (Grocery, Hardware), because they barely overlap and the owner doesn't want to filter just to find things.
4. **Sharing** of an individual card or shopping list with the partner. Edits appear on the other phone within seconds when online, and edits made offline merge when signal returns.
5. **Keep import:** a one-off import of the owner's Google Takeout export of Keep into a folder named **Imported**.
6. **Dead Bug's look** (see below).
7. **A web version** (added 2026-12-18) with the same features as the phone, from the same Flutter code, hosted on Firebase Hosting. Sign-in is a Google popup; the same members allowlist applies. Every feature from stage 2 on is built and checked on both. It caches what's been opened and syncs when back online, but it isn't held to the phone's "works in a store with no signal" standard. Layout: a centred column like Dead Bug's web build; a wider desktop layout can come later if it feels cramped.

## Second round (not in the first version)

In the order the owner is likely to want them:

1. **Store search links.** Each store has an optional search link pattern (Home Depot `https://www.homedepot.com/s/{item}`, Lowe's `https://www.lowes.com/search?searchTerm={item}`). Shopping items get a small button for each linked store. Tapping it opens the search, in the store's Android app if it accepts web links, otherwise in the browser. The purpose is to find the item's aisle in the store. Before building, check on the phone whether the Home Depot and Lowe's apps open these links.
2. **Recipes**, a third kind of item: ingredients with parsed amount, unit and name; steps; **½× / 1× / 2×** scaling; the screen stays on while a recipe is open; **Add ingredients to shopping list**, where you pick which ingredients and each one's scaled amount goes into the item note ("3 cups, for bread").
3. **Send to shopping list** from any checklist item in a card (e.g. pocket screws from a project plan go to Hardware in their remembered aisle; the card item stays).

## Non-goals

- iPhone, and a laptop app (macOS/Windows). The browser covers the laptop.
- Quantities as a field, reminders, images, drawings and voice notes on cards, and colours on cards.
- Real-time editing of the same text section by two people at once with characters merging. If both edit the same text section, the last save wins (see Sync).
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

## Data model (proposed: builder's calls unless noted)

**Household.** One household holds the owner and partner. Stores, aisles, per-store aisle orders and remembered items belong to the household, so both people see the same tags and the same aisle order on a shared list. *Builder's call: otherwise a shared list would show tags only one person defined.*

Firestore layout (sketch):

```
users/{uid}                      name, email, householdId
households/{hid}                 memberUids[]
  stores/{storeId}               name, aisleOrder[] (aisleIds; empty = use list default), searchUrl (round 2)
  aisles/{aisleId}               name
  rememberedItems/{key}          name, aisleId, storeIds[], lastUsed
folders/{folderId}               ownerUid, name, position, sortMode
items/{itemId}                   kind: card|shopping, ownerUid, sharedWith[uid], title,
                                 folderPos{uid: {folderId, position}}, updatedAt, deletedAt
  sections/{sectionId}           (cards) type: text|checklist, position, text | (entries below)
    entries/{entryId}            (checklist) text, checked, position
  shoppingEntries/{entryId}      (shopping) name, aisleId, storeIds[], note, checked, position, checkedAt
  (shopping lists also carry defaultAisleOrder[] on the item document)
```

- **Folders are personal.** A shared item sits in a different folder for each person (`folderPos` keyed by user). The owner's folder layout never changes the partner's.
- **Each checklist and shopping entry is its own document**, so two people checking off different items never overwrite each other. Firestore merges at the document level; within a single document the last write wins.
- **Text sections** are one document each. If both people edit the same text section at the same moment, the last save wins. This is acceptable because text sections are rarely shared and rarely edited at the same time.
- **Device-made IDs and `updatedAt` everywhere**, so offline-created items keep their identity when they sync.
- **Security rules:** an item can be read and written by `ownerUid` and anyone in `sharedWith`; household data by its members; folders by their owner only. Rules need tests (the Firestore emulator).
- **Member allowlist (from the PR #3 review, 2026-12-18):** any Google account can sign in, and the API key can be copied out of the APK, so neither keeps strangers out. Every rule that allows anything also requires the signed-in account to have a document at `members/{uid}`. The owner adds those by hand in the Firebase console (theirs after first sign-in, the partner's in stage 5; steps in the roadmap); no rule lets anyone write to `members/`, and the list stays out of the public repo. A signed-in stranger sees a short "This account isn't set up for Lists" screen and nothing else.
- Indexes, exact field names and how positions are stored (fractional ordering vs integers) are the builder's choice.

## Behaviour details (builder's calls, shown to the owner for review)

- **Checked items** move to the bottom everywhere (owner's decision). In a card's checklist section, they drop to the bottom of that section with a strikethrough; unchecking puts the item back among the unchecked ones. In shopping lists, they drop into a collapsed "Checked (n)" group at the bottom; **Clear checked** deletes them from the list, but they stay in remembered items.
- **Adding to a shopping list:** a single input at the top or bottom with suggestions from remembered items. A new item's aisle comes from, in order: (1) the household's remembered item, (2) the **aisle rules** below, (3) **Other**. Once you give an item an aisle, it's remembered from then on.

### Aisle rules (owner's request)

Common grocery items are put in the right aisle automatically; fruits and vegetables, for example, always land in **Produce**. The rules grow over time.

- Rules ship with the app as a data file in the repo (e.g. `app/assets/aisle_rules.json`): a list of aisles, each with the words that belong to it (`Produce: apple, banana, onion, cilantro, …`). The starter set covers the common aisles: Produce, Meat & seafood, Dairy & eggs, Bakery, Frozen, Pantry, Snacks, Beverages, Household, Personal care. Adding a rule is a one-line change to that file and a new build.
- Matching ignores case and plurals, and looks at the words of the item, so "red onions" and "Onion, yellow" both match `onion`. If several rules match, the longest wins ("onion powder" → Pantry beats "onion" → Produce).
- What you choose always beats a rule: once you move an item to another aisle, that's remembered for the household and the rule no longer applies to it.
- The rule aisles are the household's starting aisles. You can rename, add or reorder aisles as usual; a rule pointing at an aisle you deleted falls back to Other.
- Developing the rules over time: items that ended up in Other, or that someone moved away from a rule's aisle, are good candidates for new rules. A small "items in Other" view in settings makes them easy to spot. *Builder's call.*
- **Deleting** a card, list, folder or entry shows an undo snackbar. Deleted cards and lists go to a **Trash** view for 30 days (soft delete via `deletedAt`). Deleting a folder moves its contents to an "Unfiled" area, never deletes them.
- **Sharing flow:** the owner shares a card or list by choosing the partner, who is already in the household. The household is set up once: the owner invites the partner by Google email, and the partner joins on first sign-in. Unsharing removes the item from the partner's phone.
- **Search:** one search box across titles and text of all your items (done on the phone over the cached data; the volume is small).
- **Theme:** follows the phone's light or dark setting.
- **Offline:** everything works offline, including creating items. A small "not synced yet" mark on the home screen while writes are pending, like Dead Bug's pending-upload colour.

## Keep import

- Input: the owner's Google Takeout export of Keep (a folder of one JSON file per note, plus HTML and attachments).
- A one-off script run on the laptop that writes to Firestore as the owner. Builder's choice of language (the owner is comfortable with Python). Not a feature in the app.
- Each Keep note becomes a card in the **Imported** folder: the title becomes the title, text becomes a text section, and a checklist becomes a checklist section with its checked state kept.
- Keep's creation and edit times become `updatedAt` so "recently edited" sorting is meaningful.
- Images, drawings, audio, reminders and colours are dropped. The script prints a count of what it dropped, for each note.
- **Only active notes are imported** (owner's decision). Archived and trashed notes are skipped. Pinned notes come in as normal cards. Labels are ignored (the owner doesn't use them), and everything goes into Imported.
- The script can be re-run safely (it skips notes it already imported, keyed by Keep's note ID).

## Testing

- Firestore security rules tested against the emulator: the partner can't see unshared items, can't see the owner's folders, and can edit shared ones.
- Unit tests for aisle rules (plurals, multi-word items, longest match wins, your choice beats a rule), the store filter (tagged + untagged), aisle ordering (store order falling back to list default), remembered-item suggestions, and section reordering.
- The Keep importer tested on a small sample export, including a checklist note and a note with an image.
- A manual check on two phones before switching: both edit the Grocery list at once, one in airplane mode, then reconnect. Nothing is lost.

## Quality checks, deploy gates and reviews (owner's request: same as Dead Bug)

Copy Dead Bug's setup (`../deadbug/.github/`), adapted for Firestore instead of an API. Nothing reaches the phones without passing every gate.

**On every pull request**
- **App checks** (`app.yml`): `flutter analyze` with Dead Bug's strict analyzer settings (`strict-casts`, `strict-inference`, `strict-raw-types`) and `flutter test`.
- **Firestore rules tests** against the Firestore emulator. This takes the place of Dead Bug's API tests: the rules are this app's only server-side code, and they're what keeps private cards private.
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

Screen layouts beyond the sketches agreed in conversation, widget structure, Firestore field names and indexes, position encoding, CI details, repo layout, and the importer's language.

