import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_service.dart';

/// A note's text kept on the device until its save is confirmed: the body,
/// the save it was edited from, and the save that carries it.
class NoteDraft {
  const NoteDraft({
    required this.pageId,
    required this.body,
    required this.baseSaveId,
    required this.saveId,
  });

  final String pageId;
  final String body;
  final String baseSaveId;
  final String saveId;

  Map<String, Object?> toJson() => {
    'pageId': pageId,
    'body': body,
    'baseSaveId': baseSaveId,
    'saveId': saveId,
  };

  /// Null when [raw] isn't a draft (damaged, or from a later build).
  static NoteDraft? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final pageId = raw['pageId'];
    final body = raw['body'];
    final baseSaveId = raw['baseSaveId'];
    final saveId = raw['saveId'];
    if (pageId is! String ||
        body is! String ||
        baseSaveId is! String ||
        saveId is! String) {
      return null;
    }
    return NoteDraft(
      pageId: pageId,
      body: body,
      baseSaveId: baseSaveId,
      saveId: saveId,
    );
  }
}

/// One draft per page, overwritten by each save. Each store holds one
/// account's drafts.
abstract interface class DraftStore {
  Future<NoteDraft?> read(String pageId);
  Future<void> write(NoteDraft draft);
  Future<void> delete(String pageId);
  Future<List<NoteDraft>> all();
}

/// [uid]'s drafts in shared_preferences, as JSON under `draft.<uid>.<pageId>`.
/// Keyed by account so that on a shared browser one person's private text never
/// reaches another's reconcile.
class PrefsDraftStore implements DraftStore {
  PrefsDraftStore(String uid, [SharedPreferencesAsync? prefs])
    : _prefix = 'draft.$uid.',
      _prefs = prefs ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _prefs;

  /// Firebase uids have no dots, so one account's prefix never starts another's.
  final String _prefix;

  NoteDraft? _decode(String? raw) {
    if (raw == null) return null;
    try {
      return NoteDraft.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  @override
  Future<NoteDraft?> read(String pageId) async =>
      _decode(await _prefs.getString('$_prefix$pageId'));

  @override
  Future<void> write(NoteDraft draft) =>
      _prefs.setString('$_prefix${draft.pageId}', jsonEncode(draft.toJson()));

  @override
  Future<void> delete(String pageId) => _prefs.remove('$_prefix$pageId');

  @override
  Future<List<NoteDraft>> all() async {
    final keys = (await _prefs.getKeys()).where((k) => k.startsWith(_prefix));
    return [for (final key in keys) ?_decode(await _prefs.getString(key))];
  }
}

/// The signed-in person's drafts. Overridden in tests with an in-memory store.
final draftStoreProvider = Provider<DraftStore>((ref) {
  final uid =
      ref.watch(currentUserProvider.select((u) => u.value?.uid)) ??
      ref.read(authServiceProvider).current?.uid ??
      '';
  return PrefsDraftStore(uid);
});
