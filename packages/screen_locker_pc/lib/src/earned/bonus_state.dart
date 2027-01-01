/// What the shutdown of today has in it already: `shutdown_base.json`.
///
/// The daily reset and each live pass stamp what they paid, so that nothing is
/// paid twice.
library;

import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/earned/gates.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/state_file.dart';

/// The stamps of one day. Hold the lock of the file around each use.
class BonusState {
  /// Reads the stamps.
  new(LockerHome home, this.today)
    : _file = StateFile(home, home.shutdownBase, label: 'Shutdown state') {
    _state = _file.read();
  }

  /// The day they are about.
  final Day today;

  final StateFile _file;
  late Map<String, Object?> _state;

  /// Whether the reset of today is done.
  bool get isReset => _state['last_reset_date'] == '$today';

  /// The minutes of the daily gate [earner] that are in; [full] is all of them.
  int minutesOf(Earner earner, int full) {
    // The stamp of the old kind, which means the full bonus.
    if (_state['${earner.name}_bonus_date'] == '$today') return full;
    return _stamp('${earner.name}_bonus_minutes', 'minutes');
  }

  /// The units of the counted gate [earner] that are in.
  int unitsOf(Earner earner) => _stamp('${earner.name}_bonus_units', 'units');

  int _stamp(String key, String field) => switch (_state[key]) {
    {'date': final date} && final Map<String, Object?> stamp
        when date == '$today' =>
      switch (stamp[field]) {
        final int count when count > 0 => count,
        _ => 0,
      },
    _ => 0,
  };

  /// Stamps that [minutes] of [earner] are in.
  void saveMinutes(Earner earner, int minutes) {
    _state['${earner.name}_bonus_minutes'] = {
      'date': '$today',
      'minutes': minutes,
    };
    _file.write(_state);
  }

  /// Stamps that [units] of [earner] are in.
  void saveUnits(Earner earner, int units) {
    _state['${earner.name}_bonus_units'] = {'date': '$today', 'units': units};
    _file.write(_state);
  }

  /// Starts the day with what a reset has paid: [terms].
  void saveReset(Iterable<Term> terms) {
    _state = {
      'last_reset_date': '$today',
      for (final Term(:earner, :answer, :shutdownMinutes) in terms)
        if (earner.kind == EarnerKind.flat && shutdownMinutes != 0)
          '${earner.name}_bonus_minutes': {
            'date': '$today',
            'minutes': shutdownMinutes,
          }
        else if (earner.kind == EarnerKind.counted &&
            isGate(earner) &&
            (answer ?? 0) != 0)
          '${earner.name}_bonus_units': {'date': '$today', 'units': answer},
    };
    _file.write(_state);
  }
}
