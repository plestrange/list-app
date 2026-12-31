import 'package:cloud_firestore/cloud_firestore.dart';

import 'positions.dart';

enum PageKind {
  note,
  shopping,
  recipe,

  /// A kind this build doesn't know (a later build added it). Such pages are kept
  /// out of lists and never opened or saved as notes.
  unknown;

  static PageKind parse(String? name) => PageKind.values.firstWhere(
    (k) => k.name == name && k != PageKind.unknown,
    orElse: () => PageKind.unknown,
  );

  /// Whether this build knows pages of this kind. Pages of other kinds (made by
  /// a later build) are left alone: never listed, counted, searched, opened or
  /// purged from Trash. They do count towards positions and folder deletes.
  bool get isSupported => this == note || this == shopping;
}

/// How a folder's pages are ordered. Unknown or missing values mean [manual].
enum SortMode {
  manual,
  title,
  updated,
  created;

  static SortMode parse(String? name) => SortMode.values.firstWhere(
    (m) => m.name == name,
    orElse: () => SortMode.manual,
  );
}

/// Where a page sits for one person: a folder (null = Unfiled) and its position.
class Placement {
  const Placement({required this.folderId, required this.position});

  final String? folderId;
  final double position;

  Map<String, Object?> toMap() => {'folderId': folderId, 'position': position};

  static Placement? _parse(Object? raw) {
    if (raw is! Map) return null;
    final position = raw['position'];
    return Placement(
      folderId: raw['folderId'] as String?,
      position: position is num ? position.toDouble() : positionGap,
    );
  }
}

// A timestamp is null while a write that sets it is still waiting for the server.
DateTime? readTime(Object? raw) => raw is Timestamp ? raw.toDate() : null;

/// The strings in a stored list; empty when it is missing or not a list.
List<String> readStrings(Object? raw) => [
  if (raw is List) ...raw.whereType<String>(),
];

class Folder {
  const Folder({
    required this.id,
    required this.ownerUid,
    required this.name,
    required this.position,
    required this.sortMode,
    required this.createdAt,
    required this.updatedAt,
  });

  factory Folder.fromSnapshot(DocumentSnapshot<Map<String, Object?>> snap) {
    final d = snap.data() ?? const <String, Object?>{};
    final position = d['position'];
    return Folder(
      id: snap.id,
      ownerUid: d['ownerUid'] as String? ?? '',
      name: d['name'] as String? ?? '',
      position: position is num ? position.toDouble() : positionGap,
      sortMode: SortMode.parse(d['sortMode'] as String?),
      createdAt: readTime(d['createdAt']),
      updatedAt: readTime(d['updatedAt']),
    );
  }

  final String id;
  final String ownerUid;
  final String name;
  final double position;
  final SortMode sortMode;
  final DateTime? createdAt;
  final DateTime? updatedAt;
}

/// How long a page stays in Trash before it is deleted for good.
const trashKeep = Duration(days: 30);

class Page {
  const Page({
    required this.id,
    required this.kind,
    required this.title,
    required this.ownerUid,
    required this.sharedWith,
    required this.folderPos,
    required this.newFor,
    required this.body,
    required this.saveId,
    required this.lastSaveBy,
    required this.createdAt,
    required this.updatedAt,
    required this.deletedAt,
    required this.inTrash,
    this.defaultAisleOrder = const [],
    this.storeAisleOrders = const {},
  });

  factory Page.fromSnapshot(DocumentSnapshot<Map<String, Object?>> snap) {
    final d = snap.data() ?? const <String, Object?>{};
    final rawPos = d['folderPos'];
    return Page(
      id: snap.id,
      kind: PageKind.parse(d['kind'] as String?),
      title: d['title'] as String? ?? '',
      ownerUid: d['ownerUid'] as String? ?? '',
      sharedWith: readStrings(d['sharedWith']),
      folderPos: {
        if (rawPos is Map)
          for (final e in rawPos.entries)
            if (e.key is String && Placement._parse(e.value) != null)
              e.key as String: Placement._parse(e.value)!,
      },
      newFor: readStrings(d['newFor']),
      body: d['body'] as String? ?? '',
      saveId: d['saveId'] as String? ?? '',
      lastSaveBy: {
        if (d['lastSaveBy'] case final Map<Object?, Object?> m)
          for (final e in m.entries)
            if (e.key is String && e.value is String)
              e.key as String: e.value as String,
      },
      createdAt: readTime(d['createdAt']),
      updatedAt: readTime(d['updatedAt']),
      deletedAt: readTime(d['deletedAt']),
      inTrash: d.containsKey('deletedAt'),
      defaultAisleOrder: readStrings(d['defaultAisleOrder']),
      storeAisleOrders: {
        if (d['storeAisleOrders'] case final Map<Object?, Object?> m)
          for (final e in m.entries)
            if (e.key is String && e.value is List)
              e.key as String: readStrings(e.value),
      },
    );
  }

