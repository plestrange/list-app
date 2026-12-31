import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderMetaData;

import 'edge_scroller.dart';

/// Shows where something dragged will land.
class DropLine extends StatelessWidget {
  const DropLine({super.key, required this.horizontal});

  final bool horizontal;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      key: const ValueKey('drop-line'),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary,
        borderRadius: BorderRadius.circular(2),
      ),
      child: SizedBox(
        width: horizontal ? null : 4,
        height: horizontal ? 4 : null,
      ),
    ),
  );
}

/// Where the card [dragged] would land: on the card [id], taking its place, so
/// [after] it when coming from before it.
typedef CardLanding = ({String dragged, String id, bool after});

/// In manual sort: long-press a card and drop it on another to move it there.
/// Holding it near the top or bottom edge scrolls the list.
class DraggableCard extends StatefulWidget {
  const DraggableCard({
    super.key,
    required this.pageId,
    required this.places,
    required this.landing,
    required this.onDroppedOn,
    required this.child,
  });

  final String pageId;

  /// Where each card of this section is in it, by page ID. A card can only be
  /// moved within its section.
  final Map<String, int> places;

  /// Shared by all the cards: the dragged one sets it, and the one it names
  /// shows the line.
  final ValueNotifier<CardLanding?> landing;

  /// Called on the dragged card with the ID of the card it was let go over.
  final void Function(String targetId) onDroppedOn;
  final Widget child;

  @override
  State<DraggableCard> createState() => _DraggableCardState();
}

class _DraggableCardState extends State<DraggableCard>
    with AutomaticKeepAliveClientMixin {
  late final _scroller = EdgeScroller(onTick: _look);
  bool _dragging = false;

  /// The system has taken the finger away: nothing moves.
  bool _cancelled = false;

  // Kept alive while dragged: the grid would otherwise dispose this card once
  // it scrolls out of view, ending the drag's scrolling.
  @override
  bool get wantKeepAlive => _dragging;

  void _start() {
    _dragging = true;
    updateKeepAlive();
    _scroller.start(Scrollable.of(context));
  }

  /// Finds the card under the finger by hit-testing: Flutter only re-checks its
  /// own drop targets when the pointer moves, so after the list scrolled under a
  /// still finger they are stale.
  void _look() {
    final at = _scroller.pointer;
    if (at == null || !mounted) return;
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, at, View.of(context).viewId);
    CardLanding? landing;
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderMetaData) {
        final id = target.metaData;
        final to = widget.places[id];
        final from = widget.places[widget.pageId];
        if (id is String && to != null && from != null && to != from) {
          landing = (dragged: widget.pageId, id: id, after: to > from);
        }
        break;
      }
    }
    widget.landing.value = landing;
  }

  void _end() {
    _look();
    final landing = widget.landing.value;
    _stop();
    if (landing != null && !_cancelled) widget.onDroppedOn(landing.id);
  }

  void _stop() {
    _scroller.stop();
    widget.landing.value = null;
    _dragging = false;
    if (mounted) updateKeepAlive();
  }

  @override
  void dispose() {
    _scroller.stop();
    if (_dragging) {
      // Deleted from another device, say: Flutter reports no end for this drag,
      // and the line would stay. Not now, as the other cards can't rebuild yet.
      final (landing, id) = (widget.landing, widget.pageId);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (landing.value?.dragged == id) landing.value = null;
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // Tagged so _look can tell which card is under the finger.
    final child = MetaData(
      metaData: widget.pageId,
      behavior: HitTestBehavior.translucent,
      child: widget.child,
    );
    return LayoutBuilder(
      builder: (context, constraints) => ValueListenableBuilder(
        valueListenable: widget.landing,
        builder: (context, landing, child) => Stack(
          clipBehavior: Clip.none,
          fit: StackFit.passthrough,
          children: [
            child!,
            if (landing != null && landing.id == widget.pageId)
              Positioned(
                top: 0,
                bottom: 0,
                // In the gap between the cards.
                left: landing.after ? null : -6,
                right: landing.after ? -6 : null,
                child: const DropLine(horizontal: false),
              ),
          ],
        ),
        child: Listener(
          onPointerDown: (_) => _cancelled = false,
          onPointerCancel: (_) => _cancelled = true,
          child: LongPressDraggable<String>(
            data: widget.pageId,
            onDragStarted: _start,
            onDragUpdate: (details) {
              _scroller.pointer = details.globalPosition;
              _look();
            },
            onDragEnd: (_) => _end(),
            feedback: Material(
              color: Colors.transparent,
              elevation: 6,
              child: SizedBox(width: constraints.maxWidth, child: child),
            ),
            childWhenDragging: Opacity(opacity: 0.3, child: child),
            child: child,
          ),
        ),
      ),
    );
  }
}
