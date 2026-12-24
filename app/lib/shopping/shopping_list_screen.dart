import 'dart:async';

import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/page_repository.dart';
import '../data/shopping_models.dart';
import '../data/shopping_repository.dart';
import '../folders/folder_dialogs.dart';
import '../folders/trash_undo.dart';
import '../notes/move_to_folder.dart';
import 'add_box.dart';
import 'entry_sheet.dart';
import 'list_providers.dart';
import 'list_sections.dart';

/// One shopping list: what's still to buy, under its aisles.
class ShoppingListScreen extends ConsumerStatefulWidget {
  const ShoppingListScreen({super.key, required this.pageId});

  final String pageId;

  @override
  ConsumerState<ShoppingListScreen> createState() => _ShoppingListScreenState();
}

class _ShoppingListScreenState extends ConsumerState<ShoppingListScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(
      ref.read(shoppingRepositoryProvider).deleteOldChecked(widget.pageId),
    );
  }

  Future<void> _rename(Page page) async {
    final name = await showNameDialog(
      context,
      title: 'Rename list',
      action: 'Save',
      initial: page.title,
    );
    if (name == null || !mounted) return;
    unawaited(
      ref
          .read(pageRepositoryProvider)
          .setTitle(page.id, name)
          .catchError((Object e) => debugPrint('Could not rename: $e')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.pageId;
    final pages = ref.watch(allMyPagesProvider);
    final aisles = ref.watch(aislesProvider(id));
    final entries = ref.watch(entriesProvider(id));
    // Watched here so both are ready before anything can be added.
    final remembered = ref.watch(rememberedItemsProvider(id));
    final rules = ref.watch(aisleRulesProvider);

    Page? page;
    for (final p in pages.value ?? const <Page>[]) {
      if (p.id == id && p.kind == PageKind.shopping) page = p;
    }
    if (page == null) {
      return _message(
        pages.isLoading
            ? const CircularProgressIndicator()
            : const Text('List not found'),
      );
    }
    final streams = [aisles, entries, remembered];
    if (streams.any((s) => s.hasError && !s.hasValue)) {
      return _message(const Text("Couldn't open this list"));
    }
    if (rules.isLoading || !streams.every((s) => s.hasValue)) {
      return _message(const CircularProgressIndicator());
    }
    return _scaffold(page, sectionsOf(page, aisles.value!, entries.value!));
  }

  Widget _message(Widget child) => Scaffold(
    appBar: AppBar(),
    body: Center(child: child),
  );

  Widget _scaffold(Page page, List<ListSection> sections) => Scaffold(
    appBar: AppBar(
      title: Text(page.displayTitle),
      actions: [
        PopupMenuButton<void>(
          tooltip: 'List menu',
          itemBuilder: (_) => [
            PopupMenuItem<void>(
              onTap: () => unawaited(_rename(page)),
              child: const Text('Rename'),
            ),
            PopupMenuItem<void>(
              onTap: () => unawaited(pickFolderAndMove(context, ref, page)),
              child: const Text('Move to folder'),
            ),
            PopupMenuItem<void>(
              onTap: () => unawaited(
                trashAndLeave(
                  context,
                  ref.read(pageRepositoryProvider),
                  page.id,
                ),
              ),
              child: const Text('Delete'),
            ),
          ],
        ),
      ],
    ),
    body: AddBox(page: page, child: _items(page, sections)),
  );

  Widget _items(Page page, List<ListSection> sections) {
    final theme = Theme.of(context);
    if (sections.isEmpty) {
      return Center(
        child: Text(
          'Nothing to buy',
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return CustomScrollView(
      slivers: [
        for (final s in sections) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Semantics(
                header: true,
                child: Text(
                  s.aisle?.name ?? 'Other',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ),
          ),
          SliverList.builder(
            itemCount: s.entries.length,
            itemBuilder: (_, i) => _row(page, s.entries[i]),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 88)),
      ],
    );
  }

  Widget _row(Page page, ShoppingEntry entry) => ListTile(
    key: ValueKey(entry.id),
    title: Text(entry.name),
    subtitle: entry.note.isEmpty ? null : Text(entry.note),
    onTap: () => unawaited(showEntrySheet(context, page: page, entry: entry)),
  );
}
