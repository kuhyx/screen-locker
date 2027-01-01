import 'package:screen_locker_pc/src/decision/explain.dart';
import 'package:screen_locker_pc/src/decision/source_health.dart';
import 'package:screen_locker_pc/src/decision/web_decisions.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

const _explain = '''
import types
from dataclasses import asdict
from screen_locker import _compliance_state as s
from screen_locker._degraded_sources import DegradedSource
answers = []
for facts, sources in json.loads((_home / 'asked.json').read_text()):
    f = types.SimpleNamespace(**facts)
    s.is_scheduled_skip_today = lambda *a, **k: f.free
    s.is_early_bird_pending = lambda *a, **k: f.pending
    s.is_sick_day_today = lambda *a, **k: f.sick
    s.has_logged_today = lambda *a, **k: f.logged
    s.workout_hold_active = lambda *a, **k: f.held
    s.is_relaxed_day_skipped_today = lambda *a, **k: f.waved
    answers.append(asdict(s.explain_lock_decision(
        log_file=LOG, early_bird_pending_file=LOG,
        weekly_minimum_met=f.enough, relaxed_day=f.relaxed, wake_skip=f.skip,
        evening_lockdown=f.lockdown,
        degraded_sources=[DegradedSource(*one) for one in sources])))
out(answers)
''';

const _health = '''
from datetime import datetime, UTC
from dataclasses import asdict
from screen_locker import _source_health as h, _degraded_sources as d
seen = []
def look(newest):
    found = h.collect_source_findings(newest_synced=newest)
    seen.append([[asdict(one) for one in found], h.explain_findings(found)])
look(datetime.fromisoformat('2027-01-01T10:00:00+00:00'))
d._record_degraded('Firebase', 'HTTP 401')
look(datetime.fromisoformat('2026-12-22T23:30:00+00:00'))
look(None)
out(seen)
''';

const _web = '''
from screen_locker._web_decisions import build_decisions_payload as b
out([b(), b(limit=2), b(limit=0)])
''';

void main() {
  test('the same explanation of made-up facts', () {
    final homes = TwinHomes();
    final random = seeded(11);
    final asked = [
      for (var i = 0; i < 400; i++)
        (
          {
            for (final name in [
              ...['free', 'pending', 'sick', 'logged', 'held', 'waved'],
              ...['enough', 'relaxed', 'skip', 'lockdown'],
            ])
              name: random.nextInt(5) == 0,
          },
          [
            if (random.nextInt(4) == 0) ['Firebase', 'HTTP 401'],
            if (random.nextInt(4) == 0) ['GitHub', 'no é'],
          ],
        ),
    ];
    homes.seed('asked.json', [
      for (final (facts, sources) in asked) [facts, sources],
    ]);
    final ours = [
      for (final (facts, sources) in asked) _explainOurs(facts, sources),
    ];
    expect(ours, homes.python(_explain));
    expect({for (final one in ours) one['stage']}, hasLength(11));
  });

  test('the same doubts about the sources', () {
    final homes = TwinHomes();
    final degraded = DegradedSources();
    final seen = <Object?>[];
    void look(DateTime? newest) {
      final found = sourceFindings(
        degraded,
        newestSynced: newest,
        now: homes.ours.now(),
      );
      seen.add([
        [
          for (final (:name, :headline, :detail) in found)
            {'name': name, 'headline': headline, 'detail': detail},
        ],
        explainFindings(found),
      ]);
    }

    look(DateTime.utc(2027, 1, 1, 10));
    degraded.add('Firebase', 'HTTP 401');
    // The date of a record is the one that its own text shows.
    look(DateTime.utc(2026, 12, 22, 22, 30));
    look(null);
    expect(seen, homes.python(_health.replaceAll('T23:30', 'T22:30')));
    degraded.clear();
    expect(degraded.note, isEmpty);
  });

  test('the same decisions for the page', () {
    final homes = TwinHomes()
      ..seed(
        '.local/share/screen_locker/decisions.jsonl',
        '{"reason": "a", "timestamp": "2026-06-30T23:30:00+00:00"}\n'
            '{"reason": "b", "timestamp": "soon", "last_timestamp": 4}\n'
            '{"reason": "c", "timestamp": "2027-01-01T05:04:03.5+00:00", '
            '"last_timestamp": "2027-01-01T14:45:00+00:00"}\n',
      );
    final ours = [
      decisionsPayload(homes.ours),
      decisionsPayload(homes.ours, limit: 2),
      decisionsPayload(homes.ours, limit: 0),
    ];
    expect(ours, homes.python(_web));
    expect(homes.warnings, isNotEmpty);
  });
}

Map<String, Object?> _explainOurs(
  Map<String, bool> facts,
  List<List<String>> sources,
) {
  final degraded = DegradedSources();
  for (final [name, reason] in sources) {
    degraded.add(name, reason);
  }
  final ours = explainLock(
    LockFacts(
      isFreeDay: facts['free']!,
      isPending: facts['pending']!,
      hasMorningSkip: facts['skip']!,
      isSickDay: facts['sick']!,
      hasWorkout: facts['logged']!,
      isHeld: facts['held']!,
      isRelaxed: facts['relaxed']!,
      isRelaxedSkipped: facts['waved']!,
      hasWeeklyMinimum: facts['enough']!,
      hadLockdown: facts['lockdown']!,
    ),
    degraded,
  );
  return {
    'fired': ours.wouldLock,
    'stage': ours.stage,
    'reason': ours.reason,
    'trace': [
      for (final (:name, :fired, :reason) in ours.trace)
        {'name': name, 'fired': fired, 'reason': reason},
    ],
    'auto_upgrade': {
      'would_attempt': ours.wouldUpgrade,
      'via': ours.upgradeVia,
      'reason': ours.upgradeReason,
    },
    'heat_skip_evaluated': false,
    'sources_degraded': ours.sourcesDegraded,
  };
}
