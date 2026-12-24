import 'package:flutter/material.dart';

/// How long a bar stays without a tap.
const barTime = Duration(seconds: 5);

/// Shows [text] at the bottom, replacing any bar at once so they never queue, with
/// Undo when [onUndo] is given.
void showListBar(
  ScaffoldMessengerState messenger,
  String text, {
  VoidCallback? onUndo,
}) {
  messenger
    ..removeCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        duration: barTime,
        // Flutter otherwise keeps a bar with an action until it's tapped.
        persist: false,
        action: onUndo == null
            ? null
            : SnackBarAction(label: 'Undo', onPressed: onUndo),
      ),
    );
}
