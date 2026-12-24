import 'dart:async';

import 'package:flutter/material.dart';

/// How long a bar stays without a tap.
const barTime = Duration(seconds: 5);

/// Shows [text] at the bottom, replacing any bar at once so they never queue, with
/// Undo when [onUndo] is given.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showListBar(
  ScaffoldMessengerState messenger,
  String text, {
  VoidCallback? onUndo,
}) {
  messenger.removeCurrentSnackBar();
  return messenger.showSnackBar(
    SnackBar(
      content: Text(text),
      duration: barTime,
      // Flutter otherwise keeps a bar with an action until it's tapped.
      persist: false,
      action: onUndo == null
          ? null
          : SnackBarAction(
              label: 'Undo',
              // After the tap is over: Flutter then closes the bar showing, which
              // would be a new one that onUndo had just put up.
              onPressed: () => scheduleMicrotask(onUndo),
            ),
    ),
  );
}
