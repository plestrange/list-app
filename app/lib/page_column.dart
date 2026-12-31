import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Keeps a page to a centred column on a wide laptop or desktop window. Phones
/// (the app, or a phone's browser) use the full width even turned sideways.
///
/// Around each page rather than the whole app: menus, dialogs and sheets then
/// cover the window, so a click beside the column closes them.
class PageColumn extends StatelessWidget {
  const PageColumn({super.key, required this.child});

  static const maxWidth = 720.0;

  final Widget child;

  static bool get _onPhone => switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => true,
    _ => false,
  };

  @override
  Widget build(BuildContext context) => _onPhone
      ? child
      : ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: maxWidth),
              child: child,
            ),
          ),
        );
}
