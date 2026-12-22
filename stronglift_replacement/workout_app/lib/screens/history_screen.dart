/// Progress screen: total-load view plus per-exercise drill-down.
///
/// "Total" (default): total-volume chart, full calendar, all sessions.
/// Specific exercise: streak card, weight chart, calendar and session list.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:workout_app/models/manual_workout.dart';
import 'package:workout_app/models/run_record.dart';
import 'package:workout_app/models/run_track.dart';
import 'package:workout_app/sandbox/sandbox_log.dart';
import 'package:workout_app/screens/run_detail_screen.dart';
import 'package:workout_app/services/done_today.dart';
import 'package:workout_app/services/extra_rollover.dart';
import 'package:workout_app/services/map_tile_cache.dart';
import 'package:workout_app/services/run_format.dart';
import 'package:workout_app/services/run_history_merge.dart';
import 'package:workout_app/services/storage_service.dart';
import 'package:workout_app/services/workout_sync_service.dart';
import 'package:workout_app/ui/theme.dart';
import 'package:workout_app/widgets/animated_counter.dart';
import 'package:workout_app/widgets/calendar_widget.dart';

part 'history_screen_charts.dart';
part 'history_screen_data.dart';
part 'history_screen_load.dart';
part 'history_screen_painter.dart';
part 'history_screen_planned.dart';
part 'history_screen_runs.dart';
part 'history_screen_tiles.dart';

const _kTotal = 'Total (all workouts)';

/// Screen showing workout history with per-exercise drill-down and charts.
class HistoryScreen extends StatefulWidget {
  /// Creates a [HistoryScreen].
  ///
  /// [httpClient] is injected only by tests, so the synced-workout fetch can
  /// be driven without real network — same pattern as `SettingsScreen`.
  ///
  /// [firebaseFactory] is likewise tests-only, and is NOT redundant with
  /// [httpClient]: the sync guard short-circuits on "no backend configured",
  /// and it asks Firebase that question directly. On a desktop that has a
  /// cached refresh token the real factory answers yes, so the guard opens and
  /// the fetch goes to the network even with the sync token faked away.
  const HistoryScreen({
    super.key,
    this.httpClient,
    this.firebaseFactory,
    this.clock,
    this.tileProviderOpener = openOsmTileProvider,
  });

  /// Overrides the HTTP client used to read synced workouts (tests only).
  final http.Client? httpClient;

  /// Overrides how a Firebase account is discovered (tests only).
  final Future<FirebaseRestClient?> Function()? firebaseFactory;

  /// Decides which manual entries are still PLANNED (dated after today);
  /// defaults to [DateTime.now], injected by tests.
  final DateTime Function()? clock;

  /// Where a run's map tiles come from; a fake in tests.
  final TileProviderOpener tileProviderOpener;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<Map<String, dynamic>> _rows = [];
  List<Map<String, dynamic>> _syncedRows = [];
  List<Map<String, dynamic>> _plannedRows = [];
  List<RunRecord> _runs = [];
  ExtraRollover _rollover = ExtraRollover.empty;
  bool _loading = true;
  String _selected = _kTotal;
  List<String> _exerciseNames = [];
  ExerciseState? _selectedState;
  DateTime _calendarMonth = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  /// Lets the `_HistoryLoad` extension call the protected [setState].
  void _applyState(VoidCallback fn) => setState(fn);

  Future<void> _pickExercise(String name) async {
    ExerciseState? state;
    if (name != _kTotal) {
      state = await StorageService.instance.getExerciseState(name);
    }
    if (mounted) {
      setState(() {
        _selected = name;
        _selectedState = state;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final allNames = [_kTotal, ..._exerciseNames];
    final isTotal = _selected == _kTotal;

    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: colorScheme.surfaceContainerHigh,
        title: const Icon(Icons.timeline, size: 20, semanticLabel: 'Progress'),
        iconTheme: IconThemeData(color: colorScheme.onSurface),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          // Synced and planned entries count too: a phone with no local
          // sessions must still list (and let the user delete) its plans.
          : _rows.isEmpty &&
                _syncedRows.isEmpty &&
                _plannedRows.isEmpty &&
                _runs.isEmpty
          ? const _EmptyHistory()
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                _ExercisePicker(
                  names: allNames,
                  selected: _selected,
                  onChanged: _pickExercise,
                ),
                const SizedBox(height: 12),
                if (isTotal)
                  ..._buildTotalView()
                else
                  ..._buildExerciseView(_selected),
              ],
            ),
    );
  }

  void _shiftMonth(int delta) => setState(() {
    _calendarMonth = DateTime(
      _calendarMonth.year,
      _calendarMonth.month + delta,
    );
  });

  List<Widget> _buildTotalView() => [
    ..._plannedSection(),
    if (_runs.isNotEmpty) ...[
      _RunsStrip(runs: _runs, rollover: _rollover, onOpen: _openRun),
      const SizedBox(height: 16),
    ],
    const _SectionLabel(
      Icons.stacked_line_chart,
      'TOTAL VOLUME (2-session rolling avg, kg)',
    ),
    const SizedBox(height: 6),
    _WeightChart(points: _rollingAvg2(_totalVolumePoints(_rows))),
    const SizedBox(height: 16),
    _calendar(_allWorkoutDates(_rows, _syncedRows, _runs)),
    const SizedBox(height: 16),
    const _SectionLabel(Icons.list, 'ALL SESSIONS'),
    const SizedBox(height: 8),
    ..._rows.map((row) => _AllSessionTile(row: row, rollover: _rollover)),
    if (_syncedRows.isNotEmpty) ...[
      const SizedBox(height: 16),
      const _SectionLabel(Icons.computer, 'SYNCED FROM PC'),
      const SizedBox(height: 8),
      ..._syncedRows.map(
        (row) => _SyncedWorkoutTile(payload: row, rollover: _rollover),
      ),
    ],
  ];

  List<Widget> _buildExerciseView(String name) => [
    if (_selectedState != null) ...[
      _ProgressStatsCard(state: _selectedState!),
      const SizedBox(height: 12),
    ],
    const _SectionLabel(Icons.show_chart, 'WEIGHT OVER TIME'),
    const SizedBox(height: 6),
    _WeightChart(points: _exerciseWeightPoints(_rows, name)),
    const SizedBox(height: 16),
    _calendar(_exerciseDates(_rows, name)),
    const SizedBox(height: 16),
    // The picker above already names the exercise: a list glyph here.
    _SectionLabel(Icons.list, name),
    const SizedBox(height: 8),
    ..._sessionsForExercise(
      _rows,
      name,
    ).map((s) => _ExerciseSessionTile(session: s)),
  ];
}
