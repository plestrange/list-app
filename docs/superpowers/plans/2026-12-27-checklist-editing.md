# Checklist Editing (PRs 9d and 9e) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add, edit, indent, tick and drag checklist items right in a note's formatted view, without seeing Markdown.

**Architecture:**
- Pure functions take the note's text and a task index and return new text. They never touch widgets or saving.
- `ChecklistEditor` (a `ChangeNotifier`) holds what's being edited. A blank new item lives only in the editor until it has text.
- `NoteScreen` gives the editor its text and saves through the path it has now. `ChecklistRunView` draws the rows.
- For dragging (PR 9e), the note's body becomes one `CustomScrollView`, and each checklist's open items a `SliverReorderableList`.

**Tech Stack:** Flutter 3.47.7, flutter_markdown_plus, markdown. No new dependencies.

**Spec:** [2026-12-27-checklist-editing-design.md](../specs/2026-12-27-checklist-editing-design.md). Read it with this plan; behaviour isn't repeated here.

**PRs:** Tasks 1–5 are PR 9d (branch `feat/checklist-editing`). Tasks 6–7 are PR 9e (branch `feat/checklist-dragging`, from main after 9d merges).

## Global Constraints

- No change to stored data, sync or Firestore rules. All saves go through `_saveBody` in `note_screen.dart`.
- Lines an action doesn't concern stay the same, character for character.
- "Task index" always means the numbering of `scanTasks` over the whole body. "Open part" means an unticked item, or a ticked one with an unticked item somewhere under it.
- Copy, verbatim: `Add item`, `Outdent`, `Indent`, `Done`, `Checklist`, `Reorder`; `✓ N checked`, `Show checked` and `Hide checked` stay.
- While an item is being edited, text flows only from the field to the note, never back, so the keyboard's half-typed word is never disturbed.
- Every task ends with `dart format lib test`, `flutter analyze` and `flutter test` clean (run in `app/`). Each PR also passes `flutter test --platform chrome` (whole, never sharded) and `flutter build web --release`.
- Never install a build on the owner's phone. An emulator is fine.

## Review Focus

1. **Ticking, tapping or dragging another item while a blank new item is open:** the blank one goes and the right line changes, though every index after it has shifted. (Tasks 3, 7)
2. **Backspace on a phone keyboard in an empty item:** phone keyboards often send no key event for it, and it must still remove the item. (Task 3)
3. **An item cleared, then the note closed straight away:** no blank `- [ ] ` line is left in the saved note. (Task 4)
4. **A long item, or text at double size on a 320 px screen:** the item wraps while shown and while edited, and nothing overflows. (Tasks 4, 7)
5. **A note with Windows line ends (`\r\n`):** items edit normally, and each line keeps its ending. (Task 2)

---

## PR 9d: adding, editing and sub-items

### Task 1: Checklists with sub-items show and tick as checklists

**Files:**
- Modify: `app/lib/notes/markdown_tasks.dart`, `app/lib/notes/checklist_run_view.dart`, `app/lib/notes/note_screen.dart`, `app/lib/home/note_preview.dart`
- Create: `app/lib/notes/checklist_edit.dart`
- Test: `app/test/notes/markdown_tasks_test.dart`, `app/test/notes/checklist_edit_test.dart` (new), `app/test/notes/note_screen_test.dart`, `app/test/home/note_preview_test.dart`

**Interfaces — Produces:**
- `ChecklistRun(items, lines, depths)`: `final List<int> depths` (0 = top level), and by position in `items`:
  - `bool isOpen(int at)`: in the open part
  - `List<int> get open`
  - `List<({int at, bool label})> get folded`: in text order, every item outside the open part, plus a `label: true` row for each open-part item with one of those under it
  - `int get checkedCount`: `folded` rows that aren't labels
- `checklist_edit.dart`: `String tickItem(String body, int index)`

