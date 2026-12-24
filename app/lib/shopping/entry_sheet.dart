import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/shopping_models.dart';
import '../data/shopping_repository.dart';
import 'list_bar.dart';
import 'list_providers.dart';

/// Opens [entry] of the list [page] for editing.
Future<void> showEntrySheet(
  BuildContext context, {
  required Page page,
  required ShoppingEntry entry,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => EntrySheet(
    listId: page.id,
    entry: entry,
    // The list's: the sheet's own context goes with it.
    messenger: ScaffoldMessenger.of(context),
  ),
);

/// One item's name, note and aisle. Whatever way it is closed, what changed is
/// saved; only that is written, so an edit from the other phone isn't undone.
class EntrySheet extends ConsumerStatefulWidget {
  const EntrySheet({
    super.key,
    required this.listId,
    required this.entry,
    required this.messenger,
  });

  final String listId;

  /// As it was when the sheet opened.
  final ShoppingEntry entry;
  final ScaffoldMessengerState messenger;

  static const nameFieldKey = ValueKey('entry-name');
  static const noteFieldKey = ValueKey('entry-note');
  static const aisleFieldKey = ValueKey('entry-aisle');

  @override
  ConsumerState<EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends ConsumerState<EntrySheet> {
  late final _repo = ref.read(shoppingRepositoryProvider);
  late final _name = TextEditingController(text: widget.entry.name);
  late final _note = TextEditingController(text: widget.entry.note);

  /// The aisle picked here; null while it hasn't been touched.
  String? _aisleId;
  bool _deleted = false;

  @override
  void initState() {
    super.initState();
    _repo; // read now: ref can't be used in dispose
  }

  @override
  void dispose() {
    if (!_deleted) _save();
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  void _save() {
    final entry = widget.entry;
    var name = _name.text.trim();
    if (name.isEmpty) name = entry.name;
    if (name != entry.name) _repo.renameEntry(widget.listId, entry.id, name);
    final note = _note.text.trim();
    if (note != entry.note) _repo.setEntryNote(widget.listId, entry.id, note);
    if (_aisleId case final aisle? when aisle != entry.aisleId) {
      _repo.setEntryAisle(
        widget.listId,
        entry.renamed(name),
        aisle,
        position: entry.position,
      );
    }
  }

  void _delete() {
    _deleted = true;
    final (repo, listId, entry) = (_repo, widget.listId, widget.entry);
    repo.deleteEntry(listId, entry.id);
    Navigator.pop(context);
    showListBar(
      widget.messenger,
      'Deleted ${entry.name}',
      onUndo: () => repo.restoreEntry(listId, entry),
    );
  }

  @override
  Widget build(BuildContext context) {
    final aisles = [
      ...ref.watch(aislesProvider(widget.listId)).value ?? const <Aisle>[],
    ]..sort((a, b) => a.name.compareTo(b.name));
    final now = _aisleId ?? widget.entry.aisleId;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          TextField(
            key: EntrySheet.nameFieldKey,
            controller: _name,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          TextField(
            key: EntrySheet.noteFieldKey,
            controller: _note,
            decoration: const InputDecoration(labelText: 'Note'),
          ),
          DropdownButtonFormField<String>(
            key: EntrySheet.aisleFieldKey,
            isExpanded: true,
            initialValue: aisles.any((a) => a.id == now) ? now : '',
            decoration: const InputDecoration(labelText: 'Aisle'),
            items: [
              for (final a in aisles)
                DropdownMenuItem(value: a.id, child: Text(a.name)),
              const DropdownMenuItem(value: '', child: Text('Other')),
            ],
            onChanged: (id) => _aisleId = id,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(onPressed: _delete, child: const Text('Delete')),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Done'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
