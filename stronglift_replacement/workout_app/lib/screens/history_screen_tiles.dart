// Session list tiles for HistoryScreen.
//
// See history_screen_charts.dart for why these are `part` files.
part of 'history_screen.dart';

class _SyncedWorkoutTile extends StatelessWidget {
  const _SyncedWorkoutTile({required this.payload, required this.rollover});

  final Map<String, dynamic> payload;
  final ExtraRollover rollover;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final kind = '${payload['kind']}';
    final isRun = kind == 'runnerup_verified';
    final semanticLabel = isRun ? 'Run' : 'Manual';
    final detail = '${payload['source'] ?? ''}';

    return Container(
      // Tests find a tile by date and kind; nothing paints the kind word.
      key: ValueKey('synced-${payload['date']}-$semanticLabel'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        // Neutral — this distinguishes entry TYPE (run vs. manual), not a
        // status/judgment, so it doesn't borrow a semantic status color.
        border: Border.all(color: colorScheme.outline),
      ),
      child: Row(
        children: [
          Icon(
            isRun ? Icons.directions_run : Icons.edit_note,
            color: colorScheme.onSurfaceVariant,
            size: 20,
            semanticLabel: semanticLabel,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // textgate: was "<date> · Run|Manual"; the glyph says which.
                Text(
                  '${payload['date']}',
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                _MovedTo(
                  rollover.movedTo(payloadDay(payload), creditSlot(payload)),
                ),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    style: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: AppTextSize.caption,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// `→ <date>` on an extra workout that counts for a later day; else nothing.
class _MovedTo extends StatelessWidget {
  const _MovedTo(this.day);

  final String? day;

  @override
  Widget build(BuildContext context) => switch (day) {
    null => const SizedBox.shrink(),
    final day => Text(
      '→ $day',
      semanticsLabel: 'Counts for $day',
      style: TextStyle(
        color: Theme.of(context).colorScheme.primary,
        fontSize: AppTextSize.caption,
      ),
    ),
  };
}

class _AllSessionTile extends StatelessWidget {
  const _AllSessionTile({required this.row, required this.rollover});

  final Map<String, dynamic> row;
  final ExtraRollover rollover;

  /// Null for a session too short to count, which therefore never moved.
  String? get _slot =>
      creditSlot(jsonDecode(row['json'] as String) as Map<String, dynamic>);

  String _formatDuration(int secs) {
    final h = secs ~/ 3600;
    final m = (secs ~/ 60).remainder(60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return h > 0 ? '${h}h ${m}m ${s}s' : '${m}m ${s}s';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final status = Theme.of(context).extension<AppStatusColors>()!;
    final succeeded = (row['succeeded'] as int) == 1;
    final type = row['workout_type'] as String;
    final date = row['date'] as String;
    final dur = _formatDuration(row['duration_seconds'] as int);
    final statusColor = succeeded ? status.success : colorScheme.error;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: statusColor),
      ),
      child: Row(
        children: [
          Icon(
            succeeded ? Icons.check_circle : Icons.cancel,
            color: statusColor,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // textgate: was "Workout A · <date>".
                Text(
                  '$type  ·  $date',
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                _MovedTo(rollover.movedTo(date, _slot)),
                Text(
                  dur,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: AppTextSize.caption,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ExerciseSessionTile extends StatelessWidget {
  const _ExerciseSessionTile({required this.session});

  final Map<String, dynamic> session;

  String _formatDuration(int secs) {
    final h = secs ~/ 3600;
    final m = (secs ~/ 60).remainder(60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return h > 0 ? '${h}h ${m}m ${s}s' : '${m}m ${s}s';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final status = Theme.of(context).extension<AppStatusColors>()!;
    final exData = session['exerciseData'] as Map<String, dynamic>;
    final succeeded = (exData['succeeded'] as bool?) == true;
    final date = session['date'] as String;
    final dur = _formatDuration(session['duration_seconds'] as int);
    final weight = (exData['targetWeight'] as num?)?.toDouble();
    final warmupDone = exData['warmupDone'] as bool? ?? false;
    final sets = (exData['sets'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final targetSets = exData['targetSets'] as int? ?? sets.length;
    final doneSets = sets.where((s) => s['succeeded'] == true).length;
    final repsSummary = sets.map((s) => '${s['doneReps']}').join(', ');
    final statusColor = succeeded ? status.success : colorScheme.error;
    final mutedStyle = TextStyle(
      color: colorScheme.onSurfaceVariant,
      fontSize: AppTextSize.caption,
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: statusColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              succeeded ? Icons.check_circle : Icons.cancel,
              color: statusColor,
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  date,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                // textgate: was "20kg · 3/3 sets · ⬤ warmup" / "reps: 5, 5"
                // / "workout: 30m 00s". Now numbers behind glyphs; the warmup
                // is a filled or hollow sun.
                Row(
                  children: [
                    Text(
                      '${weight ?? '?'}kg  ·  $doneSets/$targetSets  ',
                      style: mutedStyle,
                    ),
                    Icon(
                      warmupDone ? Icons.wb_sunny : Icons.wb_sunny_outlined,
                      size: 14,
                      color: mutedStyle.color,
                      semanticLabel: warmupDone ? 'warmup' : 'no warmup',
                    ),
                  ],
                ),
                if (repsSummary.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  _GlyphLine(Icons.repeat, repsSummary, mutedStyle),
                ],
                const SizedBox(height: 2),
                _GlyphLine(Icons.timer, dur, mutedStyle),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A small glyph followed by a number line (textgate: replaces a word
/// prefix such as "reps:" or "workout:").
class _GlyphLine extends StatelessWidget {
  const _GlyphLine(this.icon, this.text, this.style);

  final IconData icon;
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 14, color: style.color),
      const SizedBox(width: 4),
      Text(text, style: style),
    ],
  );
}
