import 'package:flutter_test/flutter_test.dart';
import 'package:screen_locker_web/src/words.dart';

void main() {
  test('an age is short, and a missing one is no fresh one', () {
    expect(
      [null, -1, 0, 59.9, 60, 3599, 3600, 86399, 86400, 200000].map(wordOfAge),
      ['unknown', 'future', '0s', '59s', '1m', '59m', '1h', '23h', '1d', '2d'],
    );
  });

  test('a code has its word, and a new one stays readable', () {
    expect(wordOfReason('enforced'), 'Locked');
    expect(wordOfReason('brand_new'), 'brand new');
    expect(wordOfStage('would_lock'), 'Due');
    expect(wordOfStage('brand_new'), 'brand new');
    expect(hoursOfPlay(hasWorkout: true), 8);
    expect(hoursOfPlay(hasWorkout: false), 6);
  });
}
