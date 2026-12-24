import 'package:flutter/material.dart';

/// Asks for a new list's name and whether it starts with the grocery aisles, which
/// [hasRules] false makes unavailable. Null when cancelled.
Future<({String name, bool groceryAisles})?> showNewListDialog(
  BuildContext context, {
  required bool hasRules,
}) => showDialog(
  context: context,
  builder: (_) => _NewListDialog(hasRules: hasRules),
);

class _NewListDialog extends StatefulWidget {
  const _NewListDialog({required this.hasRules});

  final bool hasRules;

  @override
  State<_NewListDialog> createState() => _NewListDialogState();
}

class _NewListDialogState extends State<_NewListDialog> {
  final _name = TextEditingController();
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
    title: const Text('New shopping list'),
    scrollable: true,
    content: RadioGroup<bool>(
      groupValue: _grocery,
      onChanged: (v) => setState(() => _grocery = v ?? _grocery),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Name'),
            onEditingComplete: _create,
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
        child: const Text('Create'),
      ),
    ],
  );
}
