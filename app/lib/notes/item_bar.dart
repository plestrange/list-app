import 'package:flutter/material.dart';

import 'checklist_editor.dart';

/// The buttons under a note while one of its checklist items is being edited,
/// just above the keyboard on a phone.
class ItemBar extends StatelessWidget {
  const ItemBar({super.key, required this.editor});

  final ChecklistEditor editor;

  @override
  Widget build(BuildContext context) => TextFieldTapRegion(
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        // Wraps when large text leaves no room for one row.
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            Wrap(
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.format_indent_decrease),
                  label: const Text('Outdent'),
                  onPressed: editor.canOutdent ? editor.outdent : null,
                ),
                TextButton.icon(
                  icon: const Icon(Icons.format_indent_increase),
                  label: const Text('Indent'),
                  onPressed: editor.canIndent ? editor.indent : null,
                ),
              ],
            ),
            TextButton(onPressed: editor.finish, child: const Text('Done')),
          ],
        ),
      ),
    ),
  );
}
