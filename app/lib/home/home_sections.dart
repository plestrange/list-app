import 'dart:async';

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart' hide Page;
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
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
import 'draggable_card.dart';
import 'edge_scroller.dart';
import 'folder_drag.dart';
import 'home_tab.dart';
import 'page_card.dart';
import 'reorder_folders_dialog.dart';
import 'reorder_tip.dart';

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
///
/// Holding a folder's heading folds every section to its heading, to drag the
/// folder among them.
class HomeSections extends ConsumerStatefulWidget {
  const HomeSections({super.key, required this.tab});

  final HomeTab tab;

  @override
  ConsumerState<HomeSections> createState() => _HomeSectionsState();
}

class _HomeSectionsState extends ConsumerState<HomeSections> {
  final _headings = <String, GlobalKey>{};
  final _endKey = GlobalKey();

  /// Where a dragged card would land.
  final _cardLanding = ValueNotifier<CardLanding?>(null);

  late final _scroller = EdgeScroller(onTick: _findGap);

  FolderDrag? _drag;

  /// Where a finger went down on each folder's heading, until the system takes
  /// it away.
  final _pressedAt = <String, Offset>{};

  /// The sections showing, in order.
  List<String> _shown = const [];

  /// The folders' order after a drop, until the stored one catches up.
  List<String>? _dropped;

  @override
  void didUpdateWidget(HomeSections old) {
    super.didUpdateWidget(old);
    if (old.tab != widget.tab) _forgetDrag();
  }

  @override
  void dispose() {
    _scroller.stop();
    super.dispose();
  }

  void _forgetDrag() {
    _drag = null;
    _scroller.stop();
  }

  RenderBox? _box(GlobalKey? key) {
    final box = key?.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box : null;
  }

  /// Folds the sections around the held heading of [id].
  void _startDrag(String id) {
    // Two headings held at the same moment both start: the first one counts.
    if (_drag != null) return;
    final heights = <String, double>{};
    final offsets = <String, double>{};
    double offsetOf(RenderBox box) =>
        RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset;
    for (final section in _shown) {
      final box = _box(_headings[section]);
      if (box == null) return;
      heights[section] = box.size.height;
      offsets[section] = offsetOf(box);
    }
    final end = _box(_endKey);
    final context = _headings[id]?.currentContext;
    if (end == null || context == null) return;
    final scrollable = Scrollable.of(context);
    final position = scrollable.position;
    final drag = FolderDrag(
      id: id,
      ids: _shown,
      heights: heights,
      offsets: offsets,
      end: offsetOf(end),
      scroll: position.pixels,
      viewport: position.viewportDimension,
    );
    setState(() => _drag = drag);
    // Not jumpTo, which would check it against the list as it is now: this takes
    // effect with the folded list, in the same frame.
    position.correctPixels(drag.foldedScroll);
    _scroller.start(scrollable);
  }

  void _moveDrag(String id, Offset to) {
    if (_drag?.id != id) return;
    // A held finger is never quite still, and the heading may be at an edge.
    final from = _pressedAt[id];
    if (_scroller.pointer == null &&
        from != null &&
        (to - from).distance < kTouchSlop) {
      return;
    }
    _scroller.pointer = to;
    _findGap();
  }

  /// The gap the finger is over: past the middle of a heading is after it.
  void _findGap() {
    final drag = _drag;
    final at = _scroller.pointer;
    if (drag == null || at == null) return;
    final folders = [
      for (final s in _shown)
        if (s != unfiledId) s,
    ];
    var gap = 0;
    for (final id in folders) {
      final box = _box(_headings[id]);
      if (box == null) return;
      if (box.localToGlobal(box.size.center(Offset.zero)).dy < at.dy) gap++;
    }
    final own = folders.indexOf(drag.id);
    final to = gap == own || gap == own + 1 ? null : gap;
    if (to != drag.gap) setState(() => drag.gap = to);
  }

