import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/auth_service.dart';
import 'auth/firebase_auth_service.dart';
import 'data/firestore.dart';
import 'data/membership.dart';
import 'router.dart';
import 'theme.dart';
import 'theme_choice.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final auth = await FirebaseAuthService.start();
  final db = await startFirestore();
  final themeStore = PrefsThemeStore();
  final theme = await readThemeAtStart(themeStore);
  runApp(
    ProviderScope(
      overrides: [
        authServiceProvider.overrideWithValue(auth),
        firestoreProvider.overrideWithValue(db),
        themeStoreProvider.overrideWithValue(themeStore),
        startThemeProvider.overrideWithValue(theme),
      ],
      child: const ListsApp(),
    ),
  );
  // tool/launch_check.sh waits for this line: it proves startup got as far as drawing a
  // screen, which a live process alone doesn't (a throw above leaves the splash up).
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => debugPrint(firstFrameMarker),
  );
}

/// Logged once the first frame is drawn; see tool/launch_check.sh.
const firstFrameMarker = 'Lists: first frame drawn';

class ListsApp extends ConsumerWidget {
  const ListsApp({super.key});

  /// The widest the app gets on a laptop or desktop: a wider window shows a
  /// centred column of this width. Phones (the app, or a phone's browser) use
  /// the full width even turned sideways.
  static const maxContentWidth = 720.0;

  static bool get _onPhone => switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => true,
    _ => false,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(postMembershipProvider);
    return MaterialApp.router(
      title: 'Lists',
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      themeMode: ref.watch(themeChoiceProvider),
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => _onPhone
          ? child!
          : ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: maxContentWidth),
                  child: child,
                ),
              ),
            ),
    );
  }
}
