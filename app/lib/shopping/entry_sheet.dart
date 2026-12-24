import 'package:flutter/foundation.dart' show kIsWeb;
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

  /// What is stored, as far as this sheet knows.
  late var _savedName = widget.entry.name;
  late var _savedNote = widget.entry.note;
  late var _savedAisle = widget.entry.aisleId;

  /// Saves when the app goes to the background or the tab closes, as the note
  /// screen does: the process may be killed before the sheet is closed.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _repo; // read now: ref can't be used in dispose
    _lifecycle = AppLifecycleListener(
      onHide: _save,
      onPause: _save,
      onDetach: _save,
      onInactive: kIsWeb ? _save : null,
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _save();
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  /// Writes what changed since the last save.
  void _save() {
    if (_deleted) return;
    final (listId, entry) = (widget.listId, widget.entry);
    var name = _name.text.trim();
    if (name.isEmpty) name = _savedName;
    final renamed = name != _savedName;
    if (renamed) _repo.renameEntry(listId, entry.id, _savedName = name);
    final note = _note.text.trim();
    if (note != _savedNote) {
      _repo.setEntryNote(listId, entry.id, _savedNote = note);
    }
    // A name given after the aisle was picked and saved learns the aisle too.
    if (_aisleId case final aisle?
        when aisle != _savedAisle || renamed && aisle != entry.aisleId) {
      _repo.setEntryAisle(
        listId,
        entry.renamed(name),
        _savedAisle = aisle,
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
