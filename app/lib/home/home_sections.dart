import 'dart:async';

import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/folder_repository.dart';
import '../data/models.dart';
import '../data/page_repository.dart';
import '../data/positions.dart';
import '../data/user_repository.dart';
import '../folders/folder_dialogs.dart';
import '../folders/folder_list.dart';
import '../folders/sort_menu.dart';
import 'collapsed_sections.dart';
import 'page_card.dart';
import 'reorder_folders_dialog.dart';

/// The pages shown in a section: not in Trash, in [folderId] (null = Unfiled,
/// which also takes pages whose folder is gone).
List<Page> pagesIn(
  List<Page> pages,
  String uid,
  Set<String> folderIds,
  String? folderId,
) => [
  for (final p in pages)
    if (!p.inTrash && p.folderIdFor(uid, folderIds) == folderId) p,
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
  double? last;
  for (final p in inFolder) {
    final at = p.placementFor(uid)?.position;
    if (at != null && (last == null || at > last)) last = at;
  }
  final id = await ref
      .read(pageRepositoryProvider)
      .createNote(
        uid,
        placement: Placement(folderId: folderId, position: positionAfter(last)),
      );
  if (context.mounted) await context.push('/note/$id?edit=1');
}

/// The home body: each folder as a collapsible section of preview cards, in
/// folder order, then Unfiled.
class HomeSections extends ConsumerWidget {
  const HomeSections({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = currentUid(ref);
    final folders = ref.watch(foldersProvider);
    final pages = ref.watch(myPagesProvider);
    final collapsed = ref.watch(collapsedSectionsProvider);
    if (folders.isLoading || pages.isLoading || collapsed.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final folderList = folders.value ?? const <Folder>[];
    final ids = {for (final f in folderList) f.id};
    final all = pages.value ?? const <Page>[];
    final shut = collapsed.value ?? const <String>{};
    final unfiledSort = ref.watch(unfiledSortProvider).value ?? SortMode.manual;

    final slivers = <Widget>[];
    void section(Folder? folder) {
      final id = folder?.id ?? unfiledId;
      final inIt = pagesIn(all, uid, ids, folder?.id);
      final mode = folder?.sortMode ?? unfiledSort;
      final open = !shut.contains(id);
      slivers.add(
        SliverToBoxAdapter(
          child: _SectionHeader(
            key: ValueKey('section-$id'),
            folder: folder,
            count: inIt.length,
            open: open,
            mode: mode,
            pages: all,
            inFolder: inIt,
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
                onTap: () => unawaited(context.push('/note/${sorted[i].id}')),
              );
              if (mode != SortMode.manual) {
                return KeyedSubtree(key: ValueKey(sorted[i].id), child: card);
              }
              return _DraggableCard(
                key: ValueKey(sorted[i].id),
                pageId: sorted[i].id,
                onDropped: (draggedId) {
                  final from = sorted.indexWhere((p) => p.id == draggedId);
                  if (from < 0 || from == i) return;
                  unawaited(
                    reorderPages(
                      ref.read(pageRepositoryProvider),
                      uid,
                      sorted,
                      from,
                      // The dragged card takes this card's place.
                      i > from ? i + 1 : i,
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
    // Room under the last section for the New note button.
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 88)));
    return CustomScrollView(slivers: slivers);
  }
}

/// In manual sort: long-press a card and drop it on another to move it there.
class _DraggableCard extends StatelessWidget {
  const _DraggableCard({
    super.key,
    required this.pageId,
    required this.onDropped,
    required this.child,
  });

  final String pageId;
  final void Function(String draggedId) onDropped;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => DragTarget<String>(
        onWillAcceptWithDetails: (details) => details.data != pageId,
        onAcceptWithDetails: (details) => onDropped(details.data),
        builder: (context, candidates, _) => LongPressDraggable<String>(
          data: pageId,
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
    required this.count,
    required this.open,
    required this.mode,
    required this.pages,
    required this.inFolder,
  });

  /// Null for Unfiled.
  final Folder? folder;
  final int count;
  final bool open;
  final SortMode mode;

  /// All of this person's pages (a folder delete moves its pages, and Undo
  /// needs them back); [inFolder] is this section's.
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
                'rename' => rename(),
                'sort' => pickSort(),
                'reorder' => showReorderFoldersDialog(context),
                _ => delete(),
              }),
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'new', child: Text('New note')),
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
