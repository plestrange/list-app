import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/positions.dart';
import '../data/shopping_models.dart';
import '../data/shopping_repository.dart';
import '../folders/folder_list.dart' show currentUid;
import 'item_key.dart';
import 'list_bar.dart';
import 'list_providers.dart';
import 'suggestions.dart';

/// Where things are added to [page], with the list itself, [child], below. While
/// something is typed, suggestions take the list's place: both don't fit above a
/// phone's keyboard. It sits at the top so a bar never covers it.
class AddBox extends ConsumerStatefulWidget {
  const AddBox({super.key, required this.page, required this.child});

  final Page page;
  final Widget child;

  static const fieldKey = ValueKey('add-item');

  @override
  ConsumerState<AddBox> createState() => _AddBoxState();
}

class _AddBoxState extends ConsumerState<AddBox> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Adds [name] unless it's still to buy, then waits for the next one.
  void _add(String name) {
    _focus.requestFocus();
    final clean = name.trim();
    if (clean.isEmpty) return;
    _text.clear();
    final id = widget.page.id;
    final key = itemKey(clean);
    for (final e
        in ref.read(entriesProvider(id)).value ?? const <ShoppingEntry>[]) {
      if (!e.checked && itemKey(e.name) == key) {
        showListBar(
          ScaffoldMessenger.of(context),
          '${e.name} is already on the list',
        );
        return;
      }
    }
    ref
        .read(shoppingRepositoryProvider)
        .addEntry(
          id,
          currentUid(ref),
          name: clean,
          // Items are shown alphabetically; nothing sorts by this.
          position: positionGap,
          aisleId: aisleFor(
            clean,
            remembered: ref.read(rememberedItemsProvider(id)).value ?? const [],
            aisles: ref.read(aislesProvider(id)).value ?? const [],
            rules: ref.read(aisleRulesProvider).value,
          ),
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
            hintText: 'Add an item',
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
            subtitle: Text(names[s.aisleId] ?? 'Other'),
            trailing: s.onList ? const Text('On list') : null,
            onTap: () => _add(s.name),
          ),
      ],
    );
  }
}
