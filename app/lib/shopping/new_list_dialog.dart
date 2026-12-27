import 'package:flutter/material.dart';

/// Asks for a new list's name and whether it starts with the grocery aisles, which
/// [hasRules] false makes unavailable. [details] is a line of text under the name.
/// Null when cancelled.
Future<({String name, bool groceryAisles})?> showNewListDialog(
  BuildContext context, {
  required bool hasRules,
  String title = 'New shopping list',
  String action = 'Create',
  String initialName = '',
  String? details,
}) => showDialog(
  context: context,
  builder: (_) => _NewListDialog(
    hasRules: hasRules,
    title: title,
    action: action,
    initialName: initialName,
    details: details,
  ),
);

class _NewListDialog extends StatefulWidget {
  const _NewListDialog({
    required this.hasRules,
    required this.title,
    required this.action,
    required this.initialName,
    required this.details,
  });

  final bool hasRules;
  final String title;
  final String action;
  final String initialName;
  final String? details;

  @override
  State<_NewListDialog> createState() => _NewListDialogState();
}

class _NewListDialogState extends State<_NewListDialog> {
  late final _name = TextEditingController(text: widget.initialName);
  late bool _grocery = widget.hasRules;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, (name: name, groceryAisles: _grocery));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: RadioGroup<bool>(
      groupValue: _grocery,
      onChanged: (v) => setState(() => _grocery = v ?? _grocery),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            // With a name already, the keyboard would only be in the way.
            autofocus: widget.initialName.isEmpty,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Name'),
            onEditingComplete: _create,
          ),
          if (widget.details case final details?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(details),
            ),
          const SizedBox(height: 8),
          RadioListTile(
            contentPadding: EdgeInsets.zero,
            value: true,
            enabled: widget.hasRules,
            title: const Text('Grocery aisles'),
            subtitle: Text(
              widget.hasRules
                  ? 'Produce, Dairy, Bakery…'
                  : "Couldn't load the grocery aisles",
            ),
          ),
          const RadioListTile(
            contentPadding: EdgeInsets.zero,
            value: false,
            title: Text('No aisles'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _name.text.trim().isEmpty ? null : _create,
        child: Text(widget.action),
      ),
    ],
  );
}
