import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/theme.dart';

import 'contrast.dart';

void main() {
  test('light theme uses Deadbug colours and Manrope', () {
    final t = buildLightTheme();
    expect(t.colorScheme.primary, const Color(0xFF2E7D6B));
    expect(t.colorScheme.surface, const Color(0xFFF5F4EF));
    expect(t.colorScheme.onSurface, const Color(0xFF1C1E1D));
    expect(t.textTheme.bodyMedium?.fontFamily, 'Manrope');
    expect(t.extension<SyncColors>()?.pending, const Color(0xFF8A5A12));
  });

  test('dark theme has the dark pending colour', () {
    expect(
      buildDarkTheme().extension<SyncColors>()?.pending,
      const Color(0xFFE8B66B),
    );
  });

  test('body text keeps 4.5:1 contrast on the surface in both themes', () {
    for (final t in [buildLightTheme(), buildDarkTheme()]) {
      expect(
        contrastRatio(t.colorScheme.onSurface, t.colorScheme.surface),
        greaterThanOrEqualTo(4.5),
      );
    }
  });
}
