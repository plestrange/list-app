import 'package:flutter/material.dart';

import '../data/models.dart';

String sortLabel(SortMode mode) => switch (mode) {
  SortMode.manual => 'Manual',
  SortMode.title => 'Title',
  SortMode.updated => 'Last updated',
  SortMode.created => 'Created',
};

/// Lets the person pick how pages are ordered. Null when dismissed.
Future<SortMode?> showSortDialog(BuildContext context, SortMode current) =>
    showDialog<SortMode>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Sort by'),
        children: [
          for (final mode in SortMode.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, mode),
              child: Row(
                children: [
                  Expanded(child: Text(sortLabel(mode))),
                  if (mode == current) const Icon(Icons.check, size: 20),
                ],
              ),
            ),
        ],
      ),
    );
