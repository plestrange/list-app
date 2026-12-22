import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The database. Overridden in main() with the real one, and in tests with a fake.
final firestoreProvider = Provider<FirebaseFirestore>(
  (ref) => throw UnimplementedError('Override firestoreProvider'),
);

/// Turns on the offline cache (on the web too) and returns the database. Firebase
/// must already be initialised. On the web every tab shares the one persistent
/// cache and its queue of writes; with the default single-tab manager a second
/// tab ran on memory only, so closing it offline lost its writes.
Future<FirebaseFirestore> startFirestore() async {
  final db = FirebaseFirestore.instance;
  db.settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    // Used on the web only.
    webPersistentTabManager: WebPersistentMultipleTabManager(),
  );
  return db;
}
