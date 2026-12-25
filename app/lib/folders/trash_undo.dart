import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../data/page_repository.dart';
import '../shopping/list_bar.dart' show barTime;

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
        duration: barTime,
        // Flutter otherwise keeps a bar with an action until it's tapped.
        persist: false,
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

/// Moves the page this screen shows to Trash and goes back, with Undo on the
/// screen behind.
Future<void> trashAndLeave(
  BuildContext context,
  PageRepository repo,
  String pageId,
) {
  // The app's messenger and router: this screen's context goes with it.
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final undo = trashWithUndo(repo, messenger, pageId);
  if (router.canPop()) {
    router.pop();
  } else {
    router.go('/');
  }
  return undo;
}