  /// Moves folder [id] to where the line is, if there is one, and unfolds.
  void _endDrag(String id, List<Folder> folders) {
    final drag = _drag;
    if (drag == null || drag.id != id) return;
    final scrollable = Scrollable.of(_headings[drag.id]!.currentContext!);
    final position = scrollable.position;
    final gap = _pressedAt.containsKey(id) ? drag.gap : null;
    var shown = _shown;
    if (gap != null) {
      final own = _shown.indexOf(drag.id);
      final from = folders.indexWhere((f) => f.id == drag.id);
      int indexOf(int section) =>
          folders.indexWhere((f) => f.id == _shown[section]);
      // Right beside the neighbour it was dropped next to: a folder this tab
      // hides may lie between that one and the next.
      final to = gap > own ? indexOf(gap - 1) + 1 : indexOf(gap);
      final ids = [for (final f in folders) f.id]..removeAt(from);
      ids.insert(to > from ? to - 1 : to, drag.id);
      _dropped = ids;
      shown = [
        for (final id in ids)
          if (_shown.contains(id)) id,
        if (_shown.contains(unfiledId)) unfiledId,
      ];
      unawaited(
        reorderFolders(ref.read(folderRepositoryProvider), folders, from, to),
      );
    }
    final scroll = drag.unfoldedScroll(shown, position.pixels);
    setState(_forgetDrag);
    position.correctPixels(scroll);
    // Has the list remember this place for when its tab is shown again: any
    // scrolling during the drag made it remember one in the folded list.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Its position now: zooming the browser makes it a new one.
      if (scrollable.mounted) scrollable.position.didEndScroll();
    });
  }

  /// [folders] as last dropped, if that isn't stored yet.
  List<Folder> _inOrder(List<Folder> folders) {
    final dropped = _dropped;
    if (dropped == null) return folders;
    return [...folders]
      ..sort((a, b) => dropped.indexOf(a.id).compareTo(dropped.indexOf(b.id)));
  }

  Future<void> _setSort(Folder? folder, SortMode mode) => folder == null
      ? ref.read(userRepositoryProvider).setUnfiledSort(currentUid(ref), mode)
      : ref.read(folderRepositoryProvider).setSortMode(folder.id, mode);

  void _say(String text, {SnackBarAction? action}) =>
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(text),
            duration: barTime,
            // Flutter otherwise keeps a bar with an action until it's tapped.
            persist: false,
            action: action,
          ),
        );

  /// Says why a card held in a section sorted by [mode] doesn't move.
  void _offerManual(Folder? folder, SortMode mode) => _say(
    'Sorted by ${sortLabel(mode)}',
    action: SnackBarAction(
      label: 'Switch to Manual',
      onPressed: () {
        if (mounted) unawaited(_setSort(folder, SortMode.manual));
      },
    ),
  );

  /// [heading], which can be held to move [folder], with the line over or under
  /// it when the dragged folder would land there.
  Widget _movable(Folder? folder, List<Folder> folders, Widget heading) {
    if (folder == null) {
      return GestureDetector(
        // Screen readers have Reorder folders in the menu.
        excludeFromSemantics: true,
        onLongPress: () => _say('Unfiled always comes last'),
        child: heading,
      );
    }
    final drag = _drag;
    final theme = Theme.of(context);
    return Listener(
      onPointerDown: (e) {
        if (_drag == null) _pressedAt[folder.id] = e.position;
      },
      onPointerCancel: (_) => _pressedAt.remove(folder.id),
      child: LayoutBuilder(
        builder: (context, constraints) => LongPressDraggable<Folder>(
          data: folder,
          // One at a time.
          maxSimultaneousDrags: drag == null || drag.id == folder.id ? 1 : 0,
          onDragStarted: () => _startDrag(folder.id),
          onDragUpdate: (details) =>
              _moveDrag(folder.id, details.globalPosition),
          onDragEnd: (_) => _endDrag(folder.id, folders),
          // Set in from the left, so that the line and the names it moves past
          // stay in view.
          feedback: Padding(
            padding: EdgeInsets.only(left: constraints.maxWidth * 0.4),
            child: Material(
              key: const ValueKey('dragged-heading'),
              elevation: 6,
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: constraints.maxWidth * 0.55,
                height: 56,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  folder.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.3, child: heading),
          child: heading,
        ),
      ),
    );
  }

  /// [child] with the line at its top or bottom edge, or neither.
  Widget _withLine(Widget child, {required bool above, required bool below}) =>
      Stack(
        children: [
          child,
          if (above || below)
            Positioned(
              left: 8,
              right: 8,
              top: above ? 0 : null,
              bottom: above ? null : 0,
              child: const DropLine(horizontal: true),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final tab = widget.tab;
    // Whatever is stored now wins over the order last dropped.
    ref.listen(foldersProvider, (_, _) => _dropped = null);
    final uid = currentUid(ref);
    final folders = ref.watch(foldersProvider);
    final pages = ref.watch(myPagesProvider);
    final everyPage = ref.watch(allMyPagesProvider).value ?? const <Page>[];
    final collapsed = ref.watch(collapsedSectionsProvider);
    // Not waiting on the collapsed sections: they're a device-only nicety, so
    // until (or unless) that read answers, every section shows expanded.
    if (folders.isLoading || pages.isLoading) {
      // The held heading goes, and Flutter reports no end for that drag.
      _forgetDrag();
      return const Center(child: CircularProgressIndicator());
    }
    final folderList = _inOrder(folders.value ?? const <Folder>[]);
    final ids = {for (final f in folderList) f.id};
    final all = pages.value ?? const <Page>[];
    final shut = collapsed.value ?? const <String>{};
    final unfiledSort = ref.watch(unfiledSortProvider).value ?? SortMode.manual;

    final now = DateTime.now();
    bool shows(String? folderId) =>
        tab == HomeTab.everything ||
        pagesIn(all, uid, ids, folderId, now).any((p) => tab.shows(p.kind));
    _shown = [
      for (final f in folderList)
        if (shows(f.id)) f.id,
      if (shows(null)) unfiledId,
    ];
    // As above: deleted from another device, say.
    if (_drag != null && !_shown.contains(_drag!.id)) _forgetDrag();
    final drag = _drag;
    final lastFolder = _shown.lastWhere(
      (s) => s != unfiledId,
      orElse: () => unfiledId,
    );

    final slivers = <Widget>[];
    void section(Folder? folder) {
      final id = folder?.id ?? unfiledId;
      if (!_shown.contains(id)) return;
      final everyKind = pagesIn(all, uid, ids, folder?.id, now);
      final inIt = [
        for (final p in everyKind)
          if (tab.shows(p.kind)) p,
      ];
      final mode = folder?.sortMode ?? unfiledSort;
      final open = drag == null && !shut.contains(id);
      final at = _shown.indexOf(id);
      final gap = drag?.gap;
      slivers.add(
        SliverToBoxAdapter(
          // Keyed, so that folding keeps the heading being dragged.
          key: ValueKey('heading-$id'),
          child: KeyedSubtree(
            key: _headings.putIfAbsent(id, GlobalKey.new),
            child: _withLine(
              above: id != unfiledId && gap == at,
              below: id == lastFolder && id != unfiledId && gap == at + 1,
              _movable(
                folder,
                folderList,
                _SectionHeader(
                  key: ValueKey('section-$id'),
                  folder: folder,
                  tab: tab,
                  count: inIt.length,
                  open: open,
                  mode: mode,
                  dragging: drag != null,
                  canReorder: folderList.isNotEmpty,
                  setSort: (mode) => _setSort(folder, mode),
                  pages: everyPage,
                  inFolder: pagesIn(everyPage, uid, ids, folder?.id, now),
                ),
              ),
            ),
          ),
        ),
      );
      if (!open) return;
      if (inIt.isEmpty) {
        slivers.add(
          SliverToBoxAdapter(key: ValueKey('empty-$id'), child: const _Empty()),
        );
        return;
      }
      final sorted = sortPages(inIt, mode, uid);
      final places = {for (final (i, p) in sorted.indexed) p.id: i};
      slivers.add(
        SliverPadding(
          key: ValueKey('cards-$id'),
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
                onLongPress: mode == SortMode.manual
                    ? null
                    : () => _offerManual(folder, mode),
              );
              if (mode != SortMode.manual) {
                return KeyedSubtree(key: ValueKey(sorted[i].id), child: card);
              }
              return DraggableCard(
                key: ValueKey(sorted[i].id),
                pageId: sorted[i].id,
                places: places,
                landing: _cardLanding,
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

    // Hidden while folded, as the sums for the drag expect.
    final canMove =
        _shown.where((s) => s != unfiledId).length > 1 ||
        _shown.any(
          (s) =>
              pagesIn(
                all,
                uid,
                ids,
                s == unfiledId ? null : s,
                now,
              ).where((p) => tab.shows(p.kind)).length >
              1,
        );
    if (drag != null) {
      slivers.add(
        SliverToBoxAdapter(
          key: const ValueKey('top'),
          child: SizedBox(height: drag.topSpace),
        ),
      );
    } else if (canMove && (ref.watch(reorderTipProvider).value ?? false)) {
      slivers.add(
        const SliverToBoxAdapter(key: ValueKey('tip'), child: ReorderTip()),
      );
    }
    for (final f in folderList) {
      section(f);
    }
    section(null);
    if (_shown.isEmpty) {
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
    slivers.add(
      SliverToBoxAdapter(
        key: const ValueKey('end'),
        child: SizedBox(
          key: _endKey,
          height: drag?.bottomSpace ?? homeBottomSpace,
        ),
      ),
    );
    return CustomScrollView(
      // Each tab keeps its own place.
      key: PageStorageKey('home-${tab.name}'),
      slivers: slivers,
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
    required this.dragging,
    required this.canReorder,
    required this.setSort,
    required this.pages,
    required this.inFolder,
  });

  /// Null for Unfiled.
  final Folder? folder;
  final HomeTab tab;
  final int count;
  final bool open;
  final SortMode mode;

  /// Whether a folder is being dragged, with every section folded for it.
  final bool dragging;

  /// Whether there are folders to reorder.
  final bool canReorder;
  final Future<void> Function(SortMode mode) setSort;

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
      await setSort(picked);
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
      onTap: dragging
          ? null
          : () => unawaited(
              ref
                  .read(collapsedSectionsProvider.notifier)
                  .toggle(f?.id ?? unfiledId),
            ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
        child: Row(
          children: [
            Tooltip(
              message: open ? 'Collapse' : 'Expand',
              // Holding it moves the folder, like the rest of the heading. A
              // mouse over it still shows this.
              triggerMode: TooltipTriggerMode.manual,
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
                if (canReorder)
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
