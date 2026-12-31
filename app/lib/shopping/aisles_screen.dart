import 'dart:async';

import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/household_repository.dart';
import '../data/models.dart';
import '../data/page_repository.dart';
import '../data/shopping_models.dart';
import '../data/shopping_repository.dart';
import '../folders/folder_dialogs.dart';
import '../folders/folder_list.dart' show currentUid;
import '../sharing/shared_page.dart';
import '../sharing/trash_banner.dart';
import 'list_bar.dart';
import 'list_providers.dart';
import 'list_sections.dart';
import 'new_aisle.dart';
import 'store_chips.dart';
import 'store_filter.dart';

/// One list's aisles: add, rename, reorder and delete them. The order is the list's
/// own under All, and that store's under its chip; the rest is always the whole list's.
class AislesScreen extends ConsumerStatefulWidget {
  const AislesScreen({super.key, required this.pageId});

  final String pageId;

  @override
  ConsumerState<AislesScreen> createState() => _AislesScreenState();
}

class _AislesScreenState extends ConsumerState<AislesScreen> with SharedPage {
  @override
  String get sharedPageId => widget.pageId;

  late final _repo = ref.read(shoppingRepositoryProvider);

  /// The store chosen here (a null ID = All), apart from the list's own filter; null
  /// until a chip is tapped, and the list's filter counts.
  ({String? id})? _picked;

  String get _listId => widget.pageId;

