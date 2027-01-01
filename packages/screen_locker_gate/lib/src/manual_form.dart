/// The form for a workout written down by hand. All monitors show the same one.
library;

import 'package:flutter/widgets.dart';
import 'package:screen_locker_gate/src/glyphs.dart';
import 'package:screen_locker_pc/gate_window.dart';

/// One field. A sign in brackets means that it may stay empty.
enum FormCell {
  /// When it began.
  start('${Sign.clock}▶'),

  /// When it ended.
  end('${Sign.clock}■'),

  /// Where it was.
  place('⌖'),

  /// How he got there.
  transport('⇄'),

  /// What it cost.
  cost('¤'),

  /// The number of the reservation.
  reservationPhone('(▯#)'),

  /// The matches that he won.
  matchesWon('◍✓', isCount: true),

  /// The matches that he lost.
  matchesLost('◍✗', isCount: true),

  /// The sets that he won.
  setsWon('▤✓', isCount: true),

  /// The sets that he lost.
  setsLost('▤✗', isCount: true),

  /// The racket.
  racket('◖'),

  /// The balls.
  balls('•'),

  /// Which other sport.
  otherActivity('✱'),

  /// What he did.
  details('✱≡ ≥$detailsLength', isLong: true),

  /// With what.
  equipment('(⊡)'),

  /// How hard it was.
  effort('▁▃▅▇ 1-$hardestEffort', isCount: true),

  /// What he practiced.
  techniques('(◎)'),

  /// The warming up.
  warmUp('(∿)'),

  /// What hurt.
  pain('(↯)'),

  /// What went well.
  wentWell('+ ≥$thoughtLength', isLong: true),

  /// What to do better.
  toImprove('↑ ≥$thoughtLength', isLong: true),

  /// How it felt.
  feeling('~ ≥$thoughtLength', isLong: true),

  /// The day of it.
  day('□ +0…+$manualDaysAhead');

  new(this.sign, {this.isCount = false, this.isLong = false});

  /// What stands next to it.
  final String sign;

  /// Whether only digits fit.
  final bool isCount;

  /// Whether it has more than one line.
  final bool isLong;
}

/// What is typed so far.
class ManualForm extends ChangeNotifier {
  /// An empty form for [today].
  new(Day today, {required this.warn}) {
    for (final cell in FormCell.values) {
      if (cell.isCount) this[cell].text = '0';
    }
    this[FormCell.effort].text = '5';
    this[FormCell.day].text = '$today';
  }

  /// Gets the reason of a refusal; the screen shows only a sign.
  final GateLog warn;

  final Map<FormCell, TextEditingController> _texts = {
    for (final cell in FormCell.values) cell: TextEditingController(),
  };

  /// The text of [cell].
  TextEditingController operator [](FormCell cell) => _texts[cell]!;

  /// The sport, which decides the fields.
  String get sport => _sport;
  String _sport = tableTennis;
  set sport(String value) {
    _sport = value;
    notifyListeners();
  }

  /// Whether the last try was refused.
  bool get isRefused => _isRefused;
  bool _isRefused = false;

  /// Whether a try goes on.
  bool get isBusy => _isBusy;
  bool _isBusy = false;

  /// Starts a try; false when one goes on already.
  bool begin() {
    if (_isBusy) return false;
    _isBusy = true;
    _isRefused = false;
    notifyListeners();
    return true;
  }

  /// Ends a try. With a [problem], the form stays and shows the fail sign.
  void finish([String? problem]) {
    _isBusy = false;
    _isRefused = problem != null;
    if (problem != null) warn('The manual workout was refused: $problem');
    notifyListeners();
  }

  int _count(FormCell cell) {
    final text = this[cell].text;
    final count = int.tryParse(text.trim());
    if (count == null) warn('${cell.name} is no number ("$text"); taken as 0');
    return count ?? 0;
  }

  /// What is typed, as a draft.
  ManualDraft get draft {
    String text(FormCell cell) => this[cell].text;
    final pain = text(FormCell.pain);
    return ManualDraft(
      sport: sport,
      start: text(FormCell.start),
      end: text(FormCell.end),
      place: text(FormCell.place),
      transport: text(FormCell.transport),
      cost: text(FormCell.cost),
      effort: _count(FormCell.effort),
      wentWell: text(FormCell.wentWell),
      toImprove: text(FormCell.toImprove),
      feeling: text(FormCell.feeling),
      reservationPhone: text(FormCell.reservationPhone),
      techniques: text(FormCell.techniques),
      warmUp: text(FormCell.warmUp),
      pain: pain.isEmpty ? 'none' : pain,
      matchesWon: _count(FormCell.matchesWon),
      matchesLost: _count(FormCell.matchesLost),
      setsWon: _count(FormCell.setsWon),
      setsLost: _count(FormCell.setsLost),
      racket: text(FormCell.racket),
      balls: text(FormCell.balls),
      otherActivity: text(FormCell.otherActivity),
      details: text(FormCell.details),
      equipment: text(FormCell.equipment),
    );
  }

  @override
  void dispose() {
    for (final text in _texts.values) {
      text.dispose();
    }
    super.dispose();
  }
}