**How nesting is read** (checked against the `markdown` package on 2026-12-27). A line's indent is its leading whitespace in columns, with tabs going to the next multiple of 4. Its content column is indent + marker + the spaces before the box. Going down the run with a stack, pop while the line's indent is less than the top's content column; the depth is the stack's size. If the indent is more than the parent's content column + 3, Markdown draws no box there, so the whole block stays a `MarkdownSegment` as today.

- [ ] **Step 1: Write the failing tests**

`markdown_tasks_test.dart`; replace `a checklist with a sub-task stays Markdown`:

```dart
test('sub-items join the run at the depth Markdown draws', () {
  for (final (body, depths) in [
    ('- [ ] a\n  - [x] b\n- [ ] c', [0, 1, 0]),
    ('- [ ] a\n - [ ] b', [0, 0]),
    ('- [ ] a\n    - [ ] b\n  - [ ] c', [0, 1, 1]),
    ('- [ ] a\n\t- [ ] b\n\t\t- [ ] c', [0, 1, 2]),
    ('-   [ ] a\n  - [ ] b', [0, 0]),
    ('- [ ] a\n   - [ ] b\n    - [ ] c', [0, 1, 1]),
  ]) {
    expect((splitForView(body).single as ChecklistRun).depths, depths, reason: body);
  }
});
test('a sub-item indented too far to be drawn keeps the block Markdown', () {
  staysMarkdown('- [ ] a\n      - [ ] b', [0, 1]);
});
test('an indented first line keeps the block Markdown', () {
  staysMarkdown('  - [ ] a\n  - [ ] b', [0, 1]);
});
test('open and folded rows', () {
  final run = splitForView(
    '- [ ] a\n  - [x] b\n  - [ ] c\n- [x] d\n  - [x] e\n- [x] f\n  - [ ] g',
  ).single as ChecklistRun;
  expect(run.open, [0, 2, 5, 6]);
  expect(run.folded, [
    (at: 0, label: true), (at: 1, label: false),
    (at: 3, label: false), (at: 4, label: false),
  ]);
  expect(run.checkedCount, 3);
});
```

`checklist_edit_test.dart`:

```dart
test('ticking takes sub-items along; unticking takes them and the parents', () {
  const open = '- [ ] a\n  - [ ] b\n    - [x] c\n- [ ] d';
  const done = '- [x] a\n  - [x] b\n    - [x] c\n- [ ] d';
  expect(tickItem(open, 0), done);
  expect(tickItem(done, 0), '- [ ] a\n  - [ ] b\n    - [ ] c\n- [ ] d');
  expect(tickItem('- [x] a\n  - [x] b\n  - [x] c', 1), '- [ ] a\n  - [ ] b\n  - [x] c');
  expect(tickItem('- [ ] a\n  - [ ] b', 1), '- [ ] a\n  - [x] b');
});
test('a task outside a checklist run only flips its own box', () {
  expect(tickItem('1. [ ] a\n   - [ ] b', 0), '1. [x] a\n   - [ ] b');
});
```

`note_screen_test.dart`; replace `a checklist with a sub-task keeps its shape…` with these (using `openNote`):
- `a ticked sub-item folds under its parent's name`: body `- [ ] Party\n  - [x] cake\n- [ ] games` → boxes `[false, false]`, `✓ 1 checked`. Open the fold → boxes `[false, false, true]`, `Party` found twice, the second muted and not struck through.
- `a sub-item is drawn further right than its parent`: compare `getTopLeft(...).dx` of the two texts.
- `ticking a parent folds the whole group`: saved body has both boxes ticked; `✓ 2 checked`.

`note_preview_test.dart`: `- [ ] Party\n  - [x] cake` → `☐ Party\n+ 1 checked`; `- [x] a\n  - [ ] b` → `☑ a\n☐ b`.

- [ ] **Step 2: Run** `flutter test test/notes test/home`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement.** In the run view each level adds 24 px on the left. A ticked item in the open part uses the fold's greyed, struck-through style. `_toggleTask` calls `tickItem`.
- [ ] **Step 4: Run** the same. Expected: PASS.
- [ ] **Step 5: Commit** `feat: checklists with sub-items fold like the rest`, with this plan and the doc edits.

