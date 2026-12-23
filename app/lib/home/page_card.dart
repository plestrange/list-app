import 'package:flutter/material.dart' hide Page;

import '../data/models.dart';
import 'note_preview.dart';

/// Every card is this tall, so the grid's rows line up.
const cardHeight = 148.0;

/// A page on the home screen: its title (if any) and the start of its text.
class PageCard extends StatelessWidget {
  const PageCard({super.key, required this.page, required this.onTap});

  final Page page;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = page.title.trim();
    final preview = notePreview(page.body);
    final muted = theme.colorScheme.onSurfaceVariant;
    return SizedBox(
      height: cardHeight,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title.isNotEmpty) ...[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                if (title.isEmpty && preview.isEmpty)
                  Text(
                    'Untitled',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  )
                else
                  // Clipped at the card's edge (no ellipsis: the cut shows
                  // there's more).
                  Expanded(
                    child: ClipRect(
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        maxHeight: double.infinity,
                        child: Text(
                          preview,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
