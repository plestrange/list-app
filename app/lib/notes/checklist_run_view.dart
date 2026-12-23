import 'package:flutter/material.dart';

import 'markdown_tasks.dart';

/// One checklist in a note's formatted view: unticked items in their written
/// order, then the ticked ones folded into a "✓ N checked" group, greyed and
/// struck through, as in Keep. Only the view changes; ticking flips one box in
/// the text, which keeps its order.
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

  Widget _row(TaskLine item, TextStyle? style, {Key? key}) => Row(
    key: key,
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
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final open = [
      for (final t in widget.run.items)
        if (!t.checked) t,
    ];
    final done = [
      for (final t in widget.run.items)
        if (t.checked) t,
    ];
    final checkedStyle = theme.textTheme.bodyMedium?.copyWith(
      color: muted,
      decoration: TextDecoration.lineThrough,
      decorationColor: muted,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final t in open) _row(t, theme.textTheme.bodyMedium),
        if (done.isNotEmpty)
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
                    Text(
                      '✓ ${done.length} checked',
                      style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_showChecked)
          for (var i = 0; i < done.length; i++)
            _row(done[i], checkedStyle, key: ValueKey('checked-item-$i')),
      ],
    );
  }
}
