/// The lock demo: the screen stays locked until a workout passes the PC
/// locker's bar. It locks nothing and saves nothing.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_app/site/demo_rules.dart';
import 'package:workout_app/site/lock_demo_shell.dart';
import 'package:workout_app/site_app.dart';

/// The home screen's button: only the browser version has one.
Widget? get siteLockDemoButton => siteApp ? const LockDemoButton() : null;

/// A small floating padlock that opens the lock demo.
class LockDemoButton extends StatelessWidget {
  /// Creates the button.
  const LockDemoButton({super.key});

  @override
  Widget build(BuildContext context) => AppTip(
    word: 'Lock',
    demo: AppDemo.lock,
    child: FloatingActionButton(
      onPressed: () => unawaited(
        showLockDemo(
          context,
          builder: (_, unlock) => DemoWorkoutTask(onUnlock: unlock),
        ),
      ),
      child: const Icon(Icons.lock, semanticLabel: 'Lock demo'),
    ),
  );
}

/// Pick a lift or a run, set what was done, press the check.
class DemoWorkoutTask extends StatefulWidget {
  /// [onUnlock] is called once the entry passes.
  const DemoWorkoutTask({required this.onUnlock, super.key});

  /// Opens the demo lock.
  final VoidCallback onUnlock;

  @override
  State<DemoWorkoutTask> createState() => _DemoWorkoutTaskState();
}

class _DemoWorkoutTaskState extends State<DemoWorkoutTask> {
  bool _run = false;
  int _minutes = 15;
  double _km = 2;
  bool? _passed;

  void _change(VoidCallback change) => setState(() {
    change();
    _passed = null;
  });

  void _check() {
    final passed = demoWorkoutCounts(run: _run, minutes: _minutes, km: _km);
    setState(() => _passed = passed);
    if (passed) widget.onUnlock();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final big = Theme.of(context).textTheme.headlineMedium;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: false,
                icon: Icon(Icons.fitness_center, semanticLabel: 'Lifting'),
              ),
              ButtonSegment(
                value: true,
                icon: Icon(Icons.directions_run, semanticLabel: 'Run'),
              ),
            ],
            selected: {_run},
            onSelectionChanged: (picked) => _change(() => _run = picked.single),
          ),
          const SizedBox(height: 24),
          Text('$_minutes min', style: big),
          Slider(
            value: _minutes.toDouble(),
            max: 60,
            divisions: 60,
            label: '$_minutes min',
            semanticFormatterCallback: (v) => '${v.round()} min',
            onChanged: (v) => _change(() => _minutes = v.round()),
          ),
          if (_run) ...[
            Text('${_km.toStringAsFixed(1)} km', style: big),
            Slider(
              value: _km,
              max: 8,
              divisions: 80,
              label: '${_km.toStringAsFixed(1)} km',
              semanticFormatterCallback: (v) => '${v.toStringAsFixed(1)} km',
              onChanged: (v) => _change(() => _km = (v * 10).round() / 10),
            ),
          ],
          const SizedBox(height: 24),
          // The bar, as the locker states it.
          Text(
            _run
                ? '≥ $kDemoMinMinutes min  /  ≥ $kDemoMinKm km'
                : '≥ $kDemoMinMinutes min',
          ),
          const SizedBox(height: 16),
          IconButton.filled(
            tooltip: 'Check',
            icon: const Icon(Icons.check, semanticLabel: 'Check'),
            onPressed: _check,
          ),
          if (_passed == false)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Icon(
                Icons.block,
                color: colors.error,
                size: 32,
                semanticLabel: 'Not enough yet',
              ),
            ),
        ],
      ),
    );
  }
}
