/// A declared test hold keeps every window of this lock away.
library;

import 'dart:io';

import 'package:holds/holds.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// Why the lock was skipped.
const holdReason = 'test_hold_active';

/// How often an open window looks for a hold that started.
const holdPoll = Duration(seconds: 30);

/// Whether a hold covers this lock now. Holds that cannot be read are no hold.
bool workoutHoldActive(LockerHome home) {
  try {
    return Holds(
      log: home.warn,
      clock: home.clock,
      environment: {...Platform.environment, 'HOME': home.home},
    ).covers('workout');
  } on Exception catch (error) {
    home.warn('Could not read the test holds, so the lock stays: $error');
    return false;
  }
}
