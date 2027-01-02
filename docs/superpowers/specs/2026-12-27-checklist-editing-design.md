# Editing checklists in place (design)

Status: approved by the owner, 2026-12-27. Plan: [2026-12-27-checklist-editing.md](../plans/2026-12-27-checklist-editing.md).

App code only: no change to stored data, sync or Firestore rules. Notes stay one Markdown text.

## Why

The owner was on their phone, trying to quickly add another item to a list, and found it awkward. Another time they wanted a sublist and weren't sure of the formatting. They'd also like to reorder items more easily.

Today, tapping a note swaps the formatted view for raw Markdown. Enter doesn't start a new checkbox, sub-items need hand-typed spaces, reordering means cut and paste, and a checklist with sub-items loses its "✓ N checked" fold.

## Goals, non-goals, anti-goals

- **Goals:** add an item in a tap plus typing; make a sub-item without knowing any formatting; reorder by dragging. On the phone first, and on the web too.
- **Non-goals:** formatted editing of paragraphs, headings or tables; editing numbered or mixed lists in place; dragging between checklists; any change to shopping lists.
- **Anti-goals:** losing an edit; changing any line of a note the owner didn't touch; making a plain tick slower.

## Approaches

| | Approach | Trade-off |
|---|---|---|
| A | Smarter raw text editor: Enter continues a checklist, buttons indent and move lines | Smallest. Still shows Markdown, no dragging, and adding still means finding the right spot in the text. |
| **B** | **Edit checklists in the formatted view; everything else stays raw text** | **Chosen by the owner, 2026-12-27.** More work than A, but fixes both moments above and only changes the lines touched. |
| C | Rich text editor for the whole note | Biggest job. Converting to and from Markdown could rewrite untouched text, and the code protecting unsaved edits would need rework. |

This revisits the 2026-12-19 choice of Markdown over per-line checklist features. The storage half of that choice stands.

## Decided with the owner

- Approach B, with approach A's Enter behaviour in the raw text editor.
- Where a behaviour is in doubt, do what Google Keep does.

The rest was proposed to the owner in outline. Details marked *(my call)* were filled in while writing this.

## The design

```
+ Add item
☐ Sand the top                ⠿
   ☐ 220 grit▌                ⠿
☐ Buy finish                  ⠿
+ Add item
▾ ✓ 2 checked
   Sand the top   (greyed, no box)
      ☑ 120 grit
   ☑ Measure
──────────────────────────────
 ⇤ Outdent   ⇥ Indent     Done    ← above the keyboard
```

### Which lists can be edited in place

A block of consecutive `- [ ]` / `- [x]` lines (any of `-`, `*`, `+`), as today, and now **with indented sub-items too**. The first line must be unindented. Nesting is read as Markdown draws it now, to any depth. Today's other conditions on the lines before and after the block stay (`splitForView` in `app/lib/notes/markdown_tasks.dart`).

Numbered, quoted and mixed lists, and items with continuation lines, look and edit as they do today.

### Adding and editing

- **+ Add item** sits after the open items, above the fold, even when everything is ticked. It adds a top-level item at the end of the checklist and focuses it.
- **A second + Add item at the top** (owner, 2027-01-02) saves scrolling to the end of a long list. It adds above everything else, and Enter carries on below, so items stay in the order typed. Each checklist in a note has its own. It's hidden when there are no open items, where the two would sit together. Considered instead: a top button that adds at the end, which would jump there; and a button in the app bar, which couldn't say which checklist it means.
- **Tapping an item's text** edits it in place, showing that one line's own Markdown (`**bold**`, links). Tapping a link still opens it. Tapping the box only ticks.
- **Enter** at the end starts a new item below at the same level. In the middle, it splits the item. On an item with open sub-items, the new item becomes its first sub-item, so the sub-items keep their parent *(my call)*.
- **Enter on an empty item** moves it out a level; at the top level it finishes editing.
- **Backspace in an empty item** removes it and moves to the end of the item above. Any sub-items move out one level.
- **An item left empty** when editing ends is removed the same way, so blank items aren't kept *(my call)*.
- **Pasting several lines** makes several items, dropping any bullet or box marks they came with *(my call)*.
- Items inside the fold can be edited too; there, Enter just finishes *(my call)*.
- **Done**, or tapping outside the checklist's items, ends editing. A tap that ends editing does nothing else *(my call)*.

