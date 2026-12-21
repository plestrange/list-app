import 'package:flutter/material.dart' hide Page;

import '../data/models.dart';
import '../data/page_repository.dart';
import '../data/positions.dart';
import '../folders/folder_screen.dart' show unfiledId;

/// Asks which folder to move a page to, marking [current] (null = Unfiled).
/// Returns a folder ID, [unfiledId] for Unfiled, or null when cancelled.
Future<String?> showMoveToFolderDialog(
  BuildContext context,
  List<Folder> folders,
  String? current,
) {
  Widget option(String id, String name, bool selected) => SimpleDialogOption(
    onPressed: () => Navigator.pop(context, id),
    child: Row(
      children: [
        Expanded(child: Text(name)),
        if (selected)
          Icon(Icons.check, color: Theme.of(context).colorScheme.primary),
      ],
    ),
  );
  return showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Move to folder'),
      children: [
        for (final f in folders) option(f.id, f.name, f.id == current),
        option(unfiledId, 'Unfiled', current == null),
      ],
    ),
  );
}

/// Files [page] at the end of [folderId] (null = Unfiled) for [uid] only, given
/// [mine], all of [uid]'s pages.
Future<void> moveToFolder(
  PageRepository pages,
  String uid,
  Page page,
  String? folderId,
  List<Page> mine,
) {
  double? last;
  for (final p in mine) {
    final at = p.placementFor(uid);
    if (p.id == page.id || at == null || at.folderId != folderId) continue;
    if (last == null || at.position > last) last = at.position;
  }
  return pages.setPlacement(
    page.id,
    uid,
    Placement(folderId: folderId, position: positionAfter(last)),
  );
}
