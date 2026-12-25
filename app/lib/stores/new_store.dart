import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/household_repository.dart';
import '../data/membership.dart';
import '../data/positions.dart';
import '../folders/folder_dialogs.dart';

/// The store called [name], ignoring case and spaces around it.
Store? storeNamed(List<Store> stores, String name) {
  String key(String name) => name.trim().toLowerCase();
  for (final s in stores) {
    if (key(s.name) == key(name)) return s;
  }
  return null;
}

/// Asks for a name and makes the store after the others, or finds the one already
/// called that. Null when cancelled, or when the stores aren't known (see
/// [storesKnownProvider]): it couldn't tell whether there is one.
Future<({String id, bool existed})?> showNewStoreDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  if (!ref.read(storesKnownProvider)) return null;
  final name = await showNameDialog(
    context,
    title: 'New store',
    action: 'Create',
  );
  if (name == null || !context.mounted) return null;
  final hid = ref.read(householdIdProvider).value;
  if (hid == null || !ref.read(storesKnownProvider)) return null;
  final stores = ref.read(storesProvider).value ?? const <Store>[];
  if (storeNamed(stores, name) case final store?) {
    return (id: store.id, existed: true);
  }
  final id = ref
      .read(householdRepositoryProvider)
      .createStore(
        hid,
        name,
        position: positionAfter(stores.lastOrNull?.position),
      );
  return (id: id, existed: false);
}
