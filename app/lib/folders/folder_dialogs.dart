import 'package:flutter/material.dart';

/// Asks for a folder name. Returns the trimmed name, or null when cancelled or
/// left empty.
Future<String?> showNameDialog(
  BuildContext context, {
  required String title,
  required String action,
  String initial = '',
}) async {
  final result = await showDialog<String>(
    context: context,
    builder: (context) =>
        _NameDialog(title: title, action: action, initial: initial),
  );
  final name = result?.trim();
  return name == null || name.isEmpty ? null : name;
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.action,
    required this.initial,
  });

  final String title;
  final String action;
  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(labelText: 'Name'),
      onSubmitted: (v) => Navigator.pop(context, v),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text),
        child: Text(widget.action),
      ),
    ],
  );
}

Future<String?> showNewFolderDialog(BuildContext context) =>
    showNameDialog(context, title: 'New folder', action: 'Create');

Future<String?> showRenameDialog(BuildContext context, String current) =>
    showNameDialog(
      context,
      title: 'Rename folder',
      action: 'Save',
      initial: current,
    );

/// Asks before deleting [name]. True when confirmed.
Future<bool> confirmDeleteFolder(BuildContext context, String name) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Delete folder'),
      content: Text('Delete $name? Its pages move to Unfiled.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return ok ?? false;
}
