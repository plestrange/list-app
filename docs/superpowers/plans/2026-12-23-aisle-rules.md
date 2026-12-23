# Aisle rules (Stage 4, PR 10) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A data file of grocery aisles and their words, plus a pure-Dart matcher that gives an item name's rule aisle. There is no UI; PR 11 uses it for new items' aisles and for catalog suggestions.

**Architecture:**
- `app/assets/aisle_rules.json` lists 10 rule aisles. Each has a frozen key, a display name and its phrases.
- `app/lib/shopping/aisle_rules.dart` parses the file into `AisleRules`. Matching is done in `match(name)`:
  - It splits a name into normalised words.
  - A phrase matches when its words appear consecutively in the name, comparing word forms that ignore plurals.
  - The phrase with the most words wins. Between phrases of equal length, the one matching furthest right wins, because grocery names put the deciding word last ("apple juice", "tortilla chips").

**Tech Stack:** Dart, Flutter's `rootBundle` for loading, `flutter_test`.

**Spec:**
- The main design's "Aisle rules": docs/superpowers/specs/2026-12-18-list-app-design.md.
- Stage 4: docs/superpowers/specs/2026-12-23-stage-4-shopping-design.md (PR table, and "Rule aisles on a list").

## Global Constraints

- **The starter set's aisles, in this order:** Produce, Meat & seafood, Dairy & eggs, Bakery, Frozen, Pantry, Snacks, Beverages, Household, Personal care.
- **Keys, one per aisle in the same order, frozen once shipped** (PR 11a stores them on aisles as `ruleAisle`): `produce`, `meat-seafood`, `dairy-eggs`, `bakery`, `frozen`, `pantry`, `snacks`, `beverages`, `household`, `personal-care`.
- **Matching:**
  - ignores case and plurals;
  - looks at the words of the item, so "red onions" and "Onion, yellow" both match `onion`;
  - if several rules match, the longest wins ("onion powder" → Pantry beats "onion" → Produce).
- **Adding a rule** is a one-line change to the data file plus a new build.
- **The catalog for suggestions is the rules' data**, so phrases are written the way an item should be shown when picked: `eggs`, `paper towels`, `onion powder`, `jalapeños`, `M&M's`. Matching normalises them, so case, plurals and accents in the file don't matter.
- **No UI and no Firestore** in this PR. Nothing in `lib/` uses the matcher yet.

## Review Focus

1. **Accents:** "Jalapeños" or "crème fraîche" matches with or without accents, whether the accent is typed as one character or as a letter plus a combining mark (as some keyboards and pastes do). Tested in Task 1.
2. **Punctuation and quantities in names:** "2 lbs ground beef", "M&Ms", "half-and-half" still match (`ground beef`; `M&M's`; `half and half`). Tested in Task 1.
3. **A word inside another word doesn't match:** "grapefruit" doesn't match `grape`. And "corned beef" goes to Meat, not to Produce by `corn`. Tested in Task 1.
4. **Plural forms that change the ending:** "berries"/"berry", "tomatoes"/"tomato", "peaches"/"peach", "cookies"/"cookie", "leaves"/"leaf". Each matches its other form. Tested in Task 1.
5. **The real file stays sound as it grows:**
   - no phrase in two aisles;
   - no empty phrase;
   - the keys and names exactly as listed above.

   Tested in Task 2, which runs over the shipped asset, so a bad one-line edit fails CI.

---

### Task 1: The matcher

**Files:**
- Create: `app/lib/shopping/aisle_rules.dart`
- Test: `app/test/shopping/aisle_rules_test.dart`

**Interfaces:**
- Produces:
  - `class RuleAisle { final String key; final String name; final List<String> phrases; }`
  - `class AisleRules`:
    - `AisleRules.fromJson(Map<String, Object?> json)`
    - `List<RuleAisle> get aisles` (in file order)
    - `RuleAisle? aisle(String key)`
    - `String? match(String itemName)`, which returns a rule aisle key or null
    - `List<({String phrase, String aisleKey})> get catalog` (every phrase as written, in file order)
  - `static Future<AisleRules> AisleRules.load([AssetBundle? bundle])`, which reads `assets/aisle_rules.json` from `bundle ?? rootBundle`.
  - `List<String> nameWords(String name)`, top-level: the normalised words. It's for matching and suggestions only, **not** the remembered-item key, which `docs/data-model.md` defines separately and which PR 11a builds; so `nameWords` can still change later.
  - `bool sameWord(String a, String b)`, top-level: true when two normalised words match under the plural rule (their word forms intersect).
