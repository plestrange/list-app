/// Order is a number with gaps: dragging one thing rewrites one document.
const positionGap = 1024.0;

/// A position after [last], or the first position when there is none.
double positionAfter(double? last) =>
    last == null ? positionGap : last + positionGap;

/// A position before [first], or the first position when there is none.
double positionBefore(double? first) =>
    first == null ? positionGap : first - positionGap;

/// The midpoint of two neighbours, or null when there's no room left (the
/// midpoint isn't strictly between them, or they're closer than 1e-9): the
/// caller then respaces the group.
double? positionBetween(double before, double after) {
  if (after - before < 1e-9) return null;
  final middle = (before + after) / 2;
  return middle > before && middle < after ? middle : null;
}

/// Fresh positions for a group of [count], one gap apart.
List<double> respaced(int count) => [
  for (var i = 1; i <= count; i++) i * positionGap,
];

/// Orders by position, then by document ID so two phones agree on ties.
int comparePositioned(double a, String idA, double b, String idB) {
  final byPosition = a.compareTo(b);
  return byPosition != 0 ? byPosition : idA.compareTo(idB);
}
