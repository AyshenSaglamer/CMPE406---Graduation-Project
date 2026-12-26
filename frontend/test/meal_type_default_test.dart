import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/utils/api_enums.dart';

void main() {
  group('mealTypeForTime', () {
    String at(int hour, [int minute = 0]) =>
        mealTypeForTime(DateTime(2026, 12, 16, hour, minute));

    test('morning is breakfast', () {
      expect(at(5), 'Breakfast');
      expect(at(8, 30), 'Breakfast');
      expect(at(10, 59), 'Breakfast');
    });

    test('midday is lunch', () {
      expect(at(11), 'Lunch');
      expect(at(14, 59), 'Lunch');
    });

    test('evening is dinner', () {
      expect(at(18), 'Dinner');
      expect(at(21, 59), 'Dinner');
    });

    test('afternoon, late night and early morning are snacks', () {
      expect(at(15), 'Snack');
      expect(at(17, 6), 'Snack');
      expect(at(22), 'Snack');
      expect(at(0), 'Snack');
      expect(at(4, 59), 'Snack');
    });

    test('always one of the form\'s options', () {
      for (var h = 0; h < 24; h++) {
        expect(mealTypeOptions.keys, contains(at(h)));
      }
    });
  });
}