- **The JSON shape:** `{"version": 1, "aisles": [{"key": "produce", "name": "Produce", "phrases": ["apple", "banana", "onion"]}]}`.
  - `fromJson` checks each field's type explicitly (no bare `as` casts, which would throw `TypeError`). It throws `FormatException` on a missing or mistyped field, a duplicate key, or a phrase that normalises to no words.
  - Each phrase goes through `nameWords`, then its words' plural forms are precomputed, once, in `fromJson`.

- [ ] **Step 1: Write the failing tests** (a small inline fixture, not the real file):

```dart
final rules = AisleRules.fromJson({
  'version': 1,
  'aisles': [
    {'key': 'produce', 'name': 'Produce', 'phrases': [
      'onion', 'apples', 'grape', 'berry', 'tomatoes', 'peach', 'corn',
      'jalapeños', 'strawberries']},
    {'key': 'meat-seafood', 'name': 'Meat & seafood', 'phrases': [
      'ground beef', 'corned beef']},
    {'key': 'dairy-eggs', 'name': 'Dairy & eggs', 'phrases': [
      'crème fraîche', 'half and half', 'milk', 'yogurt']},
    {'key': 'pantry', 'name': 'Pantry', 'phrases': [
      'onion powder', 'bay leaf']},
    {'key': 'snacks', 'name': 'Snacks', 'phrases': [
      'cookies', "M&M's", 'chips']},
    {'key': 'beverages', 'name': 'Beverages', 'phrases': ['juice']},
  ],
});
```

Tests and their assertions:
- `ignores case and plurals`: `match('Red Onions')`, `match('ONION')` → `'produce'`.
- `looks at words, not order or commas`: `match('Onion, yellow')` → `'produce'`.
- `the longest rule wins`: `match('onion powder')` → `'pantry'`; `match('corned beef')` → `'meat-seafood'`.
- `plural endings`:
  - `match('berries')`, `match('tomatoes')`, `match('peaches')` → `'produce'`
  - `match('cookie')` → `'snacks'` (the file says `cookies`)
  - `match('apple')` → `'produce'` (the file says `apples`)
  - `match('bay leaves')` → `'pantry'`
- `a word inside another word doesn't match`: `match('grapefruit')` → null.
- `accents are ignored`:
  - `match('jalapeno')` and `match('Jalapeños')` → `'produce'`
  - `match('creme fraiche')` → `'dairy-eggs'`
  - `match('jalapen\u0303os')` (a decomposed ñ) → `'produce'`
- `punctuation and quantities`:
  - `match('2 lbs ground beef')` → `'meat-seafood'`
  - `match('half-and-half')` → `'dairy-eggs'`
  - `match('M&Ms')` and `match('m&m')` → `'snacks'`
- `between equal-length rules, the rightmost wins`:
  - `match('apple juice')` → `'beverages'`
  - `match('strawberry yogurt')` → `'dairy-eggs'`
  - `match('tortilla chips')` → `'snacks'`
- `no match`: `match('lumber')`, `match('')` and `match('   ')` → null.
- `catalog keeps phrases as written, in order`: `catalog.first` == `(phrase: 'onion', aisleKey: 'produce')`; the catalog contains `(phrase: "M&M's", aisleKey: 'snacks')`; and its length equals the total phrase count.
- `rejects a bad file`: `fromJson` throws `FormatException` for:
  - a duplicate key;
  - a phrase of only punctuation (`'--'`);
  - a non-string item inside `phrases`;
  - `phrases` given as a string.
- `same phrase in two aisles: the first aisle wins`: build a fixture where `'corn'` is in both `produce` and `snacks`; `match('corn')` → `'produce'`. (The real file forbids this, Task 2. The matcher must still be deterministic.)

- [ ] **Step 2: Run to see them fail**

