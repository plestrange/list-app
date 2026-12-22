import 'package:flutter/material.dart';

import '../data/page_repository.dart';

/// Moves the page to Trash and shows "Moved to Trash" with Undo on [messenger]
/// (captured by the caller before the screen goes away).
Future<void> trashWithUndo(
  PageRepository repo,
  ScaffoldMessengerState messenger,
  String pageId,
) async {
  // Offline, the write never completes; the page leaves its lists at once.
  final written = repo.trashPage(pageId).catchError((Object e) {
    debugPrint('Could not move to Trash: $e');
  });
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: const Text('Moved to Trash'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => repo.restorePage(pageId).catchError((Object e) {
            debugPrint('Could not restore: $e');
          }),
        ),
      ),
    );
  // Don't wait on the server.
  written.ignore();
}
