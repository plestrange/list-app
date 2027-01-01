import 'dart:async';

import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/folder_repository.dart';
import '../data/household_repository.dart';
import '../data/models.dart';
import '../data/page_repository.dart';
import '../data/shopping_models.dart';
import '../data/shopping_repository.dart';
import '../folders/folder_dialogs.dart';
import '../folders/folder_list.dart' show currentUid;
import '../folders/trash_undo.dart';
import '../home/home_sections.dart' show pagesIn, placementAfter;
import '../notes/move_to_folder.dart';
import '../sharing/share_menu.dart';
import '../sharing/shared_page.dart';
import '../sharing/trash_banner.dart';
import 'add_box.dart';
import 'entry_sheet.dart';
import 'list_bar.dart';
import 'list_providers.dart';
import 'list_sections.dart';
import 'check_history.dart';
import 'store_chips.dart';
import 'store_filter.dart';

/// One shopping list: what's still to buy, under its aisles.
class ShoppingListScreen extends ConsumerStatefulWidget {
  const ShoppingListScreen({super.key, required this.pageId});

  final String pageId;

  @override
  ConsumerState<ShoppingListScreen> createState() => _ShoppingListScreenState();
}

class _ShoppingListScreenState extends ConsumerState<ShoppingListScreen>
    with SharedPage {
  @override
  String get sharedPageId => widget.pageId;

  /// What is being typed in the add box.
  final _adding = TextEditingController();

  /// The item's sheet opened last. A new key for each: one can be opened while the one
  /// before is still sliding away.
  GlobalKey<EntrySheetState>? _sheet;

  final _history = CheckHistory();
  late final ShoppingRepository _repo;
  late ScaffoldMessengerState _messenger;

  /// The list as last shown.
  Page? _shown;

  /// The Checked bar, while it shows.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _bar;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(shoppingRepositoryProvider);
    unawaited(_repo.deleteOldChecked(widget.pageId));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.of(context);
  }

  /// Keeps what I was typing, here or in an item's sheet, in a private note: the list
  /// no longer takes it.
  @override
  void beforeClosing() {
    final page = _shown;
    final adding = _adding.text.trim();
    final typed = [?_sheet?.currentState?.typed, if (adding.isNotEmpty) adding];
    if (page == null || typed.isEmpty) return;
    final uid = currentUid(ref);
    final folders = ref.read(foldersProvider).value ?? const <Folder>[];
    final title = 'Typed in ${page.displayTitle}';
    final made = ref
        .read(pageRepositoryProvider)
        .createNote(
          uid,
          placement: placementAfter(
            pagesIn(
              ref.read(allMyPagesProvider).value ?? const <Page>[],
              uid,
              {for (final f in folders) f.id},
              null,
              DateTime.now(),
            ),
            uid,
            null,
          ),
          title: title,
          body: [for (final item in typed) '- [ ] $item'].join('\n'),
        );
    // Said after the aisles screen, if it's over this one, has said its own.
    unawaited(made.then((_) => typingKept(title)));
  }

  @override
  void dispose() {
    _adding.dispose();
    // Its history goes with this screen. Not at once: the tree is locked here.
    scheduleMicrotask(() {
      if (_messenger.mounted) _bar?.close();
    });
    super.dispose();
  }

  void _check(ShoppingEntry entry) {
    _repo.checkEntry(widget.pageId, entry.id, currentUid(ref));
    _history.add(entry.id);
    _showChecked(entry);
  }

  void _showChecked(ShoppingEntry entry) {
    final bar = showListBar(
      _messenger,
      'Checked ${entry.name}',
      onUndo: () => _undo(entry.id),
    );
    _bar = bar;
    unawaited(
      bar.closed.then((_) {
        if (_bar == bar) _bar = null;
      }),
    );
  }

  /// Puts back [entryId], if that can still be done, and offers the check before.
  void _undo(String entryId) {
    if (!mounted) return;
    final entries =
        ref.read(entriesProvider(widget.pageId)).value ??
        const <ShoppingEntry>[];
    final uid = currentUid(ref);
    if (_history.latest(entries, uid)?.id == entryId) {
      _repo.undoCheck(widget.pageId, entryId);
      _history.remove(entryId);
    }
    if (_history.latest(entries, uid) case final before?) _showChecked(before);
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
    final picked = ref.watch(storeFilterProvider(id));
    final stores = ref.watch(storesProvider);
    ref.watch(othersProvider); // for the menu and the banner

    Page? page;
    for (final p in pages.value ?? const <Page>[]) {
      if (p.id == id && p.kind == PageKind.shopping) page = p;
    }
    if (page != null) _shown = page;
    if (page == null) {
      return _message(
        pages.isLoading || closing
            ? const CircularProgressIndicator()
            : const Text('List not found'),
      );
    }
    final streams = [aisles, entries, remembered];
    if (streams.any((s) => s.hasError && !s.hasValue)) {
      return _message(const Text("Couldn't open this list"));
    }
    // Waited for, so that nothing is added without its tag.
    final (ready: storesReady, :store) = pickedStore(picked, stores);
    if (rules.isLoading || !storesReady || !streams.every((s) => s.hasValue)) {
      return _message(const CircularProgressIndicator());
    }
    final all = stores.value ?? const <Store>[];
    final sections = sectionsOf(page, aisles.value!, [
      for (final e in entries.value!)
        if (showsAt(store?.id, e.storeIds, all)) e,
    ], storeId: store?.id);
    return _scaffold(
      page,
      sections,
      store,
      all,
      readOnly: page.isReadOnlyFor(currentUid(ref)),
    );
  }

  Widget _message(Widget child) => Scaffold(
    appBar: AppBar(),
    body: Center(child: child),
  );

  /// [store] is the one the list is filtered to (null = All), of [stores].
  Widget _scaffold(
    Page page,
    List<ListSection> sections,
    Store? store,
    List<Store> stores, {
    required bool readOnly,
  }) => Scaffold(
    appBar: AppBar(
      title: Text(page.displayTitle),
      actions: [
        PopupMenuButton<void>(
          tooltip: 'List menu',
          itemBuilder: (_) => [
            if (!readOnly) ...[
              PopupMenuItem<void>(
                onTap: () => unawaited(_rename(page)),
                child: const Text('Rename'),
              ),
              PopupMenuItem<void>(
                onTap: () => unawaited(context.push('/list/${page.id}/aisles')),
                child: const Text('Aisles'),
              ),
              PopupMenuItem<void>(
                onTap: () => unawaited(context.push('/stores')),
                child: const Text('Stores'),
              ),
            ],
            PopupMenuItem<void>(
              onTap: () => unawaited(pickFolderAndMove(context, ref, page)),
              child: const Text('Move to folder'),
            ),
            ...sharingItems(
              context,
              ref,
              page,
              beforeLeaving: () async => leaving(),
            ),
            if (page.isOwnedBy(currentUid(ref)))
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
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (readOnly)
          TrashBanner(
            page: page,
            ownerName: nameOf(
              ref.read(othersProvider).value ?? const <Person>[],
              page.ownerUid,
            ),
          ),
        StoreChips(
          listId: page.id,
          selected: store,
          onPick: ref.read(storeFilterProvider(page.id).notifier).pick,
        ),
        Expanded(
          child: readOnly
              ? _items(page, sections, store, stores, readOnly: true)
              : AddBox(
                  page: page,
                  controller: _adding,
                  store: store,
                  child: _items(page, sections, store, stores, readOnly: false),
                ),
        ),
      ],
    ),
  );

  Widget _items(
    Page page,
    List<ListSection> sections,
    Store? store,
    List<Store> stores, {
    required bool readOnly,
  }) {
    final theme = Theme.of(context);
    if (sections.isEmpty) {
      return Center(
        child: Text(
          store == null ? 'Nothing to buy' : 'Nothing to buy at ${store.name}',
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
            itemBuilder: (_, i) =>
                _row(page, s.entries[i], store, stores, readOnly: readOnly),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 88)),
      ],
    );
  }

  Widget _row(
    Page page,
    ShoppingEntry entry,
    Store? store,
    List<Store> stores, {
    required bool readOnly,
  }) {
    // Filtered, the store is known already.
    final tagged = store == null
        ? taggedStores(entry.storeIds, stores).map((s) => s.name).join(', ')
        : '';
    final details = [
      if (entry.note.isNotEmpty) entry.note,
      if (tagged.isNotEmpty) tagged,
    ].join(' · ');
    return ListTile(
      key: ValueKey(entry.id),
      leading: Checkbox(
        value: false,
        semanticLabel: 'Check off ${entry.name}',
        onChanged: readOnly ? null : (_) => _check(entry),
      ),
      title: Text(entry.name),
      subtitle: details.isEmpty ? null : Text(details),
      onTap: readOnly
          ? null
          : () => unawaited(
              showEntrySheet(
                context,
                page: page,
                entry: entry,
                aisleOrder: page.aisleOrderFor(store?.id),
                sheetKey: _sheet = GlobalKey(),
              ),
            ),
    );
  }
}
