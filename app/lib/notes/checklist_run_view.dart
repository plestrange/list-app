import 'package:flutter/foundation.dart' show kIsWeb, listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'checklist_edit.dart';
import 'checklist_editor.dart';
import 'markdown_tasks.dart';

/// One checklist in a note's formatted view: unticked items in their written
/// order, then the ticked ones folded into a "✓ N checked" group, greyed and
/// struck through, as in Keep. Ticked sub-items fold too, under their parent's
/// name. Only the view changes; the text keeps its order.
///
/// A sliver, so that dragging an item near an edge scrolls the whole note.
class ChecklistRunView extends StatefulWidget {
  const ChecklistRunView({
    super.key,
    required this.run,
    required this.editor,
    required this.markdownBuilder,
    this.readOnly = false,
  });

  static const itemFieldKey = ValueKey('note-item');

  final ChecklistRun run;
  final ChecklistEditor editor;

  /// Renders an item's text (it may hold links or bold) in [style].
  final Widget Function(String text, TextStyle? style) markdownBuilder;

  /// Nothing can be ticked, edited, added or moved.
  final bool readOnly;

  @override
  State<ChecklistRunView> createState() => _ChecklistRunViewState();
}

class _ChecklistRunViewState extends State<ChecklistRunView> {
  bool _showChecked = false;

  final _list = GlobalKey<SliverReorderableListState>();

  /// The open row being dragged. Its sub-items are hidden meanwhile, but still
  /// built: the list drops the drag if its number of rows changes.
  int? _dragging;

  @override
  void didUpdateWidget(ChecklistRunView old) {
    super.didUpdateWidget(old);
    if (_dragging == null) return;
    // Someone else's save, say: the dragged row may now be another item.
    final (before, now) = (old.run, widget.run);
    if (widget.readOnly ||
        before.items.first.index != now.items.first.index ||
        !listEquals(before.lines, now.lines)) {
      _list.currentState?.cancelReorder();
      _dragging = null;
    }
  }

  /// Moves the dragged row to above [row]. Saved straight away: the list would
  /// wait for the row to settle, and forget the drop if anything else was
  /// touched meanwhile.
  void _dropped(int row) {
    final from = _dragging;
    // A quick flick has already called `_moved`.
    if (from == null) return;
    _list.currentState?.cancelReorder();
    if (row == from || row == from + 1) {
      setState(() => _dragging = null);
    } else {
      _moved(from, row > from ? row - 1 : row);
    }
  }

  /// Moves row [from] to row [to], counted with [from] taken out. The list
  /// itself calls this for a screen reader's move actions.
  void _moved(int from, int to) {
    final run = widget.run;
    final before = landingBefore(run, from, to, dragged: _dragging != null);
    setState(() => _dragging = null);
    widget.editor.move(run.items[run.open[from]].index, before: before);
  }

  static const _indent = 24.0;

  /// The width of a row's box and the gap after it.
  static const _boxWidth = 32.0;

  /// Around an item's text, the same shown and edited, so that it stays put.
  static const _textPadding = EdgeInsets.fromLTRB(4, 6, 0, 6);

  /// What a field keeps free at the end of its lines for the cursor: its width, and
  /// Flutter's gap of 1. Kept free when shown too, or the text could wrap elsewhere.
  static const _cursorWidth = 2.0;
  static const _cursorRoom = _cursorWidth + 1;

