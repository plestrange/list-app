import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/page_repository.dart';
import '../folders/folder_list.dart' show currentUid;
import 'search.dart';

/// Searches every page as you type, on the device (no Firestore query).
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  static const fieldKey = ValueKey('search-field');

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pages = ref.watch(myPagesProvider).value ?? const [];
    final hits = searchPages(
      pages,
      _query,
      uid: currentUid(ref),
      now: DateTime.now(),
    );
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          key: SearchScreen.fieldKey,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Search',
            border: InputBorder.none,
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
      ),
      body: _query.trim().isEmpty
          ? const SizedBox.shrink()
          : hits.isEmpty
          ? Center(
              child: Text(
                'No matches',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          : ListView(
              children: [
                for (final hit in hits)
                  ListTile(
                    key: ValueKey(hit.page.id),
                    title: Text(hit.page.displayTitle),
                    subtitle: hit.snippet.isEmpty
                        ? null
                        : Text(
                            hit.snippet,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                    onTap: () => context.push(hit.page.path),
                  ),
              ],
            ),
    );
  }
}