---

### Task 2: Changing the text: add, split, remove, indent, outdent

**Files:**
- Modify: `app/lib/notes/checklist_edit.dart`
- Test: `app/test/notes/checklist_edit_test.dart`

**Interfaces — Produces** (`index` in, and in the result, is a task index; the result's is the item to edit next):

```dart
typedef ItemEdit = ({String body, int index});
String itemText(String body, int index);                       // without a trailing \r
String setItemText(String body, int index, String text);       // keeps a trailing \r
ItemEdit addItem(String body, int index);                      // blank, top level, end of index's checklist
ItemEdit splitItem(String body, int index, String before, String after);
({String body, int? index}) removeItem(String body, int index); // index: the open item above, or null
ItemEdit? indentItem(String body, int index);                  // null = not possible
ItemEdit? outdentItem(String body, int index);
```

**Algorithm.** Each function works on the run as a list of (line, depth), changes order and depths, then writes the lines back over the run. When writing back, a line keeps its own indent if, after the lines above it, that indent still gives its intended depth. Otherwise, and for new lines, use the first of these that gives the intended depth: the previous sibling's indent, the next sibling's, the parent's content column (0 at top level). A line's sub-items are checked the same way. New lines copy the marker and line ending of the item they came from.

**Where things go:**
- `splitItem`: with `before` empty and `after` not, a blank item goes above and `index` is the blank one. Otherwise the new item holds `after`: the first sub-item if the item has open sub-items, else the next sibling, after the item's whole group.
- `indentItem`: the new parent is the nearest open-part sibling above. The group moves to the end of that parent's group.
- `outdentItem`: the group moves to just after its old parent's group.

- [ ] **Step 1: Write the failing tests**, each asserting the whole result:

```dart
test('addItem goes last, after ticked items, at the top level', () {
  expect(addItem('- [ ] a\n  - [ ] b\n- [x] c\n\nText', 0),
      (body: '- [ ] a\n  - [ ] b\n- [x] c\n- [ ] \n\nText', index: 3));
});
test('splitItem', () {
  expect(splitItem('- [ ] ab\n- [ ] c', 0, 'a', 'b'), (body: '- [ ] a\n- [ ] b\n- [ ] c', index: 1));
  expect(splitItem('- [ ] a', 0, '', 'a'), (body: '- [ ] \n- [ ] a', index: 0));
  // Open sub-items stay with their parent; the new one matches their indent.
  expect(splitItem('- [ ] a\n    - [ ] b', 0, 'a', ''), (body: '- [ ] a\n    - [ ] \n    - [ ] b', index: 1));
  // Only ticked sub-items: a sibling, after the group.
  expect(splitItem('- [ ] a\n  - [x] b', 0, 'a', 'c'), (body: '- [ ] a\n  - [x] b\n- [ ] c', index: 2));
  expect(splitItem('* [ ] a', 0, 'a', 'b'), (body: '* [ ] a\n* [ ] b', index: 1));
});
test('removeItem moves sub-items out a level', () {
  expect(removeItem('- [ ] a\n- [ ] \n  - [ ] c', 1), (body: '- [ ] a\n- [ ] c', index: 0));
  expect(removeItem('- [ ] ', 0), (body: '', index: null));
  expect(removeItem('- [ ] a\n- [x] x\n- [ ] ', 2), (body: '- [ ] a\n- [x] x', index: 0));
});
test('indentItem', () {
  expect(indentItem('- [ ] a\n- [ ] b\n  - [ ] c', 1), (body: '- [ ] a\n  - [ ] b\n    - [ ] c', index: 1));
  // Goes under the item above it on screen, not the ticked one between.
  expect(indentItem('- [ ] a\n- [x] x\n- [ ] b', 2), (body: '- [ ] a\n  - [ ] b\n- [x] x', index: 1));
  expect(indentItem('- [ ] a\n    - [ ] b\n- [ ] c', 2), (body: '- [ ] a\n    - [ ] b\n    - [ ] c', index: 2));
  expect(indentItem('- [ ] a', 0), null);
  expect(indentItem('- [ ] a\n  - [ ] b', 1), null);
  expect(indentItem('- [x] x\n- [ ] a', 1), null);
});
test('outdentItem leaves the siblings below with their parent', () {
  expect(outdentItem('- [ ] a\n  - [ ] b\n  - [ ] c', 1), (body: '- [ ] a\n  - [ ] c\n- [ ] b', index: 2));
  expect(outdentItem('- [ ] a', 0), null);
});
test('two checklists: only the one named changes', () {
  expect(addItem('- [ ] a\n\nText\n\n- [ ] b', 0), (body: '- [ ] a\n- [ ] \n\nText\n\n- [ ] b', index: 1));
});
test(r'\r\n endings are kept', () {
  expect(itemText('- [ ] a\r\n- [ ] b', 0), 'a');
  expect(setItemText('- [ ] a\r\n- [ ] b', 0, 'z'), '- [ ] z\r\n- [ ] b');
  expect(splitItem('- [ ] ab\r\n- [ ] c\r\n', 0, 'a', 'b').body, '- [ ] a\r\n- [ ] b\r\n- [ ] c\r\n');
});
```

Also `every edit leaves the run a run`: for each body above and each index, every non-null result parses back to one `ChecklistRun` per original run with the expected item count.

- [ ] **Step 2: Run** `flutter test test/notes/checklist_edit_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.** `scanTasks` keeps `\r` in a task's text; leave that and handle it here. For a run whose last line has no ending, a line added after it takes the ending between the run's lines.
- [ ] **Step 4: Run** the same. Expected: PASS.
- [ ] **Step 5: Commit** `feat: checklist edits as plain text changes`.

---

### Task 3: The editor's state

**Files:**
- Create: `app/lib/notes/checklist_editor.dart`
- Test: `app/test/notes/checklist_editor_test.dart`

**Interfaces**
- Consumes: Tasks 1 and 2.
- Produces:

```dart
class ChecklistEditor extends ChangeNotifier {
  ChecklistEditor({
    required String Function() read,
    required void Function(String body, {required bool now}) write, // now: save at once
  });
  String get shown;      // the note's text, plus the blank new item if there is one
  int? get editing;      // task index within [shown]
  final TextEditingController field;
  final FocusNode focus;
  final GlobalKey fieldKey; // one field, moved between rows, so the keyboard stays up
  bool get canIndent;
  bool get canOutdent;
  void edit(int index);          // cursor at the end
  void add(int index);           // + Add item on index's checklist
  void open(String body, int index); // start on an item of a changed text (Task 5)
  void enter();
  void indent();
  void outdent();
  void tick(int index);
  void finish();                 // Done; removes a blank item
  void reset();                  // the note's text was replaced: stop, write nothing
}
```

Rules the tests pin:
- **Blank new item:** kept as a private overlay text, written with `now: false` on its first character. Indent, outdent and Backspace change only the overlay.
- **Indexes passed in** refer to `shown`. `edit`, `add` and `tick` first finish the current edit, then subtract 1 from an index that came after a removed blank line.
- **Backspace:** `field.text` always starts with one space, the guard, which isn't part of the item. (A space, because keyboards still capitalise the first letter after it.) When the guard is deleted: a blank item is removed and the item above is edited, cursor at its end; an item with text just gets the guard back. The cursor can't sit before the guard.
- **Line breaks in the field:** one typed `\n` is Enter. Anything longer is a paste: each line becomes an item, a leading bullet or number and box are dropped, and blank lines are skipped.
- **Losing focus** finishes. **Enter in the fold** finishes.

- [ ] **Step 1: Write the failing tests.** A helper holds a body string and records writes as `(body, now)`; typing is simulated by setting `field.value`.

| Test | Start → action → expected |
|---|---|
| `a new item is written once it has text` | `- [ ] a` → `add(0)` → no writes, `shown` `- [ ] a\n- [ ] `; type `b` → one write `('- [ ] a\n- [ ] b', false)` |
| `leaving a new item blank writes nothing` | `add(0)`, `finish()` → no writes, `editing` null |
| `Enter twice adds then finishes` | type `b`, `enter()` → `editing` 2; `enter()` → `editing` null, body `- [ ] a\n- [ ] b` |
| `Enter on a blank sub-item moves it out` | `- [ ] a\n  - [ ] b`, `edit(1)`, `enter()`, `enter()` → `shown` `- [ ] a\n  - [ ] b\n- [ ] `, still editing |
| `Enter in the middle splits at the cursor` | `ab`, cursor after `a` → `- [ ] a\n- [ ] b`, `now: true`, cursor at the start of `b` |
| `deleting the guard removes a blank item` | `add(0)`, set text to `''` → editing 0, cursor at the end of `a`, no writes |
| `deleting the guard before text keeps the text` | `edit(0)`, set text to `a` → body unchanged, field text ` a` |
| `clearing an item then finishing removes its line` | `- [ ] a\n- [ ] b`, clear `a`, `finish()` → `- [ ] b` |
| `ticking a later item while a blank one is open ticks the right one` | `- [ ] a\n  - [ ] b\n- [ ] c`, `edit(0)`, `enter()`, `tick(3)` → `- [ ] a\n  - [ ] b\n- [x] c` |
| `pasting lines makes items` | blank item, paste `- [ ] x\n* y\n\n3. z\n` → items `x`, `y`, `z`, editing `z` |
| `indenting a blank new item writes nothing until typed` | `add(0)`, `indent()`, type `b` → `- [ ] a\n  - [ ] b` |
| `reset stops without writing` | mid-edit, body replaced, `reset()` → `editing` null, no writes |
| `losing focus with a blank item writes nothing` | needs `testWidgets` with a `TextField` on `field`/`focus` |

- [ ] **Step 2: Run** `flutter test test/notes/checklist_editor_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.** Changes the editor makes to `field` itself must not re-enter its listener as typing.
- [ ] **Step 4: Run** the same. Expected: PASS.
- [ ] **Step 5: Commit** `feat: checklist editor state`.

---

### Task 4: Editing in the note

**Files:**
- Modify: `app/lib/notes/checklist_run_view.dart`, `app/lib/notes/note_screen.dart`
- Create: `app/lib/notes/item_bar.dart`
- Test: `app/test/notes/note_screen_test.dart`

**Interfaces**
- Consumes: `ChecklistEditor` (Task 3).
- Produces: `ChecklistRunView({required ChecklistRun run, required ChecklistEditor editor, required Widget Function(String, TextStyle?) markdownBuilder})`; `ItemBar({required ChecklistEditor editor})`; `static const NoteScreen.itemFieldKey = ValueKey('note-item')`, on a wrapper around the field, since `fieldKey` is on the field itself.

**Wiring:**
- `_formatted` draws `splitForView(_checklist.shown)`. `write` sets `_body.text`, and with `now` also calls `_saveBody()`.
- `_loadServer` and `_loadDraft` call `reset()` after setting the text. `dispose` calls `finish()` before `_saveNow()`; so do `_setEditing` and `_delete`. The app going to the background only saves, so editing continues on return.
- **The field:** `maxLines: null`, `keyboardType: TextInputType.text`, `textInputAction: TextInputAction.next`, sentence capitals, no border. `onEditingComplete` calls `enter()`, which stops Flutter moving the focus. `onTapOutside: (_) {}`, or the web would end editing before the tap is handled. Tab and Shift+Tab indent and outdent through `CallbackShortcuts`, and never leave the field.
- **`ItemBar`** sits under the scrolling body whenever `editing != null`, inside a `TextFieldTapRegion`: Outdent and Indent (disabled by `canOutdent`/`canIndent`), and Done on the right.
- **Taps:** an item's text edits it. The background finishes if editing, otherwise opens the raw text.

- [ ] **Step 1: Write the failing tests**
  - `+ Add item: typing and Enter add items one after another`: from `- [ ] a`, tap `Add item`, enter ` b`, send `TextInputAction.next`, enter ` c`, tap Done, wait → saved `- [ ] a\n- [ ] b\n- [ ] c`; raw body field never shown.
  - `+ Add item shows on a list that is all ticked`, above the `✓` row.
  - `tapping an item edits it in place`: the item field shows ` milk`; the saved body changes after `bodyPause`.
  - `Indent and Outdent save at once and show the level`, and both are disabled where they should be.
  - `Tab and Shift+Tab indent and outdent`, focus staying in the item.
  - `tapping outside while editing only stops editing`: a paragraph below is tapped once → no raw editor; twice → raw editor.
  - `ticking another item while editing keeps both changes`.
  - `an item inside the fold can be edited`.
  - `a link in an item opens without editing it` (add if there's no such test).
  - `clearing an item and closing the note leaves no blank line`.
  - `a remote save mid-edit ends editing and shows the new text`: with nothing unsaved. Then with unsaved typing: editing goes on, and the typed text ends in the conflicted copy (follow the existing `_Refusing` tests).
  - `a waiting draft loaded mid-edit ends editing` (follow the existing `DraftPending` test).
  - `a long item wraps, shown and edited`: 320 px wide, text scale 2, a 120-character item; no overflow exception, bar included.
- [ ] **Step 2: Run** `flutter test test/notes/note_screen_test.dart`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement.** Existing tests that tap an item's text to reach the raw editor use the Edit button instead.
- [ ] **Step 4: Run** `flutter test`, then `flutter test --platform chrome`. Expected: all pass.
- [ ] **Step 5: Commit** `feat: add, edit and indent checklist items in place`.

---

### Task 5: The Checklist button, and Enter in the raw text

**Files:**
- Create: `app/lib/notes/raw_checklist.dart`
- Modify: `app/lib/notes/note_screen.dart`
- Test: `app/test/notes/raw_checklist_test.dart`, `app/test/notes/note_screen_test.dart`

**Interfaces — Produces:**
- `({String body, int? index, int cursor}) startChecklist(String body, int offset)`: `index` is set when the line is now in a checklist that can be edited in place. Otherwise the raw editor stays, with the cursor at `cursor`, the end of the line.
- `class ChecklistEnterFormatter extends TextInputFormatter`

**`startChecklist`, on the line holding `offset`:** already a task → text unchanged. In fenced code → text unchanged, no index. Otherwise add `[ ]` after a bullet, number or quote marks, or replace leading spaces with `- [ ] `. If the line isn't then in a `ChecklistRun` and had no marker of its own, add a blank line before and/or after, whichever makes it one.

- [ ] **Step 1: Write the failing tests**

```dart
test('startChecklist', () {
  expect(startChecklist('', 0), (body: '- [ ] ', index: 0, cursor: 6));
  expect(startChecklist('Plan\nmilk\nAfter', 7), (body: 'Plan\n- [ ] milk\n\nAfter', index: 0, cursor: 15));
  expect(startChecklist('- apple\nmilk', 10), (body: '- apple\n\n- [ ] milk', index: 0, cursor: 19));
  expect(startChecklist('- apple\n- pear', 14), (body: '- apple\n- [ ] pear', index: null, cursor: 18));
  expect(startChecklist('- [ ] a\nmilk', 12), (body: '- [ ] a\n- [ ] milk', index: 1, cursor: 18));
  expect(startChecklist('1. boil', 7), (body: '1. [ ] boil', index: null, cursor: 11));
  expect(startChecklist('> hi', 4), (body: '> - [ ] hi', index: null, cursor: 10));
  expect(startChecklist('```\nx\n```', 5), (body: '```\nx\n```', index: null, cursor: 5));
  expect(startChecklist('- [x] a', 7), (body: '- [x] a', index: 0, cursor: 7));
});
```

Formatter tests, old text → text after a `\n` typed at the cursor:
- `  - [x] a|` → `  - [x] a\n  - [ ] |`
- `- [ ] a\n- [ ] |` → `- [ ] a\n|`
- Unchanged from a plain newline: cursor mid-line, a plain bullet, a numbered task, a task in fenced code, a paste containing `\n`.

Note screen:
- `Checklist on a new note opens a blank item with no Markdown showing`: tap Checklist, type ` milk`, Enter, type ` eggs`, Done, wait → saved `- [ ] milk\n- [ ] eggs`; the raw field is gone after the first tap.
- `Checklist then leaving it blank changes nothing`: nothing is saved.
- `Checklist in a mixed list adds the box and stays in the raw text`.

- [ ] **Step 2: Run** both files. Expected: FAIL.
- [ ] **Step 3: Implement.** A bar with one `Checklist` button sits under the raw editor, in a `TextFieldTapRegion`. With an index, it leaves raw mode and calls `_checklist.open(body, index)`, which keeps a blank item as the overlay (added blank lines included) and otherwise writes at once.
- [ ] **Step 4: Run** `flutter analyze`, `flutter test`, `flutter test --platform chrome`, `flutter build web --release`. Expected: all pass.
- [ ] **Step 5: Commit** `feat: start a checklist without typing Markdown`.
- [ ] **Step 6: Try it with a real phone keyboard.** Write a throwaway `app/test/zz_harness.dart` that runs `NoteScreen` on a fake database, and run it on the `Medium_Phone_API_37.0` emulator with `flutter run -d <emulator id> -t test/zz_harness.dart`. With the on-screen keyboard check: Backspace in a blank item removes it; Enter adds one and the keyboard stays up; the first letter is a capital; autocorrect doesn't double or drop letters; several lines paste as items. Delete the harness. Fix any failure with a test first.
- [ ] **Step 7: Show the owner** renders in `tmp/`: a list with sub-items, one being edited, the fold open; phone size and wide (`TargetPlatformVariant.only(TargetPlatform.macOS)`).
- [ ] **Step 8: Finish PR 9d.** Local review rounds on Opus until clean (at most 3), push once, open the PR, wait with `gh event listen`, merge when CI and the review are clean, delete the branch. The owner then tries it on a real note.

---

## PR 9e: dragging

### Task 6: Where a dragged item lands

**Files:**
- Modify: `app/lib/notes/checklist_edit.dart`, `app/lib/notes/checklist_editor.dart`
- Test: `app/test/notes/checklist_edit_test.dart`, `app/test/notes/checklist_editor_test.dart`

**Interfaces — Produces:**
- `String moveItem(String body, int index, {required int? before})`: `before` is the open item it lands above, null for the end of the checklist. Uses Task 2's write-back.
- `int? landingBefore(ChecklistRun run, int from, int to, {required bool dragged})`: turns `onReorderItem`'s row numbers into `before`. `from` and `to` are rows of `run.open`, `to` counted with `from` taken out. A landing among the item's own sub-items means its old place when dragged; for a screen reader's "move down" it means past the next item after the group.
- `void ChecklistEditor.move(int index, {required int? before})`: finishes editing first, shifting both indexes past a removed blank line. If `before` was the blank item, it lands above the open item that followed it. Writes with `now: true`, and nothing when unchanged.

- [ ] **Step 1: Write the failing tests**

```dart
test('moveItem takes the group and the level of what it lands above', () {
  const body = '- [ ] a\n- [ ] b\n  - [x] b1\n- [ ] c\n  - [ ] c1';
  expect(moveItem(body, 1, before: 0), '- [ ] b\n  - [x] b1\n- [ ] a\n- [ ] c\n  - [ ] c1');
  expect(moveItem(body, 1, before: 4), '- [ ] a\n- [ ] c\n  - [ ] b\n    - [x] b1\n  - [ ] c1');
  expect(moveItem(body, 4, before: 0), '- [ ] c1\n- [ ] a\n- [ ] b\n  - [x] b1\n- [ ] c');
  expect(moveItem(body, 0, before: null), '- [ ] b\n  - [x] b1\n- [ ] c\n  - [ ] c1\n- [ ] a');
});
test('dropping an item where it was changes nothing, its level included', () {
  const body = '- [ ] a\n  - [ ] b\n- [x] x\n- [ ] c\n  - [ ] d';
  expect(moveItem(body, 1, before: 3), body);
  expect(moveItem(body, 4, before: null), body);
  expect(moveItem(body, 0, before: 1), body);
});
test('ticked items elsewhere stay put', () {
  expect(moveItem('- [x] x\n- [ ] a\n- [x] y\n- [ ] b', 3, before: 1), '- [x] x\n- [ ] b\n- [ ] a\n- [x] y');
});
```

`landingBefore`, for open rows a, a1, a2, b, c (a1 and a2 under a): dragging a with `to` 1 gives its old place (b); not dragged, `to` 1 gives c; `to` 4 gives null; b with `to` 1 gives a1. Editor: moving while a blank item is open moves the right line and leaves no blank one.

- [ ] **Step 2: Run** both files. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same. Expected: PASS.
- [ ] **Step 5: Commit** `feat: work out where a moved checklist item lands`.

---

### Task 7: Drag handles

**Files:**
- Modify: `app/lib/notes/checklist_run_view.dart`, `app/lib/notes/note_screen.dart`
- Test: `app/test/notes/note_screen_test.dart`

**Interfaces**
- Consumes: Task 6.
- Produces: `ChecklistRunView` builds a sliver. `_formatted` is a `CustomScrollView`, with every other segment in a `SliverToBoxAdapter`.

**How it works** (tried in a throwaway test on 2026-12-27, edge scrolling included):
- Open rows are a `SliverReorderableList` using `onReorderItem`, with `ReorderableDragStartListener` around the ⠿ handle. Dragging stays inside one list and scrolls the note near its edges without extra code.
- **The number of rows must not change during a drag**, or Flutter cancels it. Sub-items tuck away as `SizedBox.shrink()` under the same key, from `onReorderStart` to `onReorderEnd`, and a blank item being edited stays until the drop.
- Flutter's list already adds move up and move down for screen readers. `dragged` is whether `onReorderStart` ran.
- When the note's text is replaced, `reset()` also makes the view call `cancelReorder()`.
- Tapping empty space below a short note still opens the raw text.

- [ ] **Step 1: Write the failing tests**
  - `dragging an item above another saves the new order` (`- [ ] a\n- [ ] b\n- [ ] c`, drag c's handle above a → `- [ ] c\n- [ ] a\n- [ ] b`).
  - `a dragged parent tucks its sub-items away and takes them along`: mid-drag the sub-item's text isn't found; afterwards it's there and the body is right.
  - `dropping an item back where it was saves nothing`.
  - `dragging near the bottom edge scrolls the note`: 40 items, hold at the edge for 3 s of pumped frames.
  - `a drag while a blank item is open moves the right item`.
  - `a remote save during a drag cancels it`: the server's text shows, and letting go saves nothing.
  - `items in the fold have no handle`.
  - `the screen reader's move down takes a parent past the next item`, through the custom semantics action.
  - `an item being edited keeps its focus when scrolled out of sight and back`.
  - The Task 4 wrapping test still passes with handles.
- [ ] **Step 2: Run** `flutter test test/notes/note_screen_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.** Handle: `Icons.drag_handle` with a `Reorder` tooltip and 12 px padding, as on the Aisles screen.
- [ ] **Step 4: Run** `flutter analyze`, `flutter test`, `flutter test --platform chrome`, `flutter build web --release`. Expected: all pass.
- [ ] **Step 5: Commit** `feat: drag checklist items to reorder them`.
- [ ] **Step 6: Finish PR 9e** as in Task 5: a drag check on the emulator, renders for the owner, local review until clean, one push, merge when clean, delete the branch.
