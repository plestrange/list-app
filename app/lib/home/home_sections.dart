import 'dart:async';

import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:flutter/material.dart' hide Page;
import 'package:flutter/rendering.dart' show RenderMetaData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/folder_repository.dart';
import '../data/models.dart';
import '../data/page_repository.dart';
import '../data/positions.dart';
import '../data/shopping_repository.dart';
import '../data/user_repository.dart';
import '../folders/folder_dialogs.dart';
import '../folders/folder_list.dart';
import '../folders/sort_menu.dart';
import '../shopping/list_bar.dart' show barTime;
import '../shopping/list_providers.dart';
import '../shopping/new_list_dialog.dart';
import 'collapsed_sections.dart';
import 'home_tab.dart';
import 'page_card.dart';
import 'reorder_folders_dialog.dart';

/// The pages shown in a section at [now]: those [Page.showsFor] me, in [folderId]
/// (null = Unfiled, which also takes pages whose folder is gone).
List<Page> pagesIn(
  List<Page> pages,
  String uid,
  Set<String> folderIds,
  String? folderId,
  DateTime now,
) => [
  for (final p in pages)
    if (p.showsFor(uid, now) && p.folderIdFor(uid, folderIds) == folderId) p,
];

/// Makes a note at the end of [folderId] (null = Unfiled) and opens it for
/// editing.
Future<void> newNoteIn(
  WidgetRef ref,
  BuildContext context,
  String? folderId,
  List<Page> inFolder,
) async {
  final uid = currentUid(ref);
  final id = await ref
      .read(pageRepositoryProvider)
      .createNote(uid, placement: placementAfter(inFolder, uid, folderId));
  if (context.mounted) await context.push('/note/$id?edit=1');
}

/// Asks for a new shopping list's name and aisles, makes it at the end of
/// [folderId] (null = Unfiled) and opens it.
Future<void> newListIn(
  WidgetRef ref,
  BuildContext context,
  String? folderId,
  List<Page> inFolder,
) async {
  final uid = currentUid(ref);
  final lists = ref.read(shoppingRepositoryProvider);
  final rules = await ref.read(aisleRulesProvider.future);
  if (!context.mounted) return;
  final made = await showNewListDialog(context, hasRules: rules != null);
  if (made == null) return;
  final id = lists.createList(
    uid,
    placement: placementAfter(inFolder, uid, folderId),
    title: made.name,
    starterAisles: made.groceryAisles ? rules?.aisles ?? const [] : const [],
  );
  if (context.mounted) await context.push('/list/$id');
}

/// The end of [folderId], which holds [inFolder].
Placement placementAfter(List<Page> inFolder, String uid, String? folderId) {
  double? last;
  for (final p in inFolder) {
    final at = p.placementFor(uid)?.position;
    if (at != null && (last == null || at > last)) last = at;
  }
  return Placement(folderId: folderId, position: positionAfter(last));
}

/// The home body: each folder as a collapsible section of preview cards, in
/// folder order, then Unfiled. Only pages of [tab]'s kind show, and except on
/// Everything only folders holding one.
class HomeSections extends ConsumerWidget {
  const HomeSections({super.key, required this.tab});

