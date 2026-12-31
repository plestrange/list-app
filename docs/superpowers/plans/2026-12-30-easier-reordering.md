# Easier reordering implementation plan

**Spec:** docs/superpowers/specs/2026-12-30-easier-reordering-design.md
**Execution:** native, one PR (branch `feat/easier-reordering`).

**Files** (all under `app/lib/home/`)

- `edge_scroller.dart`: scrolling while something is held near an edge, taken out of the card so headings share it.
- `draggable_card.dart`: the card's drag, moved out of `home_sections.dart`. The card under the finger is found by hit-testing on every move and tick, and both the line and the drop use it, so they can't disagree.
- `folder_drag.dart`: the arithmetic of a folder drag: spacers and scroll offsets for folding and unfolding, and which gap the finger is over.
- `reorder_tip.dart`: the tip and its per-device store (`tip.reorder`).
- `home_sections.dart`: holds the drag's state.

**Decisions**

- Slivers and headings are keyed, so the held heading survives the fold and its drag goes on.
- Spacers above and below keep the held heading under the finger when the folded list is shorter than the screen.
- The new order shows at once, until the next folder snapshot.
- A drag whose heading goes away (another tab, a synced delete) ends, as Flutter then never reports its end.

## Tasks

- [ ] Theme minors, tests first.
- [ ] Failing tests in `app/test/folders/reorder_test.dart` for each behaviour in the spec, plus: a heading far down a long list, the tab changing mid-drag, the folder deleted mid-drag, a cancelled pointer.
- [ ] Implement; analyze; full suite; screenshots in `tmp/`.
- [ ] Local review loop, one push, PR.
