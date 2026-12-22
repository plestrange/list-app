import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/auth_service.dart';
import 'data/page_repository.dart';
import 'theme.dart';

/// Whether any of my writes hasn't reached the server yet.
final pendingWritesProvider = StreamProvider<bool>((ref) {
  final uid = ref.watch(currentUserProvider.select((u) => u.value?.uid));
  if (uid == null) return Stream.value(false);
  return ref.watch(pageRepositoryProvider).watchPendingWrites(uid);
});

/// A small upload cloud, shown only while changes are waiting to sync.
class SyncMark extends ConsumerWidget {
  const SyncMark({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(pendingWritesProvider).value != true) {
      return const SizedBox.shrink();
    }
    final color =
        Theme.of(context).extension<SyncColors>()?.pending ??
        AppColors.pendingUpload;
    return Tooltip(
      message: 'Not synced yet',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Icon(Icons.cloud_upload_outlined, color: color),
      ),
    );
  }
}