  final HomeTab tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = currentUid(ref);
    final folders = ref.watch(foldersProvider);
    final pages = ref.watch(myPagesProvider);
    final everyPage = ref.watch(allMyPagesProvider).value ?? const <Page>[];
    final collapsed = ref.watch(collapsedSectionsProvider);
    // Not waiting on the collapsed sections: they're a device-only nicety, so
    // until (or unless) that read answers, every section shows expanded.
    if (folders.isLoading || pages.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final folderList = folders.value ?? const <Folder>[];
    final ids = {for (final f in folderList) f.id};
    final all = pages.value ?? const <Page>[];
    final shut = collapsed.value ?? const <String>{};
    final unfiledSort = ref.watch(unfiledSortProvider).value ?? SortMode.manual;

    final now = DateTime.now();

    final slivers = <Widget>[];
    void section(Folder? folder) {
      final id = folder?.id ?? unfiledId;
      final everyKind = pagesIn(all, uid, ids, folder?.id, now);
      final inIt = [
        for (final p in everyKind)
          if (tab.shows(p.kind)) p,
      ];
      if (inIt.isEmpty && tab != HomeTab.everything) return;
      final mode = folder?.sortMode ?? unfiledSort;
      final open = !shut.contains(id);
      slivers.add(
        SliverToBoxAdapter(
          child: _SectionHeader(
            key: ValueKey('section-$id'),
            folder: folder,
            tab: tab,
            count: inIt.length,
            open: open,
            mode: mode,
            pages: everyPage,
            inFolder: pagesIn(everyPage, uid, ids, folder?.id, now),
          ),
        ),
      );
      if (!open) return;
      if (inIt.isEmpty) {
        slivers.add(const SliverToBoxAdapter(child: _Empty()));
        return;
      }
      final sorted = sortPages(inIt, mode, uid);
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisExtent: cardHeight,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            delegate: SliverChildBuilderDelegate((context, i) {
              final card = PageCard(
                page: sorted[i],
                isNew: sorted[i].isNewFor(uid),
                onTap: () => unawaited(context.push(sorted[i].path)),
              );
              if (mode != SortMode.manual) {
                return KeyedSubtree(key: ValueKey(sorted[i].id), child: card);
              }
              return _DraggableCard(
                key: ValueKey(sorted[i].id),
                pageId: sorted[i].id,
                onDroppedOn: (targetId) {
                  // Among all the folder's pages, so that one this tab hides
                  // keeps its place.
                  final order = sortPages(everyKind, mode, uid);
                  final from = order.indexWhere((p) => p.id == sorted[i].id);
                  final to = order.indexWhere((p) => p.id == targetId);
                  // Another section, or itself.
                  if (to < 0 || to == from) return;
                  unawaited(
                    reorderPages(
                      ref.read(pageRepositoryProvider),
                      uid,
                      order,
                      from,
                      // This card takes the target's place.
                      to > from ? to + 1 : to,
                    ),
                  );
                },
                child: card,
              );
            }, childCount: sorted.length),
          ),
        ),
      );
    }

    for (final f in folderList) {
      section(f);
    }
    section(null);
    if (slivers.isEmpty) {
      final theme = Theme.of(context);
      return Center(
        child: Text(
          tab == HomeTab.lists ? 'No shopping lists yet' : 'No notes yet',
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    // Room under the last section for the + button.
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 88)));
    return CustomScrollView(
      // Each tab keeps its own place.
      key: PageStorageKey('home-${tab.name}'),
      slivers: slivers,
    );
  }
}

/// In manual sort: long-press a card and drop it on another to move it there.
/// Holding it near the top or bottom edge scrolls the list, so a card can go
/// further than one screen.
class _DraggableCard extends StatefulWidget {
  const _DraggableCard({
    super.key,
    required this.pageId,
    required this.onDroppedOn,
    required this.child,
  });

  final String pageId;

  /// Called on the dragged card with the ID of the card it was let go over.
  final void Function(String targetId) onDroppedOn;
  final Widget child;

  @override
  State<_DraggableCard> createState() => _DraggableCardState();
}