  Widget _row(int at, TextStyle? style, {Key? key, Widget? handle}) {
    final item = widget.run.items[at];
    return Padding(
      key: key,
      padding: EdgeInsets.only(left: _indent * widget.run.depths[at]),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(
            value: item.checked,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: widget.readOnly
                ? null
                : (_) => widget.editor.tick(item.index),
          ),
          Expanded(
            child: item.index == widget.editor.editing
                ? _field(style)
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.readOnly
                        ? null
                        : () => widget.editor.edit(item.index),
                    child: Padding(
                      padding: _textPadding.copyWith(right: _cursorRoom),
                      child: widget.markdownBuilder(item.text, style),
                    ),
                  ),
          ),
          ?handle,
        ],
      ),
    );
  }

  /// The list doesn't say when a drag is cancelled: the phone took over the
  /// touch, or a second finger pressed a handle.
  void _cancelled() {
    if (mounted && _dragging != null) setState(() => _dragging = null);
  }

  Widget _handle(int row, Color color) => Listener(
    onPointerDown: (_) => _cancelled(),
    onPointerCancel: (_) => _cancelled(),
    child: ReorderableDragStartListener(
      index: row,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        // Elsewhere on the page, a tap opens the text.
        onTap: () {},
        child: Tooltip(
          message: 'Reorder',
          // Not on a long press, which would stop a drag that starts slowly.
          triggerMode: TooltipTriggerMode.manual,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Icon(Icons.drag_handle, color: color),
          ),
        ),
      ),
    ),
  );

  /// The rows' items from top to bottom, by position in the run.
  List<int> get _rows => [
    ...widget.run.open,
    if (_expanded)
      for (final row in widget.run.folded)
        if (!row.label) row.at,
  ];

  /// Whether the ticked items show: asked for, or one is being edited.
  bool get _expanded => _showChecked || _editsFolded;

  bool get _editsFolded => widget.run.folded.any(
    (row) =>
        !row.label && widget.run.items[row.at].index == widget.editor.editing,
  );

  /// Down on an item's last line goes to the next item, and Up on its first to
  /// the one before: each item is a field of its own, which the arrows don't
  /// leave by themselves.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final down = event.logicalKey == LogicalKeyboardKey.arrowDown;
    if (!down && event.logicalKey != LogicalKeyboardKey.arrowUp) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    final editor = widget.editor;
    if (event is KeyUpEvent ||
        keys.isShiftPressed ||
        keys.isAltPressed ||
        keys.isControlPressed ||
        keys.isMetaPressed ||
        !editor.leaves(down: down)) {
      return KeyEventResult.ignored;
    }
    final items = widget.run.items;
    final rows = _rows;
    final at = rows.indexWhere((r) => items[r].index == editor.editing);
    if (at < 0) return KeyEventResult.ignored;
    final to = down ? at + 1 : at - 1;
    if (to >= 0 && to < rows.length) {
      editor.step(items[rows[to]].index, down: down);
      return KeyEventResult.handled;
    }
    // With nowhere to go, the text may still move its cursor to its end.
    final before = editor.editing;
    editor.stepOut(before!, down: down);
    return editor.editing == before
        ? KeyEventResult.ignored
        : KeyEventResult.handled;
  }

  /// The item being edited.
  Widget _field(TextStyle? style) {
    final editor = widget.editor;
    return CallbackShortcuts(
      key: ChecklistRunView.itemFieldKey,
      bindings: {
        const SingleActivator(LogicalKeyboardKey.tab): editor.indent,
        const SingleActivator(LogicalKeyboardKey.tab, shift: true):
            editor.outdent,
      },
      // The field is shared between items, and so is its undo history: undoing
      // would put one item's text in another.
      child: Actions(
        actions: {
          UndoTextIntent: DoNothingAction(),
          RedoTextIntent: DoNothingAction(),
        },
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _onKey,
          child: TextField(
            key: editor.fieldKey,
            controller: editor.field,
            focusNode: editor.focus,
            style: style,
            cursorWidth: _cursorWidth,
            // Wraps, but Enter is an action rather than a new line.
            maxLines: null,
            // The web's input for plain text is one line, which joins pasted lines.
            keyboardType: kIsWeb ? TextInputType.multiline : TextInputType.text,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.sentences,
            onEditingComplete: editor.enter,
            // The note decides what a tap outside does; by default the web would
            // end editing before the tap arrived.
            onTapOutside: (_) {},
            decoration: const InputDecoration(
              isCollapsed: true,
              // Laptops use a tighter density, which would shift the text up.
              visualDensity: VisualDensity.standard,
              contentPadding: _textPadding,
              border: InputBorder.none,
            ),
          ),
        ),
      ),
    );
  }

  Widget _addItem(TextStyle? style, {bool atTop = false}) => InkWell(
    onTap: () => widget.editor.add(widget.run.items.first.index, atTop: atTop),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: _boxWidth,
            child: Icon(Icons.add, color: style?.color, size: 20),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              'Add item',
              style: style,
              semanticsLabel: atTop ? 'Add item at the top' : null,
            ),
          ),
        ],
      ),
    ),
  );

  /// The name of an open item, above the ticked ones under it.
  Widget _label(int at, TextStyle? style) => Padding(
    padding: EdgeInsets.only(
      left: _boxWidth + 4 + _indent * widget.run.depths[at],
      top: 6,
    ),
    child: widget.markdownBuilder(widget.run.items[at].text, style),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final run = widget.run;
    final folded = run.folded;
    final editsFolded = _editsFolded;
    final expanded = _expanded;
    final openStyle = theme.textTheme.bodyMedium;
    final labelStyle = openStyle?.copyWith(color: muted);
    final checkedStyle = labelStyle?.copyWith(
      decoration: TextDecoration.lineThrough,
      decorationColor: muted,
    );
    final open = run.open;
    final dragged = _dragging == null ? null : open[_dragging!];
    Widget openRow(BuildContext context, int row) {
      final at = open[row];
      final key = ValueKey(row);
      if (dragged != null && at > dragged && at < run.groupEnd(dragged)) {
        return SizedBox.shrink(key: key);
      }
      return _row(
        at,
        run.items[at].checked ? checkedStyle : openStyle,
        key: key,
        handle: widget.readOnly ? null : _handle(row, muted),
      );
    }

    final below = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.readOnly) _addItem(labelStyle),
        if (folded.isNotEmpty)
          Tooltip(
            message: expanded ? 'Hide checked' : 'Show checked',
            child: InkWell(
              onTap: () {
                // Closing it would hide the field, not end the editing.
                if (editsFolded) widget.editor.finish();
                setState(() => _showChecked = !expanded);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(
                      expanded ? Icons.expand_more : Icons.chevron_right,
                      color: muted,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text('✓ ${run.checkedCount} checked', style: labelStyle),
                  ],
                ),
              ),
            ),
          ),
        if (expanded)
          for (final (i, row) in folded.indexed)
            row.label
                ? _label(row.at, labelStyle)
                : _row(row.at, checkedStyle, key: ValueKey('checked-item-$i')),
      ],
    );
    return SliverMainAxisGroup(
      slivers: [
        // So that a long list needn't be scrolled to its end. With no open items
        // the two would sit together.
        if (!widget.readOnly && open.isNotEmpty)
          SliverToBoxAdapter(child: _addItem(labelStyle, atTop: true)),
        if (widget.readOnly)
          SliverList.builder(itemCount: open.length, itemBuilder: openRow)
        else
          SliverReorderableList(
            key: _list,
            itemCount: open.length,
            itemBuilder: openRow,
            onReorderStart: (row) {
              widget.editor.hideHandles();
              setState(() => _dragging = row);
            },
            onReorderEnd: _dropped,
            onReorderItem: _moved,
            // The dragged row is drawn above the page, away from its Material.
            proxyDecorator: (child, _, _) => Material(
              // A shadow alone doesn't show in dark mode.
              color: theme.colorScheme.surfaceContainerHighest,
              elevation: 4,
              child: child,
            ),
          ),
        SliverToBoxAdapter(child: below),
      ],
    );
  }
}
