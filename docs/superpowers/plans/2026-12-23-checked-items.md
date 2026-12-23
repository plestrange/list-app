# Checked items in notes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** In a note's formatted view, ticked items in each checklist grey out and fold into a collapsed "N checked" row at the end of that checklist, as in Keep. Cards show "+ N checked" instead of the ticked lines.

**Architecture:** `scanTasks` finds each task line (shared with `toggleTask`'s rules) and `splitForView` cuts the body into Markdown segments and checklist runs. The formatted view renders Markdown segments with `MarkdownBody` as today, and each run as rows: unticked items, then a collapsible checked group. Ticking still calls `toggleTask(body, taskIndex)`, so the stored text only flips `[ ]`/`[x]` and keeps its order. Display only.

**Tech Stack:** Flutter, flutter_markdown_plus.

**Spec:** roadmap 9c, and the owner's decisions of 2026-12-23 (in conversation; summarised in [2026-12-18-list-app-roadmap.md](2026-12-18-list-app-roadmap.md) 9c): ticked lines move into the checked section of their own checklist, greyed out and collapsed; the view only, the stored order unchanged; unticking puts the line back where it was; cards show unticked items plus "+ N checked".

## Global Constraints

- The stored body changes only by `toggleTask` flipping one box, exactly as today. No reordering of the text, and no data, rules or sync changes.
- A run is a block of consecutive task lines that aren't quoted (`>`) and aren't in a fenced code block. A blank line or any other line ends it. Indented tasks belong to the run they sit in. Quoted tasks stay inside their Markdown segment, drawn by `MarkdownBody` as today.
- Copy, verbatim: the group row reads `✓ 1 checked` / `✓ N checked`, with tooltips `Show checked` / `Hide checked`; the card line reads `+ 1 checked` / `+ N checked`.
- Checked groups start collapsed each time a note opens (not remembered).
- Checked item text uses `onSurfaceVariant` and `TextDecoration.lineThrough`.
- Passes `flutter analyze`, `flutter test` and `flutter test --platform chrome`. Branch `feat/checked-items`. Local review rounds before pushing (`~/.claude/CLAUDE.md`).

## Review Focus

1. **Task numbering:** a note that mixes runs with quoted tasks and fenced code ticks the right line. Each run item's `taskIndex` equals `toggleTask`'s count. Tested in Task 1 by checking every task's index against `toggleTask`.
2. **Splitting a note doesn't change how its non-checklist Markdown looks:** headings, tables and paragraphs around runs still render. Tested in Task 2.
3. **A run that is all ticked:** shows only the collapsed `✓ N checked` row, never an empty list. Tested in Task 2.
4. **Item text with Markdown (links, bold):** renders formatted in the row, and tapping a link doesn't tick the box. Tested in Task 2.
5. **A body with no tasks at all:** renders exactly as before, as one Markdown segment. Tested in Task 1.

---

### Task 1: Scanning tasks and splitting the body

**Files:**
- Modify: `app/lib/notes/markdown_tasks.dart`
- Test: `app/test/notes/markdown_tasks_test.dart`

**Interfaces:**
- Produces: `class TaskLine { final int line; final int index; final bool checked; final bool quoted; final String text; }` (`text` is what follows the box, trimmed of one leading space or tab); `List<TaskLine> scanTasks(String body)`, in `toggleTask`'s order and with its rules (fences skipped, `[X]` counts as checked, a box needs a following space or tab). `toggleTask` is rewritten on top of `scanTasks`, with the same behaviour and its existing tests unchanged. `sealed class ViewSegment`, with `MarkdownSegment(String text, List<int> taskIndexes)` (the indexes of the quoted tasks inside, in order) and `ChecklistRun(List<TaskLine> items)`; `List<ViewSegment> splitForView(String body)`.

- [ ] **Step 1: Write the failing tests:** `scanTasks finds every task with its line, index and state` (a body with a run, a quoted task, a fenced fake task and a numbered task); `every scanned index toggles that same line` (for each `TaskLine t`, `toggleTask(body, t.index)` changes only line `t.line`); `splitForView: text, run, text` (`'# Shop\nmilk\n- [ ] eggs\n- [x] jam\n\nAfter'` → `[MarkdownSegment('# Shop\nmilk'), ChecklistRun(eggs, jam), MarkdownSegment('\nAfter')]`; segment texts joined with the run lines rebuild the body); `a quoted task stays in its Markdown segment with its index`; `indented tasks join the run`; `no tasks → one Markdown segment equal to the body`
- [ ] **Step 2: Run** `cd app && flutter test test/notes/markdown_tasks_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same file. Expected: PASS, including the existing `toggleTask` tests.
- [ ] **Step 5: Commit** (`feat: scan a note's tasks and split it into checklist runs`).

---

### Task 2: The formatted view groups checked items; cards count them

**Files:**
- Create: `app/lib/notes/checklist_run_view.dart`
- Modify: `app/lib/notes/note_screen.dart` (`_formatted`), `app/lib/home/note_preview.dart`
- Test: `app/test/notes/note_screen_test.dart`, `app/test/home/note_preview_test.dart`

**Interfaces:**
- Consumes: `splitForView`, `ChecklistRun`, `MarkdownSegment`, `toggleTask` (Task 1).
- Produces: `class ChecklistRunView extends StatefulWidget { const ChecklistRunView({super.key, required this.run, required this.onToggle, required this.markdownBuilder}); final ChecklistRun run; final void Function(int taskIndex) onToggle; final Widget Function(String text, TextStyle? style) markdownBuilder; }`. Rows are a `Checkbox` plus the item text through `markdownBuilder`, so links and bold render with the note's link handling. Unticked items come first, in order. When any are ticked, a row `✓ N checked` with a chevron toggles the ticked items, shown greyed and struck through.
- `_formatted`: one `MarkdownBody` per `MarkdownSegment` (the checkbox builder maps its k-th box to `taskIndexes[k]`) and one `ChecklistRunView` per run, in a `Column`. Tapping text outside a checkbox, link or group row still switches to editing.
- `notePreview`: each run becomes its unticked items as `☐ text`, then `+ N checked` when any are ticked. No `☑` lines remain.

- [ ] **Step 1: Write the failing tests:**
  - `note_screen_test.dart`:
    - `ticked items sit in a collapsed group below the unticked ones` (body `'- [x] milk\n- [ ] eggs\n- [ ] bread'` → visible checkboxes are eggs and bread, both unticked; `✓ 1 checked` shown; `milk` not shown)
    - `opening the group shows ticked items greyed and struck through` (tap `Show checked` → `milk` text style has `lineThrough` and `onSurfaceVariant`)
    - `ticking an item saves only that box and moves it into the group` (tap eggs' checkbox → saved body `'- [x] milk\n- [x] eggs\n- [ ] bread'`; `✓ 2 checked`)
    - `unticking from the group puts it back in its place` (open the group, tap milk's checkbox → saved `'- [ ] milk\n- [ ] eggs\n- [ ] bread'`; milk is the first unticked row)
    - `a run that is all ticked shows only the group row`
    - `headings and tables around a checklist still render` (reuse the existing formatted-view content plus a run)
    - `a link in an item opens without ticking it` (body `'- [ ] [shop](https://example.com)'`; tapping `shop` leaves the body unchanged)
    - Update `tapping the second checkbox saves …` so it doesn't depend on order. All three boxes are unticked, so it stays as is; check it still passes.
  - `note_preview_test.dart`: the ☐/☑ test becomes `checklist runs show unticked items then + N checked` (`'- [ ] milk\n- [x] eggs\n* [X] jam'` → `'☐ milk\n+ 2 checked'`); `a run that is all ticked shows only + N checked`
- [ ] **Step 2: Run** `flutter test test/notes/note_screen_test.dart test/home/note_preview_test.dart`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter analyze`, `flutter test` and `flutter test --platform chrome`. Expected: all pass.
- [ ] **Step 5: Commit** (`feat: ticked items fold into a checked group in notes and cards`). Then run local review rounds until clean (at most 3), push, open the PR, and wait with `gh event listen`.