class _DraggableCardState extends State<_DraggableCard>
    with AutomaticKeepAliveClientMixin {
  static const _edge = 64.0; // how close to the top or bottom starts scrolling
  static const _step = 12.0; // pixels per frame, about 750 a second

  ScrollableState? _scrollable;
  Offset? _pointer;
  Timer? _timer;
  bool _dragging = false;

  // Kept alive while dragged: the grid would otherwise dispose this card once
  // it scrolls out of view, ending the drag's scrolling.
  @override
  bool get wantKeepAlive => _dragging;

  void _start() {
    _scrollable = Scrollable.of(context);
    _dragging = true;
    updateKeepAlive();
    // Rechecked every frame, so a finger held still at the edge keeps going.
    _timer = Timer.periodic(const Duration(milliseconds: 16), (_) => _tick());
  }

  void _tick() {
    final scrollable = _scrollable;
    final at = _pointer;
    final box = scrollable?.context.findRenderObject();
    if (scrollable == null || at == null || box is! RenderBox) return;
    if (!box.hasSize) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;
    final step = at.dy > bottom - _edge
        ? _step
        : at.dy < top + _edge
        ? -_step
        : 0.0;
    if (step == 0) return;
    final position = scrollable.position;
    final to = (position.pixels + step).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (to != position.pixels) position.jumpTo(to);
  }

  /// Finds the card under the finger where it was let go, by hit-testing then
  /// and there: Flutter only re-checks drop targets when the pointer moves, so
  /// after the list scrolled under a still finger its target is stale.
  void _drop() {
    final at = _pointer;
    if (at == null || !mounted) return;
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, at, View.of(context).viewId);
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderMetaData) {
        final id = target.metaData;
        if (id is String && id != widget.pageId) widget.onDroppedOn(id);
        return;
      }
    }
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    _pointer = null;
    if (_dragging) {
      _dragging = false;
      if (mounted) updateKeepAlive();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // Tagged so _drop can tell which card is under the finger.
    final child = MetaData(
      metaData: widget.pageId,
      behavior: HitTestBehavior.translucent,
      child: widget.child,
    );
    return LayoutBuilder(
      builder: (context, constraints) => DragTarget<String>(
        // Only for the highlight; the move itself happens in _drop.
        onWillAcceptWithDetails: (details) => details.data != widget.pageId,
        builder: (context, candidates, _) => LongPressDraggable<String>(
          data: widget.pageId,
          onDragStarted: _start,
          onDragUpdate: (details) => _pointer = details.globalPosition,
          onDragEnd: (_) {
            _drop();
            _stop();
          },
          feedback: Material(
            color: Colors.transparent,
            elevation: 6,
            child: SizedBox(width: constraints.maxWidth, child: child),
          ),
          childWhenDragging: Opacity(opacity: 0.3, child: child),
          child: candidates.isEmpty
              ? child
              : DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).colorScheme.primary,
                      width: 2,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: child,
                ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Text(
        'Nothing here yet',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _SectionHeader extends ConsumerWidget {
  const _SectionHeader({
    super.key,
    required this.folder,
    required this.tab,
    required this.count,
    required this.open,
    required this.mode,
    required this.pages,
    required this.inFolder,
  });

  /// Null for Unfiled.
  final Folder? folder;
  final HomeTab tab;
  final int count;
  final bool open;
  final SortMode mode;

  /// All of this person's pages, whatever their kind (a folder delete moves its
  /// pages, and Undo needs them back); [inFolder] is this section's. [count] is
  /// of the pages shown, which may be fewer.
  final List<Page> pages;
  final List<Page> inFolder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final uid = currentUid(ref);
    final f = folder;

    Future<void> pickSort() async {
      final picked = await showSortDialog(context, mode);
      if (picked == null || picked == mode) return;
      if (f == null) {
        await ref.read(userRepositoryProvider).setUnfiledSort(uid, picked);
      } else {
        await ref.read(folderRepositoryProvider).setSortMode(f.id, picked);
      }
    }

    Future<void> rename() async {
      final name = await showRenameDialog(context, f!.name);
      if (name == null) return;
      await ref.read(folderRepositoryProvider).rename(f.id, name);
    }

    Future<void> delete() async {
      final target = f!;
      if (!await confirmDeleteFolder(context, target.name)) return;
      if (!context.mounted) return;
      final repo = ref.read(folderRepositoryProvider);
      final messenger = ScaffoldMessenger.of(context);
      await repo.deleteFolder(uid, target, pages);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Folder deleted'),
            duration: barTime,
            // Flutter otherwise keeps a bar with an action until it's tapped.
            persist: false,
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () => repo.restoreFolder(uid, target, pages),
            ),
          ),
        );
    }

    return InkWell(
      onTap: () => unawaited(
        ref.read(collapsedSectionsProvider.notifier).toggle(f?.id ?? unfiledId),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
        child: Row(
          children: [
            Tooltip(
              message: open ? 'Collapse' : 'Expand',
              child: Icon(
                open ? Icons.expand_more : Icons.chevron_right,
                color: muted,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                f?.name ?? 'Unfiled',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
            ),
            Text(
              pageCount(count),
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            PopupMenuButton<String>(
              tooltip: 'Section menu',
              onSelected: (v) => unawaited(switch (v) {
                'new' => newNoteIn(ref, context, f?.id, inFolder),
                'list' => newListIn(ref, context, f?.id, inFolder),
                'rename' => rename(),
                'sort' => pickSort(),
                'reorder' => showReorderFoldersDialog(context),
                _ => delete(),
              }),
              itemBuilder: (context) => [
                if (tab.shows(PageKind.note))
                  const PopupMenuItem(value: 'new', child: Text('New note')),
                if (tab.shows(PageKind.shopping))
                  const PopupMenuItem(
                    value: 'list',
                    child: Text('New shopping list'),
                  ),
                if (f != null)
                  const PopupMenuItem(value: 'rename', child: Text('Rename')),
                const PopupMenuItem(value: 'sort', child: Text('Sort')),
                if (f != null)
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                if (f != null)
                  const PopupMenuItem(
                    value: 'reorder',
                    child: Text('Reorder folders'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
