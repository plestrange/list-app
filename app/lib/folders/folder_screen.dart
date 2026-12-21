import 'dart:async';

import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../auth/auth_service.dart';
import '../data/folder_repository.dart';
import '../data/models.dart';
import '../data/page_repository.dart';
import '../data/positions.dart';
import '../data/user_repository.dart';
import 'folder_dialogs.dart';
import 'folder_list.dart';
import 'trash_undo.dart';
import 'sort_menu.dart';

const unfiledId = 'unfiled';

final unfiledSortProvider = StreamProvider<SortMode>((ref) {
  final uid = ref.watch(currentUserProvider.select((u) => u.value?.uid)) ?? '';
  if (uid.isEmpty) return Stream.value(SortMode.manual);
  return ref.watch(userRepositoryProvider).watchUnfiledSort(uid);
});

/// One folder's pages (or Unfiled's, for [unfiledId]).
class FolderScreen extends ConsumerWidget {
  const FolderScreen({super.key, required this.folderId});

  final String folderId;

  bool get _unfiled => folderId == unfiledId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = currentUid(ref);
    final folders = ref.watch(foldersProvider);
    final pages = ref.watch(myPagesProvider);
    final unfiledSort = ref.watch(unfiledSortProvider);
    if (folders.isLoading || pages.isLoading) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final folderList = folders.value ?? const <Folder>[];
    final ids = {for (final f in folderList) f.id};
    Folder? folder;
    for (final f in folderList) {
      if (f.id == folderId) folder = f;
    }
    if (!_unfiled && folder == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Folder not found')),
      );
    }
    final mode = _unfiled
        ? (unfiledSort.value ?? SortMode.manual)
        : folder!.sortMode;
    final inFolder = [
      for (final p in pages.value ?? const <Page>[])
        if (!p.inTrash &&
            p.folderIdFor(uid, ids) == (_unfiled ? null : folderId))
          p,
    ];
    final sorted = sortPages(inFolder, mode, uid);
    final theme = Theme.of(context);

    Future<void> pickSort() async {
      final picked = await showSortDialog(context, mode);
      if (picked == null || picked == mode) return;
      if (_unfiled) {
        await ref.read(userRepositoryProvider).setUnfiledSort(uid, picked);
      } else {
        await ref.read(folderRepositoryProvider).setSortMode(folderId, picked);
      }
    }

    Future<void> rename() async {
      final name = await showRenameDialog(context, folder!.name);
      if (name == null) return;
      await ref.read(folderRepositoryProvider).rename(folderId, name);
    }

    Future<void> delete() async {
      final target = folder!;
      if (!await confirmDeleteFolder(context, target.name)) return;
      if (!context.mounted) return;
      final repo = ref.read(folderRepositoryProvider);
      final messenger = ScaffoldMessenger.of(context);
      final all = pages.value ?? const <Page>[];
      final router = GoRouter.of(context);
      await repo.deleteFolder(uid, target, all);
      if (router.canPop()) {
        router.pop();
      } else {
        router.go('/');
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Folder deleted'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () => repo.restoreFolder(uid, target, all),
            ),
          ),
        );
    }

    Widget rowMenu(Page page) => PopupMenuButton<void>(
      tooltip: 'Page menu',
      itemBuilder: (context) => [
        PopupMenuItem<void>(
          onTap: () => unawaited(
            trashWithUndo(
              ref.read(pageRepositoryProvider),
              ScaffoldMessenger.of(context),
              page.id,
            ),
          ),
          child: const Text('Delete'),
        ),
      ],
    );

    void open(Page page) => context.push('/note/${page.id}');

    Future<void> newNote() async {
      double? last;
      for (final p in inFolder) {
        final at = p.placementFor(uid)?.position;
        if (at != null && (last == null || at > last)) last = at;
      }
      final id = await ref
          .read(pageRepositoryProvider)
          .createNote(
            uid,
            placement: Placement(
              folderId: _unfiled ? null : folderId,
              position: positionAfter(last),
            ),
          );
      if (context.mounted) await context.push('/note/$id?edit=1');
    }

    return Scaffold(
      floatingActionButton: FloatingActionButton(
        tooltip: 'New note',
        onPressed: newNote,
        child: const Icon(Icons.add),
      ),
      appBar: AppBar(
        title: Text(_unfiled ? 'Unfiled' : folder!.name),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Folder menu',
            onSelected: (v) => switch (v) {
              'rename' => rename(),
              'sort' => pickSort(),
              _ => delete(),
            },
            itemBuilder: (context) => [
              if (!_unfiled)
                const PopupMenuItem(value: 'rename', child: Text('Rename')),
              const PopupMenuItem(value: 'sort', child: Text('Sort')),
              if (!_unfiled)
                const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
      body: sorted.isEmpty
          ? Center(
              child: Text(
                'Nothing here yet',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          : mode == SortMode.manual
          ? ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: sorted.length,
              onReorderItem: (from, to) => reorderPages(
                ref.read(pageRepositoryProvider),
                uid,
                sorted,
                from,
                to >= from ? to + 1 : to,
              ),
              itemBuilder: (context, i) => ListTile(
                key: ValueKey(sorted[i].id),
                title: Text(sorted[i].displayTitle),
                onTap: () => open(sorted[i]),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    rowMenu(sorted[i]),
                    ReorderableDragStartListener(
                      index: i,
                      child: Tooltip(
                        message: 'Reorder',
                        child: Icon(
                          Icons.drag_handle,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              children: [
                for (final p in sorted)
                  ListTile(
                    key: ValueKey(p.id),
                    title: Text(p.displayTitle),
                    onTap: () => open(p),
                    trailing: rowMenu(p),
                  ),
              ],
            ),
    );
  }
}
