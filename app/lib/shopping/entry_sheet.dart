import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/household_repository.dart';
import '../data/models.dart';
import '../data/page_repository.dart';
import '../data/shopping_models.dart';
import '../data/shopping_repository.dart';
import '../folders/folder_list.dart' show currentUid;
import '../short_date.dart';
import 'item_key.dart';
import 'list_bar.dart';
import 'list_providers.dart';
import 'list_sections.dart';
import 'new_aisle.dart';
import 'store_filter.dart';

/// Opens [entry] of the list [page] for editing. [sheetKey] gives the list
/// [EntrySheetState.typed].
Future<void> showEntrySheet(
  BuildContext context, {
  required Page page,
  required ShoppingEntry entry,
  required List<String> aisleOrder,
  required GlobalKey<EntrySheetState> sheetKey,
}) {
  // The list's, as the sheet's own context goes with it. Found now: the list may
  // close while the sheet is still sliding away.
  final messenger = ScaffoldMessenger.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => EntrySheet(
      key: sheetKey,
      listId: page.id,
      entry: entry,
      aisleOrder: aisleOrder,
      messenger: messenger,
    ),
  );
}

/// One item's name, note, aisle and stores. Whatever way it is closed, what changed is
/// saved; only that is written, so an edit from the other phone isn't undone.
class EntrySheet extends ConsumerStatefulWidget {
  const EntrySheet({
    super.key,
    required this.listId,
    required this.entry,
    required this.aisleOrder,
    required this.messenger,
  });

  final String listId;

  /// As it was when the sheet opened.
  final ShoppingEntry entry;

  /// The order to offer the aisles in: aisle IDs, as on the list.
  final List<String> aisleOrder;
  final ScaffoldMessengerState messenger;

  static const nameFieldKey = ValueKey('entry-name');
  static const noteFieldKey = ValueKey('entry-note');
  static const aisleFieldKey = ValueKey('entry-aisle');

  @override
  ConsumerState<EntrySheet> createState() => EntrySheetState();
}

class EntrySheetState extends ConsumerState<EntrySheet> {
  late final _repo = ref.read(shoppingRepositoryProvider);
  late final _name = TextEditingController(text: widget.entry.name);
  late final _note = TextEditingController(text: widget.entry.note);

  /// The aisle picked here; null while it hasn't been touched.
  String? _aisleId;

  /// The picker's New aisle… line: a value no aisle has.
  static const _newAisle = '/new';

  /// Makes a fresh picker when it changes, showing the aisle as it is here. The
  /// picker itself keeps what was tapped, New aisle… included, and any way of
  /// changing that from outside counts as choosing an aisle.
  var _pickers = 0;
  bool _deleted = false;

  /// Its tags as shown, those of deleted stores among them.
  late final _tags = {...widget.entry.storeIds};

