import 'dart:async';

import 'package:flutter/widgets.dart';

/// Scrolls a list while something dragged is held near its top or bottom edge,
/// so it can go further than one screen.
class EdgeScroller {
  EdgeScroller({required this.onTick});

  static const _edge = 64.0; // how close to the top or bottom starts scrolling
  static const _step = 12.0; // pixels per frame, about 750 a second

  /// Called every frame while running, after any scrolling: what is under a
  /// still finger changes as the list moves.
  final VoidCallback onTick;

  /// Where the finger is. Nothing scrolls until this is set.
  Offset? pointer;

  ScrollableState? _scrollable;
  Timer? _timer;

  void start(ScrollableState scrollable) {
    stop();
    _scrollable = scrollable;
    // Rechecked every frame, so a finger held still at the edge keeps going.
    _timer = Timer.periodic(const Duration(milliseconds: 16), (_) => _tick());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _scrollable = null;
    pointer = null;
  }

  void _tick() {
    final scrollable = _scrollable;
    final at = pointer;
    if (scrollable == null || !scrollable.mounted || at == null) return;
    final box = scrollable.context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;
    final step = at.dy > bottom - _edge
        ? _step
        : at.dy < top + _edge
        ? -_step
        : 0.0;
    if (step != 0) {
      final position = scrollable.position;
      final to = (position.pixels + step).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (to != position.pixels) position.jumpTo(to);
    }
    onTick();
  }
}
