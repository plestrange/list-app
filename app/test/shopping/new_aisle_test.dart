import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/shopping_models.dart';
import 'package:lists/shopping/new_aisle.dart';

import '../fake_auth.dart';

void main() {
  const veg = Aisle(id: 'a1', name: 'Veg', ruleAisle: 'produce');

  test("a starter aisle's name brings its rules, unless they're taken", () {
    expect(ruleAisleFor('pantry ', const [veg], testRules), 'pantry');
    expect(ruleAisleFor('Lumber', const [veg], testRules), isNull);
    expect(ruleAisleFor('Produce', const [], testRules), 'produce');
    expect(ruleAisleFor('Produce', const [veg], testRules), isNull);
    expect(ruleAisleFor('Pantry', const [], null), isNull);
  });

  test('names match ignoring case and spaces around them', () {
    expect(aisleNamed(const [veg], ' VEG ')?.id, 'a1');
    expect(aisleNamed(const [veg], 'Vegetables'), isNull);
    expect(isOtherName(' other '), isTrue);
    expect(isOtherName('Others'), isFalse);
  });
}
