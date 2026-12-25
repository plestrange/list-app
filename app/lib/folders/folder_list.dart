import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_service.dart';
import '../data/folder_repository.dart';
import '../data/models.dart';
import '../data/page_repository.dart';
import '../data/positions.dart';
import '../data/user_repository.dart';

/// Unfiled's ID in routes, menus and the collapsed-sections store.
const unfiledId = 'unfiled';

final unfiledSortProvider = StreamProvider<SortMode>((ref) {
  final uid = ref.watch(currentUserProvider.select((u) => u.value?.uid)) ?? '';
  if (uid.isEmpty) return Stream.value(SortMode.manual);
  return ref.watch(userRepositoryProvider).watchUnfiledSort(uid);
});

/// The signed-in person's uid ("" when signed out).
String currentUid(WidgetRef ref) =>
    ref.watch(currentUserProvider).value?.uid ??
    ref.read(authServiceProvider).current?.uid ??
    '';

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
  final moved = moveItem<Page>(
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
  final moved = moveItem<Folder>(ordered, (f) => f.position, from, to);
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
