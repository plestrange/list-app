import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/household_repository.dart';
import '../data/membership.dart';
import '../data/positions.dart';
import '../folders/folder_dialogs.dart';
import '../shopping/list_bar.dart';
import 'new_store.dart';

/// The household's stores: add, rename, reorder and delete them. They are shared by
/// every list.
class StoresScreen extends ConsumerWidget {
  const StoresScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final household = ref.watch(householdIdProvider);
    final stores = ref.watch(storesProvider);
    final known = ref.watch(storesKnownProvider);
    final hid = household.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Stores')),
      floatingActionButton: hid == null || !known
          ? null
          : FloatingActionButton.extended(
              onPressed: () => unawaited(_add(context, ref)),
              icon: const Icon(Icons.add),
              label: const Text('Add a store'),
            ),
      body: switch ((household, stores)) {
        (AsyncValue(hasError: true, hasValue: false), _) ||
        (
          _,
          AsyncValue(hasError: true, hasValue: false),
        ) => _message(context, "Couldn't load your stores"),
        (AsyncValue(hasValue: true), _) when hid == null => _message(
          context,
          'Stores need a household, set up in the Firebase console',
        ),
        (_, AsyncValue(value: final all?)) when known =>
          all.isEmpty
              ? _message(context, 'No stores yet')
              : _list(context, ref, hid!, all),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Widget _message(BuildContext context, String text) {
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

  Widget _list(
    BuildContext context,
    WidgetRef ref,
    String hid,
    List<Store> stores,
  ) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      // Clear of the button.
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: stores.length,
      onReorderItem: (from, to) => _reorder(
        ref.read(householdRepositoryProvider),
        hid,
        stores,
        from,
        // onReorderItem already adjusts for the removal; moveItem expects the
        // unadjusted index.
        to >= from ? to + 1 : to,
      ),
      itemBuilder: (context, i) {
        final store = stores[i];
        return ListTile(
          key: ValueKey(store.id),
          leading: const Icon(Icons.storefront_outlined),
          title: Text(store.name),
          onTap: () => unawaited(_rename(context, ref, hid, store)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Delete ${store.name}',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _delete(context, ref, hid, store),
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

  void _alreadyThere(BuildContext context, Store store) => showListBar(
    ScaffoldMessenger.of(context),
    '${store.name} is already there',
  );

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final made = await showNewStoreDialog(context, ref);
    if (made == null || !made.existed || !context.mounted) return;
    for (final s in ref.read(storesProvider).value ?? const <Store>[]) {
      if (s.id == made.id) _alreadyThere(context, s);
    }
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    String hid,
    Store store,
  ) async {
    final name = await showNameDialog(
      context,
      title: 'Rename store',
      action: 'Save',
      initial: store.name,
    );
    if (name == null || name == store.name || !context.mounted) return;
    final others = [
      for (final s in ref.read(storesProvider).value ?? const <Store>[])
        if (s.id != store.id) s,
    ];
    if (storeNamed(others, name) case final other?) {
      _alreadyThere(context, other);
      return;
    }
    ref.read(householdRepositoryProvider).renameStore(hid, store.id, name);
  }

  void _delete(BuildContext context, WidgetRef ref, String hid, Store store) {
    final repo = ref.read(householdRepositoryProvider)
      ..deleteStore(hid, store.id);
    showListBar(
      ScaffoldMessenger.of(context),
      'Deleted ${store.name}',
      onUndo: () => repo.restoreStore(hid, store),
    );
  }

  static void _reorder(
    HouseholdRepository repo,
    String hid,
    List<Store> stores,
    int from,
    int to,
  ) {
    final moved = moveItem<Store>(stores, (s) => s.position, from, to);
    if (moved.position case final position?) {
      repo.setStorePosition(hid, stores[from].id, position);
      return;
    }
    final positions = respaced(moved.order.length);
    for (final (i, s) in moved.order.indexed) {
      repo.setStorePosition(hid, s.id, positions[i]);
    }
  }
}
