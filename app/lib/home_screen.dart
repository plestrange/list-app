import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'auth/auth_service.dart';
import 'data/folder_repository.dart';
import 'folders/folder_dialogs.dart';
import 'data/positions.dart';
import 'folders/folder_list.dart';
import 'sync_mark.dart';

/// The home screen. Folders and cards arrive in stage 2; for now it shows the
/// empty state and the account menu.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user =
        ref.watch(currentUserProvider).value ??
        ref.read(authServiceProvider).current;
    return Scaffold(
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
      body: const FolderList(),
    );
  }
}
