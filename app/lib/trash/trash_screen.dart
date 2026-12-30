import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/folder_repository.dart';
import '../data/models.dart';
import '../data/page_repository.dart';
import '../folders/folder_list.dart' show currentUid;

/// "3 days ago" and so on, for something that happened at [then].
String timeAgo(DateTime then, DateTime now) {
  final d = now.difference(then);
  String n(int v, String unit) => v == 1 ? '1 $unit ago' : '$v ${unit}s ago';
  if (d.inDays >= 1) return n(d.inDays, 'day');
  if (d.inHours >= 1) return n(d.inHours, 'hour');
  if (d.inMinutes >= 1) return n(d.inMinutes, 'minute');
  return 'just now';
}

/// My own pages in Trash, newest first, each with Restore. One whose 30 days are up is
/// left out, as emptying may have started on it.
class TrashScreen extends ConsumerWidget {
  const TrashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = currentUid(ref);
    final theme = Theme.of(context);
    final folders = ref.watch(foldersProvider).value ?? const <Folder>[];
    final names = {for (final f in folders) f.id: f.name};
    final now = DateTime.now();
    // A page still waiting for its server timestamp counts as just deleted.
    final trashed = [
      for (final p in ref.watch(myPagesProvider).value ?? const <Page>[])
        if (p.isOwnedBy(uid) && p.inTrash && !p.trashExpired(now)) p,
    ];
    trashed.sort((a, b) {
      final c = (b.deletedAt ?? now).compareTo(a.deletedAt ?? now);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    return Scaffold(
      appBar: AppBar(title: const Text('Trash')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Pages in Trash are deleted after 30 days',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: trashed.isEmpty
                ? Center(
                    child: Text(
                      'Trash is empty',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView(
                    children: [
                      for (final p in trashed)
                        ListTile(
                          key: ValueKey(p.id),
                          title: Text(p.displayTitle),
                          subtitle: Text(
                            '${names[p.folderIdFor(uid, names.keys.toSet())] ?? 'Unfiled'}'
                            ' · deleted '
                            '${p.deletedAt == null ? 'just now' : timeAgo(p.deletedAt!, now)}',
                          ),
                          trailing: TextButton(
                            onPressed: () => ref
                                .read(pageRepositoryProvider)
                                .restorePage(p.id),
                            child: const Text('Restore'),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
