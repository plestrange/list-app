import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/auth_service.dart';
import 'data/page_repository.dart';
import 'notes/note_saver.dart';
import 'theme.dart';

/// Whether any of my writes hasn't reached the server yet.
final pendingWritesProvider = StreamProvider<bool>((ref) {
  final uid = ref.watch(currentUserProvider.select((u) => u.value?.uid));
  if (uid == null) return Stream.value(false);
  return ref.watch(pageRepositoryProvider).watchPendingWrites(uid);
});

/// Whether any of my note text is kept only on this device (a draft): its save
/// is on its way, failed, was refused with its copy not made yet, or was left
/// by an earlier run that reconcile hasn't settled.
final hasDraftsProvider = Provider<bool>((ref) {
  final drafts = ref.watch(noteSaverProvider).hasDrafts;
  void changed() => ref.invalidateSelf();
  drafts.addListener(changed);
  ref.onDispose(() => drafts.removeListener(changed));
  return drafts.value;
});

/// Whether anything of mine hasn't reached the server: a pending write, or a
/// draft that is only on this device.
final notSyncedProvider = Provider<bool>(
  (ref) =>
      ref.watch(pendingWritesProvider).value == true ||
      ref.watch(hasDraftsProvider),
);

/// A small upload cloud, shown only while changes are waiting to sync.
class SyncMark extends ConsumerWidget {
  const SyncMark({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(notSyncedProvider)) {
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
