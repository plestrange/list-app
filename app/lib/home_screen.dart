import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/auth_service.dart';

/// The home screen. Folders and cards arrive in stage 2; for now it shows the
/// empty state and the account menu.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final user =
        ref.watch(currentUserProvider).value ??
        ref.read(authServiceProvider).current;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lists'),
        actions: [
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
      body: Center(
        child: Text(
          'Nothing here yet',
          style: theme.textTheme.titleMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
