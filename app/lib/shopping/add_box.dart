import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/household_repository.dart';
import '../data/models.dart';
import '../data/positions.dart';
import '../data/shopping_models.dart';
import '../data/shopping_repository.dart';
import '../folders/folder_list.dart' show currentUid;
import 'item_key.dart';
import 'list_bar.dart';
import 'list_providers.dart';
import 'store_filter.dart';
import 'suggestions.dart';

/// Where things are added to [page], with the list itself, [child], below. While
/// something is typed, suggestions take the list's place: both don't fit above a
/// phone's keyboard. It sits at the top so a bar never covers it.
class AddBox extends ConsumerStatefulWidget {
  const AddBox({
    super.key,
    required this.page,
    required this.controller,
    required this.store,
    required this.child,
  });

  final Page page;

  /// What is being typed. The list's, which outlives this box: it goes while the list
  /// is in Trash.
  final TextEditingController controller;

  /// The store the list is filtered to, which what's added gets tagged with; null =
  /// All.
  final Store? store;
  final Widget child;

  static const fieldKey = ValueKey('add-item');

  @override
  ConsumerState<AddBox> createState() => _AddBoxState();
}

class _AddBoxState extends ConsumerState<AddBox> {
  late final _text = widget.controller;
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _text.addListener(_typed);
  }

  void _typed() => setState(() {});

  @override
  void dispose() {
    _text.removeListener(_typed);
    _focus.dispose();
    super.dispose();
  }

  /// Adds [name] unless it's still to buy, then waits for the next one. If it is but
  /// the filter hides it, it gains the store instead.
  void _add(String name) {
    _focus.requestFocus();
    final clean = name.trim();
    if (clean.isEmpty) return;
    _text.clear();
    final id = widget.page.id;
    final key = itemKey(clean);
    final repo = ref.read(shoppingRepositoryProvider);
    final store = widget.store;
    final stores = ref.read(storesProvider).value ?? const <Store>[];
    final toBuy = [
      for (final e
          in ref.read(entriesProvider(id)).value ?? const <ShoppingEntry>[])
        if (!e.checked && itemKey(e.name) == key) e,
    ];
    if (toBuy.isNotEmpty) {
      final showing = toBuy.where(
        (e) => showsAt(store?.id, e.storeIds, stores),
      );
      final String message;
      if (store == null || showing.isNotEmpty) {
        message = '${showing.first.name} is already on the list';
      } else {
        final hidden = toBuy.first;
        repo.changeEntryStores(id, hidden, add: [store.id]);
        message =
            '${hidden.name} was already on the list, now also for ${store.name}';
      }
      showListBar(ScaffoldMessenger.of(context), message);
      return;
    }
    final remembered =
        ref.read(rememberedItemsProvider(id)).value ?? const <RememberedItem>[];
    repo.addEntry(
      id,
      currentUid(ref),
      name: clean,
      // Items are shown alphabetically; nothing sorts by this.
      position: positionGap,
      aisleId: aisleFor(
        clean,
        remembered: remembered,
        aisles: ref.read(aislesProvider(id)).value ?? const [],
        rules: ref.read(aisleRulesProvider).value,
      ),
      storeIds: storeIdsFor(clean, remembered),
      filterStoreId: store?.id,
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: TextField(
          key: AddBox.fieldKey,
          controller: _text,
          focusNode: _focus,
          textInputAction: TextInputAction.done,
          // Instead of the default, which would close the keyboard.
          onEditingComplete: () => _add(_text.text),
          decoration: InputDecoration(
            hintText: switch (widget.store) {
              final store? => 'Add an item for ${store.name}',
              null => 'Add an item',
            },
            suffixIcon: _text.text.trim().isEmpty
                ? null
                : IconButton(
                    tooltip: 'Add',
                    icon: const Icon(Icons.add),
                    onPressed: () => _add(_text.text),
                  ),
          ),
        ),
      ),
      Expanded(
        child: _text.text.trim().isEmpty ? widget.child : _suggestions(),
      ),
    ],
  );

  Widget _suggestions() {
    final id = widget.page.id;
    final aisles = ref.watch(aislesProvider(id)).value ?? const [];
    final names = {for (final a in aisles) a.id: a.name};
    final stores = ref.watch(storesProvider).value ?? const <Store>[];
    final found = suggest(
      _text.text,
      remembered: ref.watch(rememberedItemsProvider(id)).value ?? const [],
      entries: ref.watch(entriesProvider(id)).value ?? const [],
      aisles: aisles,
      rules: ref.watch(aisleRulesProvider).value,
    );
    return ListView(
      children: [
        for (final s in found)
          ListTile(
            title: Text(s.name),
            subtitle: Text(
              [
                names[s.aisleId] ?? 'Other',
                if (taggedStores(s.storeIds, stores) case final tagged
                    when tagged.isNotEmpty)
                  tagged.map((s) => s.name).join(', '),
              ].join(' · '),
            ),
            trailing: s.onList ? const Text('On list') : null,
            onTap: () => _add(s.name),
          ),
      ],
    );
  }
}
