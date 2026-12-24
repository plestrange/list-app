import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/shopping_models.dart';
import 'package:lists/shopping/check_history.dart';

ShoppingEntry _checked(String id, {bool checked = true, String by = 'u1'}) =>
    ShoppingEntry(
      id: id,
      name: id,
      aisleId: '',
      note: '',
      checked: checked,
      checkedAt: null,
      position: 0,
      addedBy: 'u1',
      checkedBy: checked ? by : '',
      createdAt: null,
    );

void main() {
  test('newest first, one at a time', () {
    final history = CheckHistory()
      ..add('a')
      ..add('b');
    final entries = [_checked('a'), _checked('b')];
    expect(history.latest(entries, 'u1')?.id, 'b');
    history.remove('b');
    expect(history.latest(entries, 'u1')?.id, 'a');
    history.remove('a');
    expect(history.latest(entries, 'u1'), isNull);
  });

  test('checking something again makes it the newest', () {
    final history = CheckHistory()
      ..add('a')
      ..add('b')
      ..add('a');
    final entries = [_checked('a'), _checked('b')];
    expect(history.latest(entries, 'u1')?.id, 'a');
    history.remove('a');
    expect(history.latest(entries, 'u1')?.id, 'b');
  });

  test('keeps the last ten', () {
    final history = CheckHistory();
    final entries = [for (var i = 0; i < 11; i++) _checked('$i')];
    for (final e in entries) {
      history.add(e.id);
    }
    final undone = <String>[];
    for (
      var e = history.latest(entries, 'u1');
      e != null;
      e = history.latest(entries, 'u1')
    ) {
      undone.add(e.id);
      history.remove(e.id);
    }
    expect(undone, [for (var i = 10; i > 0; i--) '$i']);
  });

  test('skips what was deleted, put back, or checked by someone else', () {
    final history = CheckHistory()
      ..add('mine')
      ..add('deleted')
      ..add('back')
      ..add('theirs');
    final entries = [
      _checked('mine'),
      _checked('back', checked: false),
      _checked('theirs', by: 'u2'),
    ];
    expect(history.latest(entries, 'u1')?.id, 'mine');
  });
}
