# Easier reordering: design

Approved by the owner 2026-12-30.

**Why:** the owner asked for reordering of notes and folders without knowing both existed. Nothing on screen hints at them, and folders could only be moved in a dialog behind a heading's ⋮ menu.

**Behaviour**

- **Folders:** hold a heading for half a second and drag it, as with a card. While it is held, every section folds to its heading and the held one stays under the finger. A line shows where it will land. Letting go moves it and opens the sections as they were, with the moved heading still where it was let go.
- Letting go without having moved changes nothing. So does a drag the system interrupts.
- Unfiled stays last. Holding it says so.
- On the Notes and Lists tabs, which hide some folders, a folder lands right beside the neighbour it was dropped next to.
- Folding is only for the drag: which sections are collapsed is not changed.
- **Cards:** a line shows which side of a card the dragged one will land on, only within its own section.
- **A section not sorted by Manual:** holding a card says "Sorted by Title" (or its sort) and offers **Switch to Manual**, which returns to that section's last manual order.
- **Tip:** "Hold a note or a folder heading to move it" at the top of home until **Got it** is tapped, once per device, and only when there is something to reorder.
- **Reorder folders** stays in the ⋮ menu, and Unfiled's menu gets it too when there are folders.

**Not included:** dragging a card to another folder; any change to stored data or rules.

**Approaches**

1. *Fold while dragging (picked).* All folders are close together, at the cost of managing the scroll position.
2. *Sections stay open.* Simpler, but passing a big folder means dragging through screens of cards.
3. *Holding opens the dialog.* Least work, but the finger has to start again on a handle.

**Also in this PR:** three minors left from the theme choice: a stronger selected segment, a test that guards the control's fit, and a missing startup override that fails loudly.