  final String id;
  final PageKind kind;
  final String title;
  final String ownerUid;
  final List<String> sharedWith;
  final Map<String, Placement> folderPos;
  final List<String> newFor;
  final String body;
  final String saveId;

  /// Each person's latest body save that landed: uid to saveId.
  final Map<String, String> lastSaveBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// When it went to Trash. Null while the write that sets it is still waiting
  /// for the server's timestamp (treat that as now), and when not in Trash.
  final DateTime? deletedAt;

  /// In its owner's Trash: the `deletedAt` field is present, even while its
  /// server timestamp is still pending (which reads back as null). The app
  /// separates Trash on the device; no query filters on it.
  final bool inTrash;

  /// A shopping list's aisle IDs in walking order. Aisles missing from it go at
  /// the end; IDs of deleted aisles are ignored. Empty on other kinds.
  final List<String> defaultAisleOrder;

  /// Store ID to its own aisle order on this list, for the stores whose aisles have
  /// been rearranged here. IDs of deleted stores and aisles are ignored.
  final Map<String, List<String>> storeAisleOrders;

  /// The aisle order when filtered to [storeId] (null = All): the store's own, or
  /// the list's until the store's aisles are first rearranged.
  List<String> aisleOrderFor(String? storeId) =>
      storeAisleOrders[storeId] ?? defaultAisleOrder;

  /// Whether its time in Trash is up at [now]. It may be partly deleted already,
  /// so it is no longer offered for restoring. False while [deletedAt] is pending.
  bool trashExpired(DateTime now) {
    final at = deletedAt;
    return at != null && !at.isAfter(now.subtract(trashKeep));
  }

  /// Whether [uid] made it: only they may share, trash, convert or delete it.
  bool isOwnedBy(String uid) => ownerUid == uid;

  /// Whether it is in its owner's Trash, where [uid] can only read it.
  bool isReadOnlyFor(String uid) => inTrash && !isOwnedBy(uid);

  /// Whether it was shared with [uid], who hasn't opened it yet.
  bool isNewFor(String uid) => newFor.contains(uid);

  /// Everyone who can open it but [uid].
  List<String> othersOn(String uid) => [
    for (final person in {ownerUid, ...sharedWith})
      if (person != uid) person,
  ];

  /// Whether it may be listed for [uid], one of the people on it, outside the Trash
  /// screen. In its owner's Trash it still shows for the others, until it may be
  /// emptied.
  bool showsFor(String uid, DateTime now) =>
      !inTrash || (!isOwnedBy(uid) && !trashExpired(now));

  /// Where this page sits for [uid], or null (Unfiled, after the positioned pages).
  Placement? placementFor(String uid) => folderPos[uid];

  /// The folder this page is in for [uid]: null when Unfiled, or when its folder
  /// isn't in [existingFolderIds] (deleted meanwhile, which counts as Unfiled).
  String? folderIdFor(String uid, Set<String> existingFolderIds) {
    final id = folderPos[uid]?.folderId;
    return id != null && existingFolderIds.contains(id) ? id : null;
  }

  /// The route of the screen that shows it.
  String get path => kind == PageKind.shopping ? '/list/$id' : '/note/$id';

  String get displayTitle => title.isEmpty ? 'Untitled' : title;
}

/// [pages] ordered by [mode] for [uid]. Ties break by ID, so two phones agree.
/// A page still waiting for its server timestamp counts as newest.
List<Page> sortPages(List<Page> pages, SortMode mode, String uid) {
  int newestFirst(DateTime? a, DateTime? b) => a == null && b == null
      ? 0
      : a == null
      ? -1
      : b == null
      ? 1
      : b.compareTo(a);
  final sorted = [...pages];
  switch (mode) {
    case SortMode.manual:
      double at(Page p) => p.placementFor(uid)?.position ?? double.infinity;
      sorted.sort((a, b) => comparePositioned(at(a), a.id, at(b), b.id));
    case SortMode.title:
      sorted.sort((a, b) {
        final byTitle = a.displayTitle.toLowerCase().compareTo(
          b.displayTitle.toLowerCase(),
        );
        return byTitle != 0 ? byTitle : a.id.compareTo(b.id);
      });
    case SortMode.updated:
      sorted.sort((a, b) {
        final c = newestFirst(a.updatedAt, b.updatedAt);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    case SortMode.created:
      sorted.sort((a, b) {
        final c = newestFirst(a.createdAt, b.createdAt);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
  }
  return sorted;
}
