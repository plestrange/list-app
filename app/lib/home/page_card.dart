import 'package:flutter/material.dart' hide Page;

import '../data/models.dart';
import 'list_preview.dart';
import 'note_preview.dart';

/// Every card is this tall, so the grid's rows line up.
const cardHeight = 148.0;

/// A page on the home screen: its title (if any) and the start of its text, or
/// what's still to buy on a shopping list.
class PageCard extends StatelessWidget {
  const PageCard({
    super.key,
    required this.page,
    required this.onTap,
    this.isNew = false,
    this.onLongPress,
  });

  final Page page;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Shared with me, and not opened yet.
  final bool isNew;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isList = page.kind == PageKind.shopping;
    final title = isList && page.title.trim().isEmpty
        ? page.displayTitle
        : page.title.trim();
    final preview = isList ? '' : notePreview(page.body);
    final muted = theme.colorScheme.onSurfaceVariant;
    final marks = _marks(theme);
    return SizedBox(
      height: cardHeight,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title.isNotEmpty) ...[
                  Row(
                    children: [
                      if (isList) ...[
                        Icon(
                          Icons.shopping_cart_outlined,
                          size: 16,
                          color: muted,
                          semanticLabel: 'Shopping list',
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      ...marks,
                    ],
                  ),
                  const SizedBox(height: 4),
                ],
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: title.isEmpty && preview.isEmpty
                            ? Text(
                                'Untitled',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: muted,
                                ),
                              )
                            // Clipped at the card's edge (no ellipsis: the cut
                            // shows there's more).
                            : ClipRect(
                                child: OverflowBox(
                                  alignment: Alignment.topLeft,
                                  maxHeight: double.infinity,
                                  child: isList
                                      ? ListPreview(page: page)
                                      : Text(
                                          preview,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(color: muted),
                                        ),
                                ),
                              ),
                      ),
                      if (title.isEmpty) ...marks,
                    ],
                  ),
                ),
                if (page.inTrash) _inTrash(theme),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// For a page in its owner's Trash, which still shows for the others on it.
  Widget _inTrash(ThemeData theme) {
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        spacing: 4,
        children: [
          Icon(Icons.delete_outline, size: 16, color: muted),
          Expanded(
            child: Text(
              'In Trash',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(color: muted),
            ),
          ),
        ],
      ),
    );
  }

  /// What goes at the top right: New, and that other people are on the page.
  List<Widget> _marks(ThemeData theme) => [
    if (isNew)
      Padding(
        padding: const EdgeInsets.only(left: 6),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colorScheme.primary,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            child: Text(
              'New',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onPrimary,
              ),
            ),
          ),
        ),
      ),
    if (page.sharedWith.isNotEmpty)
      Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Icon(
          Icons.people_outline,
          size: 16,
          color: theme.colorScheme.onSurfaceVariant,
          semanticLabel: 'Shared',
        ),
      ),
  ];
}
