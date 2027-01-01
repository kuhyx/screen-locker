/// Moves the shutdown of today: the daily reset, and each credit as it lands.
///
/// Every move reads the config, adds and writes it again, from three processes.
/// So each public call holds the lock of `shutdown_base.json`, except
/// [Tonight.adjust] and [Tonight.raiseIfSick]: their caller may hold it.
library;

import 'dart:math';

import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/earned/bonus_state.dart';
import 'package:screen_locker_pc/src/earned/gates.dart';
import 'package:screen_locker_pc/src/earned/minutes.dart';
import 'package:screen_locker_pc/src/earned/shutdown_config.dart';
import 'package:screen_locker_pc/src/earned/shutdown_target.dart';
import 'package:screen_locker_pc/src/file_lock.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/state_file.dart';

/// The end of the morning when the config cannot be read.
const int _defaultMorningEnd = 5 * 60;

/// The shutdown of today.
class Tonight {
  /// Over the config, with the sums of [target].
  new(this.config, this.target);

  /// The config that it moves.
  final ShutdownConfig config;

  /// What today has earned.
  final TargetReader target;

  Gates get _gates => target.gates;
  LockerHome get _home => _gates.home;
  EarnedTime get _earned => _gates.earned;

  /// On the first call of a day, writes the base and all that today has earned
  /// already; a credit from just after midnight would get lost otherwise.
  ///
  /// With [again] it repeats the reset of today, and only that: another PC told
  /// of a penalty that the first one left out. Says whether it wrote.
  Future<bool> resetIfNewDay({bool again = false}) =>
      withFileLock(_home.shutdownBase, () async {
        final today = _home.today();
        final state = BonusState(_home, today);
        if (state.isReset != again) return false;
        final (:resolution, :restDay) = await target.of(today);
        final minutes = resolution.shutdownMinutes;
        final wrote = await config.write((
          monWed: minutes,
          thuSun: minutes,
          morningEnd: config.read()?.morningEnd ?? _defaultMorningEnd,
        ));
        if (!wrote) return false;
        _saveLift(0);
        state.saveReset(resolution.terms);
        final paid = [
          for (final term in resolution.terms)
            '${span(term.shutdownMinutes)} ${term.earner.label}',
        ].join(' + ');
        _home.tell(
          'Daily base reset: ${hhmm(minutes)} (base '
          '${hhmm(resolution.base.shutdownMinutes)} + $paid already earned '
          'today${restDay ? '; rest day' : ''}'
          '${resolution.sick ? '; sick day' : ''}).',
        );
        return true;
      });

  /// Pays what the gates have earned since the last pass.
  Future<void> applyBonuses() => withFileLock(_home.shutdownBase, () async {
    final today = _home.today();
    final state = BonusState(_home, today);
    for (final gate in _gates.on(today, EarnerKind.flat)) {
      await _payDaily(gate, state);
    }
    for (final gate in _gates.on(today, EarnerKind.counted)) {
      await _payCounted(gate, state);
    }
    // Last, so it sees all of them; for a day that got sick after its reset.
    await raiseIfSick();
  });

  Future<void> _payDaily(Earner gate, BonusState state) async {
    final today = state.today;
    final full = shutdownMinutesFor(gate, today);
    final paid = state.minutesOf(gate, full);
    if (paid >= full) return;
    final answer = await _gates.units(gate, today);
    if (answer == null) return _gates.warnUnknown(gate);
    final due = await _gates.minutesFor(gate, today, answer);
    if (due <= paid) return;
    if (!await _pay(gate, due - paid)) return;
    state.saveMinutes(gate, due);
    _home.tell(
      '${gate.label} bonus: +${span(due - paid)} shutdown time today.',
    );
  }

  Future<void> _payCounted(Earner gate, BonusState state) async {
    final today = state.today;
    final units = await _gates.units(gate, today);
    if (units == null) return _gates.warnUnknown(gate);
    final paid = state.unitsOf(gate);
    if (units <= paid) return;
    final minutes =
        gate.shutdownFor(units, today) - gate.shutdownFor(paid, today);
    final owes = minutes > 0;
    if (owes && !await _pay(gate, minutes)) return;
    state.saveUnits(gate, units);
    _home.tell(
      '${gate.label} bonus: $units unit(s) today, +${span(minutes)} shutdown '
      'time.',
    );
  }

  Future<bool> _pay(Earner gate, int minutes) async {
    final paid = await adjust(minutes);
    if (!paid) _home.warn('${gate.label} bonus: it is NOT in the shutdown');
    return paid;
  }

  /// Moves the shutdown [minutes] later, up to the ceiling of today; false when
  /// that fails.
  ///
  /// On a sick day it raises the time to the sum of today instead: the credit
  /// is in that sum, and would be paid twice.
  Future<bool> adjust(int minutes) async {
    final today = _home.today();
    if (await _gates.pools.sick.isSickDay(today)) {
      await raiseIfSick();
      return true;
    }
    final times = config.read();
    if (times == null) return false;
    // A floor of an older version may have paid a part of it already.
    final lift = _lift(today);
    final more = max(0, minutes - lift);
    final ceiling = boundedCeiling(_earned.shutdownCeilingFor(today));
    final wrote = await config.write(
      times.moved((time) => min(ceiling, time + more)),
    );
    if (wrote) _saveLift(max(0, lift - minutes));
    return wrote;
  }

  /// On a sick day, raises the shutdown to the sum of today; it never lowers
  /// it. Says whether it did.
  Future<bool> raiseIfSick() async {
    final today = _home.today();
    if (!await _gates.pools.sick.isSickDay(today)) return false;
    return await withFileLock(_home.graceFloor, () async {
      final times = config.read();
      if (times == null) return false;
      final floor = (await target.of(today)).resolution.shutdownMinutes;
      final before = times.on(today);
      if (floor <= before) return false;
      if (!await config.write(times.moved((time) => max(time, floor)))) {
        return false;
      }
      _saveLift(0);
      _home.tell('Sick day: shutdown ${hhmm(before)} -> ${hhmm(floor)}.');
      return true;
    });
  }

  StateFile get _liftFile =>
      StateFile(_home, _home.graceFloor, label: 'Floor lift');

  int _lift(Day today) => switch (_liftFile.read()) {
    {'date': final date, 'lift': final num lift} when date == '$today' => max(
      0,
      lift.toInt(),
    ),
    _ => 0,
  };

  void _saveLift(int lift) =>
      _liftFile.write({'date': '${_home.today()}', 'lift': lift}, indent: null);
}
