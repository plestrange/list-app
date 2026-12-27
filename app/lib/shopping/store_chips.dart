import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/household_repository.dart';
import '../data/membership.dart';
import '../stores/new_store.dart';
import 'list_providers.dart';
import 'store_filter.dart';

/// Picks one of the list's stores with one tap: All, the stores used on this list,
/// then + Store for the household's others. Nothing without a household.
class StoreChips extends ConsumerWidget {
  const StoreChips({
    super.key,
    required this.listId,
    required this.selected,
    required this.onPick,
  });

  final String listId;

  /// Null = All.
  final Store? selected;

  /// Given the ID of the store tapped, or null for All.
  final void Function(String? storeId) onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stores = ref.watch(storesProvider);
    if (ref.watch(householdIdProvider).value == null ||
        (stores.hasError && !stores.hasValue)) {
      return const SizedBox.shrink();
    }
    final all = stores.value ?? const <Store>[];
    final used = {
      for (final s in storesUsed(
        all,
        ref.watch(entriesProvider(listId)).value ?? const [],
        ref.watch(rememberedItemsProvider(listId)).value ?? const [],
      ))
        s.id,
      ?selected?.id,
    };
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        spacing: 8,
        children: [
          ChoiceChip(
            label: const Text('All'),
            selected: selected == null,
            onSelected: (_) => onPick(null),
          ),
          for (final s in all)
            if (used.contains(s.id))
              ChoiceChip(
                label: Text(s.name),
                selected: s.id == selected?.id,
                onSelected: (_) => onPick(s.id),
              ),
          ActionChip(
            label: const Text('+ Store'),
            onPressed: ref.watch(storesKnownProvider)
                ? () => unawaited(
                    _pickOther(context, ref, [
                      for (final s in all)
                        if (!used.contains(s.id)) s,
                    ]),
                  )
                : null,
          ),
        ],
      ),
    );
  }

  Future<void> _pickOther(
    BuildContext context,
    WidgetRef ref,
    List<Store> others,
  ) async {
    const newStore = '';
    final chosen = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => ListView(
        shrinkWrap: true,
        children: [
          for (final s in others)
            ListTile(
              leading: const Icon(Icons.storefront_outlined),
              title: Text(s.name),
              onTap: () => Navigator.pop(sheet, s.id),
            ),
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('New store…'),
            onTap: () => Navigator.pop(sheet, newStore),
          ),
        ],
      ),
    );
    if (chosen == null || !context.mounted) return;
    final id = chosen == newStore
        ? (await showNewStoreDialog(context, ref))?.id
        : chosen;
    if (id != null && context.mounted) onPick(id);
  }
}
