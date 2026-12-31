import 'dart:async';

import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/household_repository.dart';
import '../data/models.dart';
import '../data/page_repository.dart';
import '../folders/folder_list.dart' show currentUid;
import '../shopping/list_bar.dart';

/// The sharing part of [page]'s menu: for its owner, Share with and Stop sharing with
/// each person; for anyone else on it, Leave. [beforeLeaving] is waited for before
/// leaving, to send what isn't saved yet. The screen must watch [othersProvider], so
/// that the people are known by the time the menu opens.
List<PopupMenuEntry<void>> sharingItems(
  BuildContext context,
  WidgetRef ref,
  Page page, {
  Future<void> Function()? beforeLeaving,
}) {
  final others = ref.read(othersProvider).value ?? const <Person>[];
  PopupMenuItem<void> item(String text, VoidCallback onTap) =>
      PopupMenuItem<void>(onTap: onTap, child: Text(text));

  if (!page.isOwnedBy(currentUid(ref))) {
    return [
      item(
        'Leave',
        () => unawaited(
          _leave(
            context,
            ref,
            page,
            owner: nameOf(others, page.ownerUid),
            before: beforeLeaving,
          ),
        ),
      ),
    ];
  }

  final pages = ref.read(pageRepositoryProvider);
  final messenger = ScaffoldMessenger.of(context);
  // Never waited for: offline, a write doesn't complete.
  void write(Future<void> written) => unawaited(
    written.catchError((Object e) => debugPrint('Could not share: $e')),
  );
  return [
    for (final person in others)
      if (!page.sharedWith.contains(person.uid))
        item('Share with ${person.name}', () {
          write(pages.sharePage(page.id, person.uid));
          showListBar(messenger, 'Shared with ${person.name}');
        }),
    // Also people who have left the household since.
    for (final uid in page.sharedWith)
      item('Stop sharing with ${nameOf(others, uid)}', () {
        write(pages.unsharePage(page.id, uid));
        showListBar(
          messenger,
          'No longer shared with ${nameOf(others, uid)}',
          onUndo: () => write(pages.sharePage(page.id, uid)),
        );
      }),
  ];
}

/// Asks, then takes me off [page] and goes home. No Undo: only the owner can share it
/// with me again.
Future<void> _leave(
  BuildContext context,
  WidgetRef ref,
  Page page, {
  required String owner,
  Future<void> Function()? before,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Leave "${page.displayTitle}"?'),
      content: Text(
        'It goes from your pages. Only $owner can share it with you again.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Leave'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  // Taken now: the screen may close while the save is on its way.
  final pages = ref.read(pageRepositoryProvider);
  final uid = currentUid(ref);
  final router = GoRouter.of(context);
  final messenger = ScaffoldMessenger.of(context);
  await before?.call();
  pages.leavePage(page.id, uid);
  router.go('/');
  showListBar(messenger, 'You left "${page.displayTitle}"');
}
