/// Monthly calendar showing which days had workouts.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Monthly calendar widget that highlights days with completed workouts.
class WorkoutCalendar extends StatelessWidget {
  /// Creates a [WorkoutCalendar].
  const WorkoutCalendar({
    required this.workoutDates,
    required this.month,
    required this.onPrevMonth,
    required this.onNextMonth,
    super.key,
  });

  /// Set of YYYY-MM-DD date strings that had at least one workout.
  final Set<String> workoutDates;

  /// Only the year and month of this DateTime are used.
  final DateTime month;

  /// Called when the user taps the previous-month chevron.
  final VoidCallback onPrevMonth;

  /// Called when the user taps the next-month chevron.
  final VoidCallback onNextMonth;

  // textgate: weekday headers are dots (weekend dots hollow) and the
  // month header is `08.2026`; the old words are spoken only.
  static const _weekdaySemanticsLabels = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  String _dateKey(int year, int m, int day) =>
      '$year-${m.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final year = month.year;
    final m = month.month;
    final daysInMonth = DateTime(year, m + 1, 0).day;
    // weekday: 1=Mon..7=Sun → offset 0..6
    final firstWeekday = DateTime(year, m).weekday - 1;
    final totalCells = firstWeekday + daysInMonth;
    final rows = (totalCells / 7).ceil();

    return AppCard(
      padding: const EdgeInsets.all(12),
      // The card would otherwise read out every day and header as one node.
      child: Semantics(
        explicitChildNodes: true,
        child: Column(
          children: [
            // Month navigation header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                AppTip(
                  word: 'Previous',
                  child: IconButton(
                    icon: const Icon(Icons.chevron_left),
                    onPressed: onPrevMonth,
                  ),
                ),
                Text(
                  '${m.toString().padLeft(2, '0')}.$year',
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.bold,
                    fontSize: AppTextSize.label,
                  ),
                ),
                AppTip(
                  word: 'Next',
                  child: IconButton(
                    icon: const Icon(Icons.chevron_right),
                    onPressed: onNextMonth,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // Day-of-week headers
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                for (var i = 0; i < 7; i++)
                  SizedBox(
                    width: 30,
                    child: Semantics(
                      label: _weekdaySemanticsLabels[i],
                      child: Center(
                        child: AppDot(
                          // Weekend: hollow ring; weekday: filled dot.
                          hollow: i >= 5,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            // Day grid
            ...List.generate(rows, (row) {
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: List.generate(7, (col) {
                  final cell = row * 7 + col;
                  final day = cell - firstWeekday + 1;
                  if (day < 1 || day > daysInMonth) {
                    return const SizedBox(width: 30, height: 30);
                  }
                  final key = _dateKey(year, m, day);
                  final worked = workoutDates.contains(key);
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: SizedBox.square(
                      dimension: 30,
                      child: AppDayCell(
                        '$day',
                        onTap: null,
                        tone: worked
                            ? AppPillTone.success
                            : AppPillTone.neutral,
                        muted: !worked,
                      ),
                    ),
                  );
                }),
              );
            }),
          ],
        ),
      ),
    );
  }
}
