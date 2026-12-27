import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'checklist_editor.dart';
import 'markdown_tasks.dart';

/// One checklist in a note's formatted view: unticked items in their written
/// order, then the ticked ones folded into a "✓ N checked" group, greyed and
/// struck through, as in Keep. Ticked sub-items fold too, under their parent's
/// name. Only the view changes; the text keeps its order.
class ChecklistRunView extends StatefulWidget {
  const ChecklistRunView({
    super.key,
    required this.run,
    required this.editor,
    required this.markdownBuilder,
  });

  static const itemFieldKey = ValueKey('note-item');

  final ChecklistRun run;
  final ChecklistEditor editor;

  /// Renders an item's text (it may hold links or bold) in [style].
  final Widget Function(String text, TextStyle? style) markdownBuilder;

  @override
  State<ChecklistRunView> createState() => _ChecklistRunViewState();
}

class _ChecklistRunViewState extends State<ChecklistRunView> {
  bool _showChecked = false;

  static const _indent = 24.0;

  /// The width of a row's box and the gap after it.
  static const _boxWidth = 32.0;

  Widget _row(int at, TextStyle? style, {Key? key}) {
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
            onChanged: (_) => widget.editor.tick(item.index),
          ),
          Expanded(
            child: item.index == widget.editor.editing
                ? _field(style)
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => widget.editor.edit(item.index),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 4, top: 6),
                      child: widget.markdownBuilder(item.text, style),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  /// The item being edited. The guard space at its start stands in for the
  /// gap after the box.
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
        child: TextField(
          key: editor.fieldKey,
          controller: editor.field,
          focusNode: editor.focus,
          style: style,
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
            contentPadding: EdgeInsets.symmetric(vertical: 6),
            border: InputBorder.none,
          ),
        ),
      ),
    );
  }

  Widget _addItem(TextStyle? style) => InkWell(
    onTap: () => widget.editor.add(widget.run.items.first.index),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: _boxWidth,
            child: Icon(Icons.add, color: style?.color, size: 20),
          ),
          const SizedBox(width: 4),
          Expanded(child: Text('Add item', style: style)),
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
    final editsFolded = folded.any(
      (row) => !row.label && run.items[row.at].index == widget.editor.editing,
    );
    final expanded = _showChecked || editsFolded;
    final openStyle = theme.textTheme.bodyMedium;
    final labelStyle = openStyle?.copyWith(color: muted);
    final checkedStyle = labelStyle?.copyWith(
      decoration: TextDecoration.lineThrough,
      decorationColor: muted,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final at in run.open)
          _row(at, run.items[at].checked ? checkedStyle : openStyle),
        _addItem(labelStyle),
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
  }
}
