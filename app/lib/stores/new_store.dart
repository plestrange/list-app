import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/household_repository.dart';
import '../data/membership.dart';
import '../data/positions.dart';
import '../folders/folder_dialogs.dart';
import '../shopping/list_bar.dart';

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
/// [storesKnownProvider]): it couldn't tell whether there is one. With none cached it
/// asks the server, as a phone that never loaded them has none either.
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
  final repo = ref.read(householdRepositoryProvider);
  var stores = ref.read(storesProvider).value ?? const <Store>[];
  if (stores.isEmpty) {
    final messenger = ScaffoldMessenger.of(context);
    try {
      stores = await repo.fetchStores(hid).timeout(const Duration(seconds: 5));
    } on Exception catch (e) {
      // Offline (FirebaseException) or too slow (TimeoutException).
      if (e is! FirebaseException && e is! TimeoutException) rethrow;
      if (messenger.mounted) {
        showListBar(
          messenger,
          "Couldn't check your stores. Try again when you're online",
        );
      }
      return null;
    }
  }
  if (storeNamed(stores, name) case final store?) {
    return (id: store.id, existed: true);
  }
  final id = repo.createStore(
    hid,
    name,
    position: positionAfter(stores.lastOrNull?.position),
  );
  return (id: id, existed: false);
}