Run: `cd app && flutter test test/shopping/aisle_rules_test.dart`
Expected: FAIL, compile error (`aisle_rules.dart` doesn't exist).

- [ ] **Step 3: Implement `app/lib/shopping/aisle_rules.dart`**

**Normalising** (`nameWords`):
1. Lowercase the name.
2. Delete combining marks (U+0300–U+036F), so a decomposed "ñ" becomes "n".
3. Fold accents with a fixed map of common Latin letters (à á â ä ã å → a, ç → c, è é ê ë → e, ì í î ï → i, ñ → n, ò ó ô ö õ ø → o, ù ú û ü → u, ý ÿ → y, ł → l, œ → oe, æ → ae, ß → ss).
4. Delete apostrophes (`'` and `’`), so "m&m's" → "m&ms".
5. Replace every character that isn't a letter (`\p{L}`, using a `RegExp` with `unicode: true`), a digit or `&` with a space.
6. Split on whitespace and drop empty strings.

**Word forms, ignoring plurals.** Two words match when their form sets intersect. `forms(w)` is `{w}` plus, for a word longer than 3 characters ("m&ms" counts as 4) ending in `s` but not `ss`:
- `w` without the `s`;
- if it ends in `es`, `w` without the `es`;
- if it ends in `ies`, the stem + `y` and the stem + `ie`;
- if it ends in `ves`, the stem + `f` and the stem + `fe`.

Precompute each phrase's form sets once in `fromJson`.

**Matching:**
- A phrase matches when its words match a consecutive run of the name's words, position by position.
- Among matching phrases, the winner is the one with the most words. Ties go to the match that ends furthest right in the name (a phrase found twice counts at its rightmost place), then to the earliest in the file.

Linear over all phrases is fine: a few hundred phrases, and it's run once per added item.

- [ ] **Step 4: Run the tests**

Run: `cd app && flutter test test/shopping/aisle_rules_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add app/lib/shopping/aisle_rules.dart app/test/shopping/aisle_rules_test.dart
git commit -m "feat: aisle rules matcher (words, plurals, accents, longest wins)"
```

### Task 2: The starter rules file

**Files:**
- Create: `app/assets/aisle_rules.json`
- Modify: `app/pubspec.yaml` (add `assets: - assets/aisle_rules.json` under `flutter:`)
- Test: `app/test/shopping/aisle_rules_asset_test.dart`

**Interfaces:**
- Consumes: `AisleRules.load`, `nameWords`, `sameWord`, `aisles`, `match` from Task 1.
- Produces: the asset at `assets/aisle_rules.json`, which PR 11 loads with `AisleRules.load()`.

- [ ] **Step 1: Write the failing tests.** They load the real file through `AisleRules.load()`, after `TestWidgetsFlutterBinding.ensureInitialized()`.
- `keys and names are the starter set, in order`: `[for (a in aisles) (a.key, a.name)]` equals the 10 pairs in Global Constraints.
- `every aisle has at least 20 phrases`.
- `no phrase is in two aisles`:
  - two phrases clash when they have the same number of words and each pair of words matches under the plural rule (`sameWord`), so `apple` and `apples` in different aisles fail;
  - the failure message names the phrase and both aisles.
- `phrases are trimmed and unique within their aisle`: no phrase has leading or trailing spaces, and no two phrases in one aisle clash under `sameWord`.
- `spot checks`, mapping each name to its key:
  - Produce: `bananas`, `red onions`, `Onion, yellow`, `cilantro`, `baby spinach` → produce
  - Pantry: `onion powder`, `olive oil`, `rice` → pantry
  - `milk`, `eggs`, `cheddar cheese` → dairy-eggs
  - `chicken thighs`, `salmon` → meat-seafood
  - `sourdough bread`, `bagels` → bakery
  - `frozen peas`, `ice cream` → frozen
  - `potato chips`, `crackers` → snacks
  - `sparkling water`, `coffee` → beverages
  - `paper towels`, `dish soap` → household
  - `toothpaste`, `shampoo` → personal-care

  The file must contain phrases that make these pass. For example, `frozen peas` must be a Frozen phrase, so it beats `peas` in Produce.

- [ ] **Step 2: Run to see them fail**

Run: `cd app && flutter test test/shopping/aisle_rules_asset_test.dart`
Expected: FAIL (asset not found).

- [ ] **Step 3: Write `app/assets/aisle_rules.json` and register it in `pubspec.yaml`**

Common US grocery items, 20–60 phrases per aisle, each written as it should show when picked (`eggs`, `paper towels`, `bay leaves`). The rightmost-word rule settles most two-word names, so a two-word phrase is needed only where the last word would mislead, such as `onion powder`, `garlic powder`, `frozen peas`, `frozen corn`, `peanut butter`, `chicken broth`, `coconut milk`, `ice cream`, `olive oil` and `dish soap` (if `soap` is in Personal care). If the clash test fires on unrelated words (the plural rule's extra forms, like "limes" → "lim"), reword a phrase rather than change the rule. Herbs that are also sweets (`mint`) go in Produce; `mints` in Snacks would clash under `sameWord`, so leave it out.

- [ ] **Step 4: Run the whole suite**

Run: `cd app && flutter analyze && flutter test && flutter test --platform chrome test/shopping`
Expected: no analyzer issues, and every test passes on the VM and on Chrome. CI also runs Chrome, which shows the asset loads on the web.

- [ ] **Step 5: Commit**

```bash
git add app/assets/aisle_rules.json app/pubspec.yaml app/test/shopping/aisle_rules_asset_test.dart
git commit -m "feat: starter aisle rules for ten grocery aisles"
```
