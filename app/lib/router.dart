import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'auth/auth_service.dart';
import 'auth/not_member_screen.dart';
import 'auth/sign_in_screen.dart';
import 'data/membership.dart';
import 'home_screen.dart';
import 'notes/note_screen.dart';
import 'page_column.dart';
import 'search/search_screen.dart';
import 'shopping/aisles_screen.dart';
import 'shopping/shopping_list_screen.dart';
import 'stores/stores_screen.dart';
import 'trash/trash_screen.dart';

/// The app's routes. Signed out, every route leads to sign-in. Signed in, every
/// route waits on the members gate: a spinner while membership is unknown, the
/// not-set-up screen for a non-member, and home for a member.
final routerProvider = Provider<GoRouter>((ref) {
  final auth = ref.watch(authServiceProvider);
  final refresh = _StreamListenable(auth.changes);
  ref.listen(membershipProvider, (_, _) => refresh.refresh());
  final router = GoRouter(
    refreshListenable: refresh,
    redirect: (context, state) {
      final at = state.matchedLocation;
      if (auth.current == null) return at == '/sign-in' ? null : '/sign-in';
      final target = switch (ref.read(membershipProvider).value) {
        Membership.member => null,
        Membership.notMember => '/not-member',
        Membership.unknown || null => '/checking',
      };
      // Members may be anywhere but the gate's own screens.
      if (target == null) {
        return at == '/sign-in' || at == '/not-member' || at == '/checking'
            ? '/'
            : null;
      }
      return at == target ? null : target;
    },
    routes: [
      _page('/', (context, state) => const HomeScreen()),
      _page(
        '/note/:pageId',
        (context, state) => NoteScreen(
          pageId: state.pathParameters['pageId']!,
          startEditing: state.uri.queryParameters['edit'] == '1',
        ),
      ),
      _page(
        '/list/:pageId',
        (context, state) =>
            ShoppingListScreen(pageId: state.pathParameters['pageId']!),
      ),
      _page(
        '/list/:pageId/aisles',
        (context, state) =>
            AislesScreen(pageId: state.pathParameters['pageId']!),
      ),
      _page('/stores', (context, state) => const StoresScreen()),
      _page('/trash', (context, state) => const TrashScreen()),
      _page('/search', (context, state) => const SearchScreen()),
      _page(
        '/checking',
        (context, state) =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
      _page('/not-member', (context, state) => const NotMemberScreen()),
      _page('/sign-in', (context, state) => const SignInScreen()),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

/// A route whose screen keeps to the app's column.
GoRoute _page(String path, GoRouterWidgetBuilder builder) => GoRoute(
  path: path,
  builder: (context, state) => PageColumn(child: builder(context, state)),
);

/// Tells the router to re-check its redirect on each event of [stream].
class _StreamListenable extends ChangeNotifier {
  _StreamListenable(Stream<Object?> stream) {
    _subscription = stream.listen((_) => notifyListeners());
  }

  late final StreamSubscription<Object?> _subscription;

  /// Re-checks the redirect without an auth event (membership changed).
  void refresh() => notifyListeners();

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
