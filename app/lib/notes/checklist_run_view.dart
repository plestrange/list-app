import 'package:flutter/material.dart';

import 'markdown_tasks.dart';

/// One checklist in a note's formatted view: unticked items in their written
/// order, then the ticked ones folded into a "✓ N checked" group, greyed and
/// struck through, as in Keep. Ticked sub-items fold too, under their parent's
/// name. Only the view changes; the text keeps its order.
class ChecklistRunView extends StatefulWidget {
  const ChecklistRunView({
    super.key,
    required this.run,
    required this.onToggle,
    required this.markdownBuilder,
  });

  final ChecklistRun run;
  final void Function(int taskIndex) onToggle;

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
            onChanged: (_) => widget.onToggle(item.index),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: widget.markdownBuilder(item.text, style),
            ),
          ),
        ],
      ),
    );
  }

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
        if (folded.isNotEmpty)
          Tooltip(
            message: _showChecked ? 'Hide checked' : 'Show checked',
            child: InkWell(
              onTap: () => setState(() => _showChecked = !_showChecked),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(
                      _showChecked ? Icons.expand_more : Icons.chevron_right,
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
        if (_showChecked)
          for (final (i, row) in folded.indexed)
            row.label
                ? _label(row.at, labelStyle)
                : _row(row.at, checkedStyle, key: ValueKey('checked-item-$i')),
      ],
    );
  }
}
