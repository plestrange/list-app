import 'package:flutter/material.dart' hide Page;

import '../data/models.dart';
import '../short_date.dart';

/// Above a page that is in the Trash of its owner, [ownerName], and so read-only for
/// everyone else on it.
class TrashBanner extends StatelessWidget {
  const TrashBanner({super.key, required this.page, required this.ownerName});

  final Page page;
  final String ownerName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // Missing while the server's time is on its way.
    final since = switch (page.deletedAt) {
      final at? => ', deleted on ${shortDate(at)}',
      null => '',
    };
    return ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          spacing: 12,
          children: [
            Icon(
              Icons.delete_outline,
              size: 20,
              color: colors.onSurfaceVariant,
            ),
            Expanded(
              child: Text(
                "In $ownerName's Trash$since",
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
