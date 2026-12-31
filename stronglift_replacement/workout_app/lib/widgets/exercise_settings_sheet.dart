/// Bottom sheet for one exercise's progression mode, rep range, warmup,
/// streak thresholds, rest lengths, injury pause and manual deload — opened
/// from the mode chip on its workout tile and from the Settings screen.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_app/models/exercise.dart';
import 'package:workout_app/models/exercise_state.dart';
import 'package:workout_app/models/manual_deload.dart';
import 'package:workout_app/models/progression.dart';

part 'exercise_settings_sheet_deload.dart';
part 'exercise_settings_sheet_rest.dart';
part 'exercise_settings_sheet_show.dart';
part 'exercise_settings_sheet_rows.dart';

/// Upper bound for the double-progression rep ceiling `n`.
const int _maxRepsHigh = 50;

/// Default injury-pause length.
const int kDefaultPauseDays = 14;

/// The sheet's contents. Public so tests can pump it without a route.
class ExerciseSettingsSheet extends StatefulWidget {
  /// Creates an [ExerciseSettingsSheet].
  const ExerciseSettingsSheet({
    required this.state,
    required this.onChanged,
    required this.onDeload,
    required this.onTargetChange,
    super.key,
  });

  /// The state being edited, as it was when the sheet opened.
  final ExerciseState state;

  /// Called with the updated state after every edit.
  final ValueChanged<ExerciseState> onChanged;

  /// Persists a manual deload; returns the new state, or null if none.
  final Future<ExerciseState?> Function() onDeload;

  /// Persists a stepper-lowered target; null result means it was refused.
  final TargetChange onTargetChange;

  @override
  State<ExerciseSettingsSheet> createState() => _ExerciseSettingsSheetState();
}

class _ExerciseSettingsSheetState extends State<ExerciseSettingsSheet> {
  late ExerciseState _s = widget.state;
  int _pauseDays = kDefaultPauseDays;

  /// The stepper edits since the sheet opened (or the last "Deload now"):
  /// its start is the cap, and it owns the one event row they share.
  late TargetEditSession _session = _sessionFor(widget.state);

  static TargetEditSession _sessionFor(ExerciseState s) =>
      TargetEditSession(fromWeight: s.weight, fromReps: s.reps);

  /// Applies a stepper tap to [_s] at once, then persists it; a refusal puts
  /// the previous target back so the sheet never shows what was not saved.
  Future<void> _setTarget(double weight, int reps) async {
    final before = _s;
    setState(() => _s = _s.copyWith(weight: weight, reps: reps));
    final saved = await widget.onTargetChange(weight, reps, _session);
    if (saved != null || !mounted) return;
    if (_s.weight == weight && _s.reps == reps) {
      setState(
        () => _s = _s.copyWith(weight: before.weight, reps: before.reps),
      );
    }
  }

  void _update(ExerciseState next) {
    setState(() => _s = next);
    widget.onChanged(next);
  }

  /// Confirms, then deloads. The returned state replaces [_s] so a later
  /// edit in this same sheet does not hand the host a stale weight.
  Future<void> _deload() async {
    if (!await _confirmDeload(context, _s)) return;
    final next = await widget.onDeload();
    if (next == null || !mounted) return;
    setState(() {
      _s = next;
      _session = _sessionFor(next);
    });
  }