### Sub-items

- **Indent** puts an item under the one above it, one level at a time. It's disabled on the first item and on one already a level below the item above. **Outdent** moves it out one level, and it becomes the next item after its old parent's group, so it doesn't adopt the siblings below it. Either way its own sub-items come along.
- "Above" means the open item above on screen; the text is changed so the result matches the screen even when ticked items sit between them.
- On a hardware keyboard, Tab and Shift+Tab do the same *(my call)*.
- A new level is written two spaces deeper than its parent's own indent, and a new item at an existing level copies its siblings' indent. Existing lines keep their own spacing unless they move.

### Ticking

- Ticking an item ticks all its sub-items. Unticking it unticks them too, so a mistaken tap is easy to take back *(my call)*.
- Unticking a sub-item also unticks the items it sits under. Ticking the last open sub-item doesn't tick its parent *(my call)*.
- **A ticked sub-item moves into the fold straight away, as in Keep,** leaving its parent in place. In the fold it sits under its parent's name, greyed and without a box.
- "N checked" counts ticked items, not those parent names.
- If raw text has a ticked item with an open sub-item, the ticked one stays in the open part, greyed, so the open one is never hidden.
- As today, ticking never reorders the stored text.

### Reordering

- Every open item has a ⠿ handle; pressing it starts the drag at once. The item moves with all its sub-items, ticked ones included. Open sub-items tuck away during the drag.
- **Where it lands:** it takes the level of the item just below the drop spot, or the top level at the end of the list. To make it the last sub-item of a group, drop it after the group and press Indent. Dropping an item back where it started changes nothing, its level included.
- In the stored text it goes directly before the item it landed above, or at the end of the checklist. Ticked items elsewhere don't move.
- Dragging near the top or bottom edge scrolls the note.
- Screen readers get move up and move down actions on the handle.
- Items in the fold have no handle.

### Starting a checklist, and the raw text editor

- A **Checklist** button above the keyboard turns the current line into an item, then switches to the formatted view with that item being edited, so no Markdown shows. It adds a blank line around the item where the list would otherwise run into nearby text *(my call)*.
- If the line is inside a numbered, quoted or mixed list, the button only adds the box, and the raw editor stays open *(my call)*.
- Enter at the end of a `- [ ]` line starts the next one at the same indent; on an empty one it removes the box.
- New notes still open in the raw editor. The pencil still opens the whole note as raw text, and tapping text outside a checklist does too.

## Not losing edits

- Every change is an edit to the note's one body text, saved by the existing path in `note_screen.dart`: typing after the usual pause; ticks, indents, moves and removals at once. Drafts, refused saves, conflicted copies and the length limit work as now.
- All other lines stay exactly as they were, character for character.
- A new item isn't written to the note until it has text.
- Whenever the editor's text is replaced (by the server's, or by a waiting draft, which can happen with unsaved typing that is kept as a copy), item editing or a drag in progress ends. It never carries on by line number in the new text.

## Knock-on effects

- **Home cards** use the same split, so checklists with sub-items preview as open items plus "+ N checked".
- **Convert to shopping list** (PR 11b) is unaffected: it counts task lines, not levels.

## Testing

- **Unit tests** on pure text functions (add, split, remove, indent, outdent, tick, move): each checks the exact resulting text and that other lines are unchanged, including tab and four-space indents, ticked items between open ones, and two checklists in one note.
- **Widget tests** for each behaviour above, plus: a remote save arriving mid-edit and mid-drag, a refused save during item editing, and closing the screen mid-edit.
- Run on the phone layout and in Chrome, with renders for the owner in `tmp/`.

## Order of work

| PR | What |
|---|---|
| 9d | Sub-items in the checklist view, adding, editing, indenting, ticking, the Checklist button and Enter in raw text |
| 9e | Dragging |

Both come before PR 11b (tabs and Convert), since the owner runs into this in daily use *(my call)*.

## Left to the builder

Exact icons, spacing and animation within the app's theme; how the text functions are organised.

### Arrow keys (added 2026-12-30, the owner's report)

Down on an item's last line edits the next item, and Up on its first line the one before, keeping the cursor's column. Ticked items count only while they show. At the end of a checklist it goes on to the note's next one.
