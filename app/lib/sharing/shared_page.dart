import 'dart:async';

import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/page_repository.dart';
import '../folders/folder_list.dart' show currentUid;

/// For a screen showing one page: takes the page's New mark off for me.
mixin SharedPage<W extends ConsumerStatefulWidget> on ConsumerState<W> {
  /// The page this screen shows.
  String get sharedPageId;

  bool _opened = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      allMyPagesProvider,
      (_, next) => _onSharedPage(next),
      fireImmediately: true,
    );
  }

  void _onSharedPage(AsyncValue<List<Page>> pages) {
    final page = pages.value?.where((p) => p.id == sharedPageId).firstOrNull;
    if (page != null) _markOpened(page);
  }

  /// Once for each time the screen opens, so a refused write isn't repeated.
  void _markOpened(Page page) {
    final uid = currentUid(ref);
    if (_opened || !page.isNewFor(uid)) return;
    _opened = true;
    unawaited(
      ref
          .read(pageRepositoryProvider)
          .markOpened(page.id, uid)
          .catchError((Object e) => debugPrint('Could not mark opened: $e')),
    );
  }
}