  @override
  Widget build(BuildContext context) {
    final pages = ref.watch(allMyPagesProvider);
    final aisles = ref.watch(aislesProvider(_listId));
    // Watched so that deleting can count them.
    final entries = ref.watch(entriesProvider(_listId));
    final rules = ref.watch(aisleRulesProvider);
    final filter = ref.watch(storeFilterProvider(_listId));
    final stores = ref.watch(storesProvider);
    final others = ref.watch(othersProvider);
    // Waited for, so that no drag changes the wrong order.
    final (ready: storesReady, :store) = pickedStore(switch (_picked) {
      final picked? => AsyncData(picked.id),
      null => filter,
    }, stores);

    Page? page;
    for (final p in pages.value ?? const <Page>[]) {
      if (p.id == _listId && p.kind == PageKind.shopping) page = p;
    }
    if (page == null) {
      return _scaffold(
        pages.isLoading || closing ? _spinner : _message('List not found'),
      );
    }
    if (page.isReadOnlyFor(currentUid(ref))) {
      return _scaffold(
        Align(
          alignment: Alignment.topCenter,
          child: TrashBanner(
            page: page,
            ownerName: nameOf(others.value ?? const <Person>[], page.ownerUid),
          ),
        ),
      );
    }
    if ([aisles, entries].any((s) => s.hasError && !s.hasValue)) {
      return _scaffold(_message("Couldn't load the aisles"));
    }
    if (rules.isLoading ||
        !storesReady ||
        !aisles.hasValue ||
        !entries.hasValue) {
      return _scaffold(_spinner);
    }
    final order = page.aisleOrderFor(store?.id);
    final shown = orderedAisles(order, aisles.value!);
    return _scaffold(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StoreChips(
            listId: _listId,
            selected: store,
            onPick: (id) => setState(() => _picked = (id: id)),
          ),
          if (stores.value case final all? when all.isNotEmpty)
            _whoseOrder(store, page.storeAisleOrders[store?.id]),
          Expanded(
            child: shown.isEmpty
                ? _message('No aisles yet')
                : _list(order, shown, store),
          ),
        ],
      ),
      canAdd: true,
    );
  }

  static const _spinner = Center(child: CircularProgressIndicator());

  Widget _scaffold(Widget body, {bool canAdd = false}) => Scaffold(
    appBar: AppBar(title: const Text('Aisles')),
    floatingActionButton: canAdd
        ? FloatingActionButton.extended(
            onPressed: () => unawaited(_add()),
            icon: const Icon(Icons.add),
            label: const Text('Add an aisle'),
          )
        : null,
    body: body,
  );

  Widget _message(String text) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  /// Says whose order is showing. [own] is [store]'s, once it has one.
  Widget _whoseOrder(Store? store, List<String>? own) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            store == null
                ? "The list's order, for All and stores without their own"
                : own == null
                ? "Same as the list's order. Drag to change it for "
                      '${store.name} only'
                : "${store.name}'s own order",
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (store != null && own != null)
            TextButton(
              onPressed: () => _followList(store, own),
              child: const Text("Use the list's order"),
            ),
        ],
      ),
    );
  }

  void _followList(Store store, List<String> own) {
    final (repo, listId) = (_repo, _listId);
    repo.clearStoreAisleOrder(listId, store.id);
    _bar(
      "${store.name} now uses the list's order",
      onUndo: () => repo.setStoreAisleOrder(listId, store.id, own),
    );
  }

  void _reorder(Store? store, List<String> order) => store == null
      ? _repo.setAisleOrder(_listId, order)
      : _repo.setStoreAisleOrder(_listId, store.id, order);

  /// [shown] are the aisles as [order] puts them, which is [store]'s (null = All).
  Widget _list(List<String> order, List<Aisle> shown, Store? store) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      // Clear of the button.
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: shown.length,
      onReorderItem: (from, to) =>
          _reorder(store, reorderAisles(order, shown, from, to)),
      itemBuilder: (context, i) {
        final aisle = shown[i];
        return ListTile(
          key: ValueKey(aisle.id),
          title: Text(aisle.name),
          onTap: () => unawaited(_rename(aisle)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Delete ${aisle.name}',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _delete(aisle),
              ),
              ReorderableDragStartListener(
                index: i,
                child: Tooltip(
                  message: 'Reorder',
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Icon(Icons.drag_handle, color: muted),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _bar(String text, {VoidCallback? onUndo}) =>
      showListBar(ScaffoldMessenger.of(context), text, onUndo: onUndo);

  Future<void> _add() async {
    final made = await showNewAisleDialog(context, ref, _listId);
    if (made == null || !made.existed || !mounted) return;
    var name = 'Other';
    for (final a
        in ref.read(aislesProvider(_listId)).value ?? const <Aisle>[]) {
      if (a.id == made.id) name = a.name;
    }
    _bar('$name is already there');
  }

  Future<void> _rename(Aisle aisle) async {
    final name = await showNameDialog(
      context,
      title: 'Rename aisle',
      action: 'Save',
      initial: aisle.name,
    );
    if (name == null || name == aisle.name || !mounted) return;
    final other = isOtherName(name)
        ? 'Other'
        : aisleNamed([
            for (final a
                in ref.read(aislesProvider(_listId)).value ?? const <Aisle>[])
              if (a.id != aisle.id) a,
          ], name)?.name;
    if (other != null) {
      _bar('$other is already there');
      return;
    }
    _repo.renameAisle(_listId, aisle.id, name);
  }

  void _delete(Aisle aisle) {
    final entries =
        ref.read(entriesProvider(_listId)).value ?? const <ShoppingEntry>[];
    final count = entries
        .where((e) => !e.checked && e.aisleId == aisle.id)
        .length;
    final moved = switch (count) {
      0 => '',
      1 => '. 1 item is now in Other',
      _ => '. $count items are now in Other',
    };
    // The bar outlives this screen, and with it ref.
    final container = ProviderScope.containerOf(context, listen: false);
    final (repo, listId) = (_repo, _listId);
    repo.deleteAisle(listId, aisle.id);
    _bar(
      'Deleted ${aisle.name}$moved',
      onUndo: () {
        final now = container.read(aislesProvider(listId)).value;
        final taken = aisleNamed(now ?? const [], aisle.name);
        if (taken == null) {
          repo.restoreAisle(listId, aisle);
          return;
        }
        // Another aisle has the name by now: its items go there instead.
        for (final e
            in container.read(entriesProvider(listId)).value ??
                const <ShoppingEntry>[]) {
          if (e.checked || e.aisleId != aisle.id) continue;
          repo.setEntryAisle(
            listId,
            e,
            taken.id,
            position: e.position,
            remember: false,
          );
        }
      },
    );
  }
}
