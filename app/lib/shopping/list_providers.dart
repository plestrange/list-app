import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/shopping_models.dart';
import '../data/shopping_repository.dart';
import 'aisle_rules.dart';

/// The built-in aisle rules, loaded once. Null when they can't be: lists still
/// work, and new items go to Other.
final aisleRulesProvider = FutureProvider<AisleRules?>((ref) async {
  try {
    return await AisleRules.load();
  } on Object catch (e) {
    debugPrint('Could not load the aisle rules: $e');
    return null;
  }
});

/// Each of these is one list's, by its ID, for as long as a screen shows it.
final aislesProvider = StreamProvider.autoDispose.family<List<Aisle>, String>(
  (ref, listId) => ref.watch(shoppingRepositoryProvider).watchAisles(listId),
);

/// Newest first.
final rememberedItemsProvider = StreamProvider.autoDispose
    .family<List<RememberedItem>, String>(
      (ref, listId) =>
          ref.watch(shoppingRepositoryProvider).watchRememberedItems(listId),
    );

/// Checked entries included.
final entriesProvider = StreamProvider.autoDispose
    .family<List<ShoppingEntry>, String>(
      (ref, listId) =>
          ref.watch(shoppingRepositoryProvider).watchEntries(listId),
    );
