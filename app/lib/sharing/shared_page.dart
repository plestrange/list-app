import 'dart:async';

import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/models.dart';
import '../data/page_repository.dart';
import '../folders/folder_list.dart' show currentUid;
import '../shopping/list_bar.dart';

/// For a screen showing one page: takes the page's New mark off for me, and goes home
/// when the page is someone else's and no longer shared with me.
mixin SharedPage<W extends ConsumerStatefulWidget> on ConsumerState<W> {
  /// The page this screen shows.
  String get sharedPageId;

  /// Saves what is only on this screen, just before it closes.
  void beforeClosing() {}

  bool _opened = false;

  /// The page as last seen, and for whom, while it is someone else's.
  ({Page page, String uid})? _theirs;
  bool _closing = false;
  bool _left = false;

  /// The note that has what I typed here, once that is known.
  String? _keptIn;

  /// Kept, as the news may come once the screen has closed.
  late ScaffoldMessengerState _bars;

  /// The screen is on its way out, because I left the page or it is no longer shared
  /// with me: the page may be missing already.
  bool get closing => _closing;

  /// I'm leaving the page: its going isn't news.
  void leaving() => _closing = _left = true;

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      allMyPagesProvider,
      (_, next) => _onSharedPage(next),
      fireImmediately: true,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bars = ScaffoldMessenger.of(context);
  }

  void _onSharedPage(AsyncValue<List<Page>> pages) {
    // While loading, the pages are missing or old ones.
    if (!pages.hasValue || pages.isLoading) return;
    final page = pages.value!.where((p) => p.id == sharedPageId).firstOrNull;
    final uid = currentUid(ref);
    if (page != null) {
      _theirs = page.isOwnedBy(uid) ? null : (page: page, uid: uid);
      _markOpened(page);
    } else if (_theirs?.uid == uid) {
      // Not when I have signed out, which takes every page away.
      closeUnshared();
    }
  }

  /// Goes home, closing whatever is over this screen too, and says why. Does nothing
  /// for a page of mine.
  void closeUnshared() {
    final page = _theirs?.page;
    if (page == null || _closing || !mounted) return;
    _closing = true;
    beforeClosing();
    GoRouter.of(context).go('/');
    _sayUnshared(page);
  }

  /// The page is no longer shared with me, and what I typed is now in my note [title]:
  /// says so, once, closing the screen if it's still open. Does nothing for a page of
  /// mine, or one I left.
  void typingKept(String title) {
    final page = _theirs?.page;
    if (page == null || _left || _keptIn != null) return;
    _keptIn = title;
    if (_closing || !mounted) {
      _sayUnshared(page);
    } else {
      closeUnshared();
    }
  }

  void _sayUnshared(Page page) {
    if (!_bars.mounted) return;
    final unshared = '"${page.displayTitle}" is no longer shared with you';
    showListBar(
      _bars,
      _keptIn == null
          ? unshared
          : '$unshared. What you typed is in "$_keptIn".',
    );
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
