import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/theme_choice.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'contrast.dart';
import 'fake_auth.dart';

/// Storage that never works, as in a browser that blocks it.
class _BrokenStore implements ThemeStore {
  @override
  Future<ThemeMode> read() async => throw StateError('no storage');

  @override
  Future<void> write(ThemeMode mode) async => throw StateError('no storage');
}

Brightness _shown(WidgetTester t) =>
    Theme.of(t.element(find.byType(Scaffold).first)).brightness;

/// Sets the device's own theme. In Chrome it is otherwise the computer's.
void _device(WidgetTester t, Brightness brightness) {
  t.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
}

Future<void> _openMenu(WidgetTester t) async {
  await t.tap(find.byTooltip('Account'));
  await t.pumpAndSettle();
}

void main() {
  group('PrefsThemeStore', () {
    setUp(
      () => SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty(),
    );

    test('round-trips each choice', () async {
      for (final mode in ThemeMode.values) {
        await PrefsThemeStore().write(mode);
        expect(await PrefsThemeStore().read(), mode);
      }
    });

    test('is Auto when nothing, or something unknown, is stored', () async {
      expect(await PrefsThemeStore().read(), ThemeMode.system);
      await SharedPreferencesAsync().setString('theme', 'sepia');
      expect(await PrefsThemeStore().read(), ThemeMode.system);
    });
  });

  test('the app starts on Auto when the choice cannot be read', () async {
    expect(await readThemeAtStart(_BrokenStore()), ThemeMode.system);
    expect(
      await readThemeAtStart(MemoryThemeStore(ThemeMode.dark)),
      ThemeMode.dark,
    );
  });

  test('a choice that cannot be stored still applies', () async {
    final c = ProviderContainer(
      overrides: [
        startThemeProvider.overrideWithValue(ThemeMode.system),
        themeStoreProvider.overrideWithValue(_BrokenStore()),
      ],
    );
    addTearDown(c.dispose);
    await c.read(themeChoiceProvider.notifier).pick(ThemeMode.dark);
    expect(c.read(themeChoiceProvider), ThemeMode.dark);
  });

  testWidgets('opens in the stored theme, whatever the device uses', (t) async {
    _device(t, Brightness.light);
    await pumpApp(
      t,
      FakeAuth(user: null),
      startTheme: ThemeMode.dark,
      settle: false,
    );
    expect(_shown(t), Brightness.dark);
  });

  testWidgets('Auto follows the device', (t) async {
    _device(t, Brightness.light);
    await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser));
    expect(_shown(t), Brightness.light);
    _device(t, Brightness.dark);
    await t.pumpAndSettle();
    expect(_shown(t), Brightness.dark);
  });

  testWidgets('picking applies at once, is stored, and keeps the menu open', (
    t,
  ) async {
    _device(t, Brightness.light);
    final store = MemoryThemeStore();
    await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser), theme: store);
    await _openMenu(t);

    await t.tap(find.text('Dark'));
    await t.pumpAndSettle();
    expect(_shown(t), Brightness.dark);
    expect(store.mode, ThemeMode.dark);

    await t.tap(find.text('Light'));
    await t.pumpAndSettle();
    expect(_shown(t), Brightness.light);
    expect(store.mode, ThemeMode.light);

    await t.tap(find.text('Auto'));
    await t.pumpAndSettle();
    expect(store.mode, ThemeMode.system);
  });

  testWidgets('signing out keeps the choice', (t) async {
    _device(t, Brightness.light);
    await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser));
    await _openMenu(t);
    await t.tap(find.text('Dark'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sign out'));
    await t.pumpAndSettle();
    expect(find.text('Sign in with Google'), findsOneWidget);
    expect(_shown(t), Brightness.dark);
  });

  testWidgets('each choice is its own button to a screen reader', (t) async {
    final semantics = t.ensureSemantics();
    await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser));
    await _openMenu(t);
    for (final label in ['Auto', 'Light', 'Dark']) {
      expect(find.bySemanticsLabel(label), findsOneWidget);
    }
    semantics.dispose();
  });

  testWidgets('fits a narrow phone with large text', (t) async {
    _device(t, Brightness.light);
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser));
    await _openMenu(t);
    expect(t.takeException(), isNull);
    // Shrunk as a whole: laid out at its full width, then scaled to the menu's.
    final control = find.byType(SegmentedButton<ThemeMode>);
    expect(t.getSize(control).width, greaterThan(t.getRect(control).width + 1));
    final menu = t.getRect(find.byType(ThemeMenuEntry));
    expect(t.getRect(control).left, greaterThanOrEqualTo(menu.left));
    expect(t.getRect(control).right, lessThanOrEqualTo(menu.right));
    await t.tap(find.text('Dark'));
    await t.pumpAndSettle();
    expect(_shown(t), Brightness.dark);
  });

  test('a start without the stored choice fails, instead of ignoring it', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(() => c.read(themeChoiceProvider), throwsA(anything));
  });

  testWidgets('the picked segment stands out from the others', (t) async {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      await t.pumpWidget(const SizedBox());
      await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser), startTheme: mode);
      await _openMenu(t);
      final scheme = Theme.of(t.element(find.byType(ThemeMenuEntry)))
          .colorScheme;
      final style = t
          .widget<SegmentedButton<ThemeMode>>(
            find.byType(SegmentedButton<ThemeMode>),
          )
          .style!;
      final fill = style.backgroundColor!.resolve({WidgetState.selected})!;
      final text = style.foregroundColor!.resolve({WidgetState.selected})!;
      expect(contrastRatio(fill, scheme.surfaceContainer), greaterThan(3));
      expect(contrastRatio(text, fill), greaterThan(4.5));
    }
  });
}
