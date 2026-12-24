import 'dart:async';

import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'auth/auth_service.dart';
import 'data/folder_repository.dart';
import 'folders/folder_dialogs.dart';
import 'data/positions.dart';
import 'folders/folder_list.dart';
import 'data/models.dart';
import 'data/page_repository.dart';
import 'home/home_sections.dart';
import 'sync_mark.dart';

/// The home screen: folder sections of preview cards, and the top bar.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user =
        ref.watch(currentUserProvider).value ??
        ref.read(authServiceProvider).current;
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        tooltip: 'New note',
        onPressed: () {
          final uid = currentUid(ref);
          final folders = ref.read(foldersProvider).value ?? const <Folder>[];
          final pages = ref.read(allMyPagesProvider).value ?? const <Page>[];
          final ids = {for (final f in folders) f.id};
          unawaited(
            newNoteIn(ref, context, null, pagesIn(pages, uid, ids, null)),
          );
        },
        child: const Icon(Icons.add),
      ),
      appBar: AppBar(
        title: const Text('Lists'),
        actions: [
          const SyncMark(),
          IconButton(
            tooltip: 'Search',
            icon: const Icon(Icons.search),
            onPressed: () => unawaited(context.push('/search')),
          ),
          IconButton(
            tooltip: 'Trash',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => unawaited(context.push('/trash')),
          ),
          IconButton(
            tooltip: 'New folder',
            icon: const Icon(Icons.create_new_folder_outlined),
            onPressed: () async {
              final name = await showNewFolderDialog(context);
              if (name == null) return;
              final folders = ref.read(foldersProvider).value ?? const [];
              await ref
                  .read(folderRepositoryProvider)
                  .createFolder(
                    user?.uid ?? '',
                    name,
                    position: positionAfter(
                      folders.isEmpty ? null : folders.last.position,
                    ),
                  );
            },
          ),
          PopupMenuButton<void>(
            tooltip: 'Account',
            icon: const Icon(Icons.account_circle_outlined),
            itemBuilder: (context) => [
              PopupMenuItem<void>(
                enabled: false,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(user?.name ?? ''),
                  subtitle: Text(user?.email ?? ''),
                ),
              ),
              PopupMenuItem<void>(
                onTap: () => unawaited(ref.read(authServiceProvider).signOut()),
                child: const Text('Sign out'),
              ),
            ],
          ),
        ],
      ),
      body: const HomeSections(),
    );
  }
}
