import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../auth/auth_service.dart';
import '../data/folder_repository.dart';
import '../data/models.dart';
import '../data/page_repository.dart';
import '../data/positions.dart';

/// The signed-in person's uid ("" when signed out).
String currentUid(WidgetRef ref) =>
    ref.watch(currentUserProvider).value?.uid ??
    ref.read(authServiceProvider).current?.uid ??
    '';

/// The new position for the item moved from [from] to [to] in [positions] (the
/// list before the move; [to] follows ReorderableListView: the index before the
/// moved item is removed). Null when the gap ran out and the group needs
/// respacing. Also returns the order after the move.
({List<T> order, double? position}) _move<T>(
  List<T> ordered,
  double Function(T) positionOf,
  int from,
  int to,
) {
  final order = [...ordered];
  final item = order.removeAt(from);
  final at = to > from ? to - 1 : to;
  order.insert(at, item);
  final before = at > 0 ? positionOf(order[at - 1]) : null;
  final after = at < order.length - 1 ? positionOf(order[at + 1]) : null;
  final double? position;
  if (before == null && after == null) {
    position = positionGap;
  } else if (before == null) {
    position = positionBefore(after);
  } else if (after == null) {
    position = positionAfter(before);
  } else {
    position = positionBetween(before, after);
  }
  return (order: order, position: position);
}

/// Moves the page at [from] to [to] (ReorderableListView's index convention).
/// Sets one position, or respaces the whole group when there is no room, or when
/// a page in it has no position yet.
Future<void> reorderPages(
  PageRepository repo,
  String uid,
  List<Page> ordered,
  int from,
  int to,
) async {
  final unplaced = ordered.any((p) => p.placementFor(uid) == null);
  final moved = _move<Page>(
    ordered,
    (p) => p.placementFor(uid)?.position ?? double.nan,
    from,
    to,
  );
  if (unplaced || moved.position == null) {
    final positions = respaced(moved.order.length);
    await Future.wait([
      for (var i = 0; i < moved.order.length; i++)
        repo.setPlacement(
          moved.order[i].id,
          uid,
          Placement(
            folderId: moved.order[i].placementFor(uid)?.folderId,
            position: positions[i],
          ),
        ),
    ]);
    return;
  }
  final page = ordered[from];
  await repo.setPlacement(
    page.id,
    uid,
    Placement(
      folderId: page.placementFor(uid)?.folderId,
      position: moved.position!,
    ),
  );
}

/// Moves the folder at [from] to [to]; same shape as [reorderPages].
Future<void> reorderFolders(
  FolderRepository repo,
  List<Folder> ordered,
  int from,
  int to,
) async {
  final moved = _move<Folder>(ordered, (f) => f.position, from, to);
  if (moved.position == null) {
    final positions = respaced(moved.order.length);
    await Future.wait([
      for (var i = 0; i < moved.order.length; i++)
        repo.setPosition(moved.order[i].id, positions[i]),
    ]);
    return;
  }
  await repo.setPosition(ordered[from].id, moved.position!);
}

String pageCount(int n) => n == 1 ? '1 page' : '$n pages';

/// The home body: folders in order (draggable), then Unfiled.
class FolderList extends ConsumerWidget {
  const FolderList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = currentUid(ref);
    final folders = ref.watch(foldersProvider);
    final pages = ref.watch(myPagesProvider);
    if (folders.isLoading || pages.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final folderList = folders.value ?? const <Folder>[];
    final ids = {for (final f in folderList) f.id};
    final live = [
      for (final p in pages.value ?? const <Page>[])
        if (!p.inTrash) p,
    ];
    final counts = <String?, int>{};
    for (final p in live) {
      final id = p.folderIdFor(uid, ids);
      counts[id] = (counts[id] ?? 0) + 1;
    }
    final theme = Theme.of(context);
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      itemCount: folderList.length,
      onReorderItem: (from, to) => reorderFolders(
        ref.read(folderRepositoryProvider),
        folderList,
        from,
        // onReorderItem already adjusts for the removal; reorderFolders expects
        // the unadjusted index.
        to >= from ? to + 1 : to,
      ),
      itemBuilder: (context, i) {
        final folder = folderList[i];
        return ListTile(
          key: ValueKey(folder.id),
          leading: const Icon(Icons.folder_outlined),
          title: Text(folder.name),
          subtitle: Text(pageCount(counts[folder.id] ?? 0)),
          onTap: () => context.push('/folder/${folder.id}'),
          trailing: ReorderableDragStartListener(
            index: i,
            child: Tooltip(
              message: 'Reorder',
              child: Icon(
                Icons.drag_handle,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        );
      },
      footer: ListTile(
        leading: const Icon(Icons.inbox_outlined),
        title: const Text('Unfiled'),
        subtitle: Text(pageCount(counts[null] ?? 0)),
        onTap: () => context.push('/folder/unfiled'),
      ),
    );
  }
}