  /// What is stored, as far as this sheet knows.
  late var _savedName = widget.entry.name;
  late var _savedNote = widget.entry.note;
  late var _savedAisle = widget.entry.aisleId;
  late var _savedTags = {...widget.entry.storeIds};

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
    ref.listenManual(allMyPagesProvider, (_, next) => _onPages(next.value));
  }

  /// Closes when the list goes to its owner's Trash, with whatever is over the sheet:
  /// the list is then read-only. What changed is saved, as always.
  void _onPages(List<Page>? pages) {
    final uid = currentUid(ref);
    final readOnly = (pages ?? const <Page>[]).any(
      (p) => p.id == widget.listId && p.isReadOnlyFor(uid),
    );
    final route = ModalRoute.of(context);
    if (!readOnly || route == null || !route.isActive) return;
    Navigator.of(context)
      ..popUntil((r) => r == route)
      ..pop();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _save();
    _remember();
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  String get _typedName {
    final name = _name.text.trim();
    return name.isEmpty ? _savedName : name;
  }

  /// The item as it reads here, "milk (two)", if its name or note was changed since the
  /// sheet opened, even if that has been sent: once the list is no longer shared with
  /// me, the server may have refused it.
  String? get typed {
    final (name, note) = (_typedName, _note.text.trim());
    if (_deleted || (name == widget.entry.name && note == widget.entry.note)) {
      return null;
    }
    return note.isEmpty ? name : '$name ($note)';
  }

  /// Writes what changed since the last save, to the entry only: a name may be
  /// half typed, and every remembered name is suggested from then on.
  void _save() {
    if (_deleted) return;
    final (listId, entry) = (widget.listId, widget.entry);
    final (name, note) = (_typedName, _note.text.trim());
    final aisle = _aisleId ?? _savedAisle;
    if (name != _savedName) {
      _repo.renameEntry(listId, entry.id, _savedName = name, remember: false);
    }
    if (note != _savedNote) {
      _repo.setEntryNote(listId, entry.id, _savedNote = note);
    }
    if (aisle != _savedAisle) {
      _repo.setEntryAisle(
        listId,
        entry,
        _savedAisle = aisle,
        position: entry.position,
        remember: false,
      );
    }
    _repo.changeEntryStores(
      listId,
      entry,
      add: _tags.difference(_savedTags).toList(),
      remove: _savedTags.difference(_tags).toList(),
      remember: false,
    );
    _savedTags = {..._tags};
  }

  /// Remembers the finished name, aisle and tags, if they changed. A new name gets
  /// all the tags (owner, 2026-12-25); the same one, only what changed here.
  void _remember() {
    if (_deleted) return;
    final moved = _savedAisle != widget.entry.aisleId;
    final before = widget.entry.storeIds.toSet();
    final added = _savedTags.difference(before);
    final removed = before.difference(_savedTags);
    if (!moved &&
        added.isEmpty &&
        removed.isEmpty &&
        _savedName == widget.entry.name) {
      return;
    }
    final newItem = itemKey(_savedName) != itemKey(widget.entry.name);
    _repo.rememberItem(
      widget.listId,
      _savedName,
      aisleId: moved ? _savedAisle : null,
      addStoreIds: (newItem ? _savedTags : added).toList(),
      removeStoreIds: removed.toList(),
    );
  }

  void _pickAisle(String? id) {
    if (id == _newAisle) {
      unawaited(_makeAisle());
    } else {
      _aisleId = id;
    }
  }

  Future<void> _makeAisle() async {
    final made = await showNewAisleDialog(context, ref, widget.listId);
    if (!mounted) return;
    setState(() {
      _pickers++;
      if (made != null) _aisleId = made.id;
    });
  }

  void _delete() {
    _deleted = true;
    final (repo, listId) = (_repo, widget.listId);
    // The sheet, and so ref, is gone by the time of Undo.
    final container = ProviderScope.containerOf(context, listen: false);
    final me = currentUid(ref);
    // Undo brings back what the sheet shows, saved or not.
    final entry = widget.entry.edited(
      name: _typedName,
      note: _note.text.trim(),
      aisleId: _aisleId ?? _savedAisle,
      storeIds: _tags.toList(),
    );
    repo.deleteEntry(listId, entry.id);
    Navigator.pop(context);
    showListBar(
      widget.messenger,
      'Deleted ${entry.name}',
      onUndo: () => repo.restoreEntry(
        listId,
        entry,
        addedBy: _isOnList(container, entry.addedBy) ? entry.addedBy : me,
      ),
    );
  }

  /// Whether [uid] can open this list, as far as is known now: the rules refuse an
  /// item added by anyone else.
  bool _isOnList(ProviderContainer container, String uid) {
    final pages = container.read(allMyPagesProvider).value ?? const <Page>[];
    return pages.any(
      (p) =>
          p.id == widget.listId &&
          (p.isOwnedBy(uid) || p.sharedWith.contains(uid)),
    );
  }

  /// "Added by Sam, 27 Dec"; without the date while the server's time is on its way.
  String _addedBy() {
    final entry = widget.entry;
    final who = entry.addedBy == currentUid(ref)
        ? 'you'
        : nameOf(
            ref.watch(othersProvider).value ?? const <Person>[],
            entry.addedBy,
          );
    final at = entry.createdAt;
    return at == null ? 'Added by $who' : 'Added by $who, ${shortDate(at)}';
  }

  /// Whether anyone else is on this list.
  bool _isShared() => (ref.watch(allMyPagesProvider).value ?? const <Page>[])
      .any((p) => p.id == widget.listId && p.sharedWith.isNotEmpty);

  Widget _stores(List<Store> stores) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          spacing: 8,
          children: [
            Text('Stores', style: muted),
            if (taggedStores(_tags.toList(), stores).isEmpty)
              Text('Any store', style: muted),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final s in stores)
              FilterChip(
                label: Text(s.name),
                selected: _tags.contains(s.id),
                onSelected: (on) =>
                    setState(() => on ? _tags.add(s.id) : _tags.remove(s.id)),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final aisles = orderedAisles(
      widget.aisleOrder,
      ref.watch(aislesProvider(widget.listId)).value ?? const [],
    );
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
          KeyedSubtree(
            key: ValueKey(_pickers),
            child: DropdownButtonFormField<String>(
              key: EntrySheet.aisleFieldKey,
              isExpanded: true,
              initialValue: aisles.any((a) => a.id == now) ? now : '',
              decoration: const InputDecoration(labelText: 'Aisle'),
              items: [
                for (final a in aisles)
                  DropdownMenuItem(value: a.id, child: Text(a.name)),
                const DropdownMenuItem(value: '', child: Text('Other')),
                const DropdownMenuItem(
                  value: _newAisle,
                  child: Text('New aisle…'),
                ),
              ],
              onChanged: _pickAisle,
            ),
          ),
          if (ref.watch(storesProvider).value case final stores?
              when stores.isNotEmpty)
            _stores(stores),
          if (_isShared())
            Text(
              _addedBy(),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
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
