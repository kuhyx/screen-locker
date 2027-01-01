/// What the server answers, with only the parts that the page shows.
///
/// Each part is read while it loads. An answer of another shape is then an
/// error on the page, and not an empty card.
library;

/// A decoded JSON object.
typedef Json = Map<String, Object?>;

List<Json> _objects(Object? list) =>
    (list! as List<Object?>).cast<Json>().toList();

/// A locker that has decided to lock, and waits until the screen is free.
class QueueWait {
  /// Reads it from [json].
  new fromJson(Json json)
    : holders = (json['blocked_by']! as List<Object?>).cast<String>().toList(),
      minutes = ((json['elapsed_seconds']! as num) / 60).round();

  /// Who holds the screen.
  final List<String> holders;

  /// How long it has waited.
  final int minutes;
}

/// The answer of `/api/status`.
class StatusAnswer {
  new _(Json json, Json week, Json lock)
    : compliance = json['compliance_state']! as String,
      hasWorkout = (json['gaming']! as Json)['workout_today']! as bool,
      queue = switch (json['queue_wait']) {
        null => null,
        final wait => QueueWait.fromJson(wait as Json),
      },
      isRunning = json['locker_running'] as bool?,
      counted = week['counted_count']! as int,
      minimum = week['minimum']! as int,
      fired = lock['fired']! as bool,
      stage = lock['stage']! as String,
      isDegraded = lock['sources_degraded']! as bool,
      reason = lock['reason']! as String;

  /// Reads it from [json].
  factory fromJson(Json json) {
    final snapshot = json['snapshot']! as Json;
    return StatusAnswer._(
      json,
      snapshot['week']! as Json,
      snapshot['lock_explanation']! as Json,
    );
  }

  /// The state in one code, such as `ok`, `warn` or `lock`.
  final String compliance;

  /// Whether steam-backlog-enforcer sees a workout today.
  final bool hasWorkout;

  /// The wait for the screen; null when nothing waits.
  final QueueWait? queue;

  /// Whether the locker runs; null when nobody could ask.
  final bool? isRunning;

  /// The workouts of this week that count.
  final int counted;

  /// The workouts that a week needs.
  final int minimum;

  /// Whether the lock would close now.
  final bool fired;

  /// The step that decided.
  final String stage;

  /// Whether a source could not be read.
  final bool isDegraded;

  /// The long text of the decision.
  final String reason;

  /// The names of the sources that could not be read; null when not named.
  String? get unread =>
      RegExp('Could not read: (.*?) —').firstMatch(reason)?.group(1);
}

/// One timer that starts the locker.
class TimerHealth {
  /// Reads it from [json].
  new fromJson(Json json)
    : name = json['name']! as String,
      isEnabled = json['enabled']! as bool,
      isArmed = json['armed']! as bool;

  /// The name of its unit.
  final String name;

  /// Whether it starts with the PC.
  final bool isEnabled;

  /// Whether it will start the locker.
  final bool isArmed;
}

/// The answer of `/api/health`.
class HealthAnswer {
  /// Reads it from [json].
  new fromJson(Json json)
    : isChecked = json['timers_checked']! as bool,
      timers = _objects(json['timers']).map(TimerHealth.fromJson).toList(),
      isArmed = json['armed']! as bool,
      isDisarmed = json['disarmed']! as bool,
      marker = json['disarm_marker']! as String,
      logAge = json['log_age_seconds'] as num?,
      decisionAge = json['last_decision_age_seconds'] as num?;

  /// Whether systemd could be asked.
  final bool isChecked;

  /// The timers.
  final List<TimerHealth> timers;

  /// Whether the locker can lock.
  final bool isArmed;

  /// Whether the [marker] exists, which switches the locker off.
  final bool isDisarmed;

  /// The file that switches the locker off.
  final String marker;

  /// Seconds since the last workout was written; null when unknown.
  final num? logAge;

  /// Seconds since the last decision; null when unknown.
  final num? decisionAge;
}

/// One past decision.
class Decision {
  /// Reads it from [json].
  new fromJson(Json json)
    : time = (json['local_time'] ?? json['timestamp'])! as String,
      lastTime = (json['local_last_time'] ?? json['last_timestamp']) as String?,
      isLocked = json['locked'] as bool?,
      reason = json['reason']! as String,
      also = ((json['also'] as String?) ?? '')
          .split(',')
          .where((code) => code.isNotEmpty)
          .toList(),
      count = json['weekly_count'] as int?,
      minimum = json['weekly_required'] as int?,
      repeats = (json['repeat_count'] as int?) ?? 1;

  /// When it was made. The server writes it, as LibreWolf shows each page UTC.
  final String time;

  /// When the last of its [repeats] was made.
  final String? lastTime;

  /// Whether it locked; null for a run that decides nothing.
  final bool? isLocked;

  /// The code of the reason.
  final String reason;

  /// The codes of the other reasons that were true.
  final List<String> also;

  /// The workouts of that week; null when not written.
  final int? count;

  /// The workouts that the week needed.
  final int? minimum;

  /// How many equal decisions in a row this stands for.
  final int repeats;
}

/// The answer of `/api/decisions`.
class DecisionsAnswer {
  /// Reads it from [json].
  new fromJson(Json json)
    : total = json['total']! as int,
      decisions = _objects(json['decisions']).map(Decision.fromJson).toList();

  /// How many are written.
  final int total;

  /// The newest of them.
  final List<Decision> decisions;
}
