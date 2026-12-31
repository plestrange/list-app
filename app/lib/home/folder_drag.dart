import 'dart:math';

/// The space kept under the last section, for the + button.
const homeBottomSpace = 88.0;

/// A folder heading being dragged, with every section folded to its heading:
/// where things were before folding, and the sums that keep the held heading in
/// place on the screen when folding and unfolding.
class FolderDrag {
  /// [ids] are the sections on screen in order, Unfiled's last if it shows, each
  /// with its heading's height and its scroll offset; [end] is the offset after
  /// the last one. [scroll] and [viewport] are the list's.
  FolderDrag({
    required this.id,
    required List<String> ids,
    required this.heights,
    required Map<String, double> offsets,
    required double end,
    required double scroll,
    required this.viewport,
  }) : _start = offsets[ids.first]! {
    for (final (i, section) in ids.indexed) {
      final next = i + 1 < ids.length ? offsets[ids[i + 1]]! : end;
      _extents[section] = next - offsets[section]!;
    }
    final onScreen = offsets[id]! - scroll;
    final above = _headings(ids.takeWhile((s) => s != id));
    topSpace = max(0, onScreen - above);
    foldedScroll = max(0, above - onScreen);
    bottomSpace = max(
      homeBottomSpace,
      foldedScroll + viewport - topSpace - _headings(ids),
    );
  }

  /// The dragged folder.
  final String id;
  final Map<String, double> heights;
  final double viewport;

  /// Where the first section starts: below the tip, when that shows.
  final double _start;

  /// Each section's height when not folded for the drag.
  final _extents = <String, double>{};

  /// Room above the folded headings: without it a heading held low on the
  /// screen would jump up, away from the finger.
  late final double topSpace;

  /// Room below them, so the list can be at [foldedScroll].
  late final double bottomSpace;

  /// Where to scroll to on folding.
  late final double foldedScroll;

  /// Which gap between the folders it would land in: 0 is before the first. Null
  /// when it would stay where it is.
  int? gap;

  double _headings(Iterable<String> ids) =>
      ids.fold(0, (sum, s) => sum + (heights[s] ?? 0));

  /// Where to scroll to on unfolding, so that the heading of [id] opens where it
  /// was let go. [ids] is the new order; [scroll] is where the folded list is.
  double unfoldedScroll(List<String> ids, double scroll) {
    double extents(Iterable<String> of) =>
        of.fold(0, (sum, s) => sum + (_extents[s] ?? 0));
    final above = ids.takeWhile((s) => s != id);
    final onScreen = topSpace + _headings(above) - scroll;
    final last = _start + extents(ids) + homeBottomSpace - viewport;
    return (_start + extents(above) - onScreen).clamp(0, max(0, last));
  }
}
