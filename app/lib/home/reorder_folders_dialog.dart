import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/folder_repository.dart';
import '../data/models.dart';
import '../folders/folder_list.dart';

/// The folders in a drag list: reordering whole sections on the home screen
/// itself is fiddly on a long page.
Future<void> showReorderFoldersDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Reorder folders'),
    content: SizedBox(
      width: 360,
      child: Consumer(
        builder: (context, ref, _) {
          final folders = ref.watch(foldersProvider).value ?? const <Folder>[];
          final muted = Theme.of(context).colorScheme.onSurfaceVariant;
          return ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: ReorderableListView.builder(
              shrinkWrap: true,
              buildDefaultDragHandles: false,
              itemCount: folders.length,
              onReorderItem: (from, to) => reorderFolders(
                ref.read(folderRepositoryProvider),
                folders,
                from,
                // onReorderItem already adjusts for the removal;
                // reorderFolders expects the unadjusted index.
                to >= from ? to + 1 : to,
              ),
              itemBuilder: (context, i) => ListTile(
                key: ValueKey(folders[i].id),
                leading: const Icon(Icons.folder_outlined),
                title: Text(folders[i].name),
                trailing: ReorderableDragStartListener(
                  index: i,
                  child: Tooltip(
                    message: 'Reorder',
                    child: Icon(Icons.drag_handle, color: muted),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Done'),
      ),
    ],
  ),
);
