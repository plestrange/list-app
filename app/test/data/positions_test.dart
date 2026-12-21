import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/positions.dart';

void main() {
  test('between two neighbours is the midpoint', () {
    expect(positionBetween(1024, 2048), 1536);
  });

  test('no room left returns null', () {
    var hi = 2048.0;
    for (var i = 0; i < 60; i++) {
      final m = positionBetween(1024, hi);
      if (m == null) return;
      hi = m;
    }
    fail('never ran out of room');
  });

  test('equal or reversed neighbours have no room', () {
    expect(positionBetween(5, 5), isNull);
    expect(positionBetween(6, 5), isNull);
  });

  test('after the last and before the first leave a gap', () {
    expect(positionAfter(null), positionGap);
    expect(positionAfter(3000), 3000 + positionGap);
    expect(positionBefore(null), positionGap);
    expect(positionBefore(3000), 3000 - positionGap);
  });

  test('respaced numbers a group from one gap', () {
    expect(respaced(3), [positionGap, 2 * positionGap, 3 * positionGap]);
    expect(respaced(0), isEmpty);
  });

  test('ties sort by id', () {
    expect(comparePositioned(5, 'b', 5, 'a'), greaterThan(0));
    expect(comparePositioned(5, 'a', 5, 'b'), lessThan(0));
    expect(comparePositioned(4, 'z', 5, 'a'), lessThan(0));
  });
}