  // Numbers and symbols only. Was "+X kg per step; +1 rep once at the Y kg
  // cap" / "+1 rep per step; the weight never changes" / "+1 rep per step
  // up to N, then +X kg and back to M".
  String get _modeHint => switch (_s.mode) {
    ProgressionMode.weight =>
      '+$kWeightIncrement kg  ·  ${_s.maxWeight} kg ⇒ +1',
    ProgressionMode.reps => '+1',
    ProgressionMode.doubleProgression =>
      '+1 … ${_s.repsHigh} ⇒ +$kWeightIncrement kg, ${_s.repsLow}',
  };

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final caption = TextStyle(
      color: colorScheme.onSurfaceVariant,
      fontSize: AppTextSize.caption,
    );
    final isDouble = _s.mode == ProgressionMode.doubleProgression;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _s.name,
              style: TextStyle(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.bold,
                fontSize: AppTextSize.body,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ProgressionMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: ProgressionMode.weight,
                    // Was 'Weight' / 'Reps' / 'Reps→kg'.
                    label: Icon(Icons.fitness_center, semanticLabel: 'Weight'),
                  ),
                  ButtonSegment(
                    value: ProgressionMode.reps,
                    label: Icon(Icons.repeat, semanticLabel: 'Reps'),
                  ),
                  ButtonSegment(
                    value: ProgressionMode.doubleProgression,
                    label: Icon(Icons.trending_up, semanticLabel: 'Reps→kg'),
                  ),
                ],
                selected: {_s.mode},
                onSelectionChanged: (m) => _update(_s.copyWith(mode: m.first)),
              ),
            ),
            const SizedBox(height: 8),
            // Fixed two-line box: the hint's length differs per mode, and a
            // sheet that changes height under the finger is the jump the
            // user asked never to see.
            SizedBox(
              height: 34,
              child: Text(_modeHint, style: caption, maxLines: 2),
            ),
            // Kept laid out in every mode for the same reason.
            Visibility(
              visible: isDouble,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: _SettingRow(
                // Was "+kg at [N] reps, restart at [M]".
                label: '+',
                icon: Icons.fitness_center,
                name: 'Top reps',
                value: _s.repsHigh,
                min: _s.repsLow + 1,
                max: _maxRepsHigh,
                suffix: '↺',
                trailing: _Stepper(
                  name: 'Restart reps',
                  value: _s.repsLow,
                  min: 1,
                  max: _s.repsHigh - 1,
                  onChanged: (v) => _update(_s.copyWith(repsLow: v)),
                ),
                onChanged: (v) => _update(_s.copyWith(repsHigh: v)),
              ),
            ),
            const SizedBox(height: 4),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              // Was 'Warmup set'; the sun matches the warmup rest row.
              title: const Align(
                alignment: Alignment.centerLeft,
                child: Icon(Icons.wb_sunny, semanticLabel: 'Warmup set'),
              ),
              value: _s.hasWarmup,
              onChanged: (v) => _update(_s.copyWith(hasWarmup: v)),
            ),
            _SettingRow(
              // Was "↑ after [N] wins,  ↓ after [M]".
              label: '↑',
              name: 'Wins needed',
              value: _s.successThreshold,
              min: 1,
              max: 5,
              suffix: '↓',
              trailing: _Stepper(
                name: 'Fails allowed',
                value: _s.failThreshold,
                min: 1,
                max: 5,
                onChanged: (v) => _update(_s.copyWith(failThreshold: v)),
              ),
              onChanged: (v) => _update(_s.copyWith(successThreshold: v)),
            ),
            const SizedBox(height: 8),
            _RestRows(state: _s, onChanged: _update),
            const SizedBox(height: 8),
            _PauseRow(
              pausedUntil: _s.isPausedAt(DateTime.now())
                  ? _s.pausedUntil
                  : null,
              days: _pauseDays,
              onDaysChanged: (v) => setState(() => _pauseDays = v),
              onPause: () => _update(
                _s.copyWith(pausedUntil: pauseEnd(DateTime.now(), _pauseDays)),
              ),
              onResume: () => _update(_s.copyWith(resume: true)),
            ),
            _TargetRow(
              state: _s,
              capWeight: _session.fromWeight,
              capReps: _session.fromReps,
              onChanged: (w, r) => unawaited(_setTarget(w, r)),
            ),
            _DeloadRow(state: _s, onDeload: () => unawaited(_deload())),
          ],
        ),
      ),
    );
  }
}
