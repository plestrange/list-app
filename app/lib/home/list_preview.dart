import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/shopping_models.dart';
import '../shopping/list_providers.dart';
import '../shopping/list_sections.dart';

/// The lines a card has room for.
const _lines = 6;

/// The names to show, in the list's order under All, and how many more there are.
({List<String> names, int more}) listPreview(
  Page page,
  List<Aisle> aisles,
  List<ShoppingEntry> entries,
) {
  final names = [
    for (final s in sectionsOf(page, aisles, entries))
      for (final e in s.entries) e.name,
  ];
  if (names.length <= _lines) return (names: names, more: 0);
  // The last line says how many more.
  final shown = names.take(_lines - 1).toList();
  return (names: shown, more: names.length - shown.length);
}

/// What's still to buy on the shopping list [page], for its card.
class ListPreview extends ConsumerWidget {
  const ListPreview({super.key, required this.page});

  final Page page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final aisles = ref.watch(aislesProvider(page.id));
    final entries = ref.watch(entriesProvider(page.id));

    final List<String> lines;
    if (entries.hasError && !entries.hasValue) {
      lines = const ["Couldn't load the items"];
    } else if (!entries.hasValue || !(aisles.hasValue || aisles.hasError)) {
      lines = const [];
    } else {
      // Without the aisles, everything is in Other.
      final (:names, :more) = listPreview(
        page,
        aisles.value ?? const [],
        entries.value!,
      );
      lines = [
        for (final name in names) '☐ $name',
        if (more > 0) '+ $more more',
        if (names.isEmpty) 'Nothing to buy',
      ];
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final line in lines)
          Text(
            line,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}
