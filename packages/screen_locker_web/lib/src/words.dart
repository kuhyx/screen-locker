/// The single words that the page shows for what the server tells.
library;

/// How old something is, such as `3m`. A missing time is `unknown`, so it never
/// looks like a fresh one.
String wordOfAge(num? seconds) => switch (seconds) {
  null => 'unknown',
  < 0 => 'future',
  < 60 => '${seconds.floor()}s',
  < 3600 => '${seconds ~/ 60}m',
  < 86400 => '${seconds ~/ 3600}h',
  _ => '${seconds ~/ 86400}d',
};

const Map<String, String> _reasons = {
  'enforced': 'Locked',
  'weekly_minimum_met': 'Weekly',
  'scheduled_skip_day': 'Scheduled',
  'relaxed_day': 'Relaxed',
  'relaxed_day_already_skipped': 'Dismissed',
  'workout_logged_today': 'Trained',
  'early_bird_window_active': 'Early',
  'early_bird_banked': 'Banked',
  'early_bird_auto_upgraded': 'Confirmed',
  'sick_day': 'Sick',
  'sick_day_marked': 'Sick',
  'wake_alarm_skip': 'Alarm',
  'heat_skip': 'Heat',
  'mode_makes_no_decision': 'Sync',
};

const Map<String, String> _stages = {
  'scheduled_skip': 'Scheduled',
  'early_bird_pending_expired': 'Expired',
  'early_bird_window_open': 'Early',
  'sick_day': 'Sick',
  'already_logged': 'Trained',
  'wake_alarm_skip': 'Alarm',
  'test_hold_active': 'Testing',
  'relaxed_day_already_skipped': 'Dismissed',
  'relaxed_day': 'Relaxed',
  'weekly_minimum_met': 'Weekly',
  'evening_lockdown_today': 'Evening',
  'would_lock': 'Due',
};

/// The word for the reason of a past decision.
String wordOfReason(String reason) =>
    _reasons[reason] ?? reason.replaceAll('_', ' ');

/// The word for the step that decides now.
String wordOfStage(String stage) =>
    _stages[stage] ?? stage.replaceAll('_', ' ');

/// The hours of play that steam-backlog-enforcer gives on such a day.
int hoursOfPlay({required bool hasWorkout}) => hasWorkout ? 8 : 6;
