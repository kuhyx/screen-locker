import 'dart:math';

import 'package:collection/collection.dart';
import 'package:screen_locker_pc/src/manual/manual_budget.dart';
import 'package:screen_locker_pc/src/manual/manual_draft.dart';
import 'package:screen_locker_pc/src/manual/manual_ingest.dart';
import 'package:screen_locker_pc/src/manual/manual_pending.dart';
import 'package:screen_locker_pc/src/sync/sync_records.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

const _ledger = '.local/share/workout_locker/ledger.json';
const _pending = 'code/manual_pending.json';

const _draft = '''
from screen_locker._manual_sync_draft import _draft_or_report
from screen_locker._manual_workout import (build_entry, build_sync_payload,
    validate_manual_workout)
found = []
for row in json.loads((_home / 'records.json').read_text()):
    draft = _draft_or_report('x', row)
    if draft is None:
        found.append(None)
        continue
    problem = validate_manual_workout(draft)
    found.append([problem, None if problem else [
        build_entry(draft), build_sync_payload(draft, '2027-01-02')]])
out(found)
''';

const _days = '''
from dataclasses import astuple
from screen_locker._manual_future import (budget_error_for_date,
    budget_usage_for_date, validate_workout_date)
days = json.loads((_home / 'days.json').read_text())
out([[validate_workout_date(day), budget_error_for_date(LOG, day),
      astuple(budget_usage_for_date(LOG, day))] for day in days])
''';

const _ingest = '''
from screen_locker._manual_sync import ingest_manual_records
from screen_locker._manual_pending import (local_pending_records,
    pending_future_dates, pending_ledger_records, settle_pending)
records = [tuple(r) for r in json.loads((_home / 'records.json').read_text())]
paid = []
ahead = pending_future_dates(LOG, records)
done = ingest_manual_records(LOG, records,
    on_ingested=lambda entry, before: paid.append([entry, before]))
held = {i: r.to_dict() for i, r in pending_ledger_records().items()}
waiting = local_pending_records()
settled = settle_pending(LOG, ['gone'])
out([ahead, done, paid, held, waiting, settled])
''';

const _schedule = '''
from screen_locker._manual_pending import add_pending
out([add_pending(i, p, 'desk-1')
     for i, p in json.loads((_home / 'records.json').read_text())])
''';

const _long = 'We played for a long time, and then a little more of it.';

/// A workout by hand as a phone sends it, now and then a wrong one.
Payload _payload(Random random, String day, {bool isGood = false}) {
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  bool rarely(int turns) => !isGood && random.nextInt(turns) == 0;
  final sport = rarely(20) ? 'chess' : pick(['table_tennis', 'other']);
  Object? count() => rarely(25)
      ? pick<Object?>([' 7 ', 'many', true, null, '-1', '1_0', 2.9, -3])
      : 1 + random.nextInt(6);
  String thought() => rarely(25) ? ' short ' : ' $_long ${random.nextInt(9)}';
  final hour = 10 + random.nextInt(8);
  final payload = <String, Object?>{
    'kind': rarely(30) ? 'manual' : 'manual_workout',
    'date': rarely(20)
        ? pick<Object?>([null, 7, '', '2027-02-30', ' 2027-01-01 '])
        : day,
    'sport': sport,
    'start_time': rarely(25) ? pick(['8:05', '25:00', '']) : '$hour:00',
    'end_time': rarely(20) ? pick(['9:00', '$hour:30', 'x']) : '${hour + 2}:15',
    'location_name': rarely(25) ? '  ' : ' Hall ${random.nextInt(3)}\n',
    'transport_method': 'bike',
    'cost': pick<Object?>(['20 zł', 20, 12.5]),
    'rpe': rarely(25) ? pick<Object?>([0, 11, '5', 'x', null]) : 7,
    'went_well': thought(),
    'to_improve': thought(),
    'overall_feeling': thought(),
    if (random.nextBool()) 'warm_up_minutes': pick<Object?>([10, '10', null]),
    if (random.nextBool()) 'pain_or_injury': 'knee',
    if (random.nextBool()) 'reservation_phone': '600 100 200',
    if (random.nextBool()) 'techniques_practiced': 'topspin',
    for (final key in ['matches_won', 'matches_lost', 'sets_won', 'sets_lost'])
      if (!rarely(20)) key: count(),
    'racket': rarely(25) ? '' : 'Butterfly',
    'balls': rarely(25) ? ' ' : 'Nittaku',
    'activity_type': rarely(25) ? '' : pick(['yoga', ' swimming ']),
    'activity_details': rarely(25) ? 'short' : _long,
    if (random.nextBool()) 'equipment': 'mat',
  };
  if (rarely(15)) payload.remove(pick([...payload.keys]));
  if (rarely(40)) return {'kind': 'manual_workout', 'date': day};
  return payload;
}

/// A log with manual workouts and others on some days around today.
Map<String, Object?> _log(TwinHomes homes, Random random) => {
  for (var back = 40; back >= 0; back--)
    if (random.nextInt(7) == 0)
      '${homes.ours.today() - back}': [
        for (var i = 0; i <= random.nextInt(2); i++)
          _signed(homes, {
            'timestamp': '${homes.ours.today() - back}T12:0$i:00+00:00',
            'workout_data': {
              'type': random.nextInt(3) > 0
                  ? 'manual_workout'
                  : 'phone_verified',
              'source': 'seeded $back',
              'start_time': '1$i:00',
            },
          }),
      ],
};

Map<String, Object?> _signed(TwinHomes homes, Map<String, Object?> entry) => {
  ...entry,
  'hmac': homes.ours.integrity.sign(entry),
};

void main() {
  for (var seed = 0; seed < 6; seed++) {
    test('the same draft, problem and entry, $seed', () {
      final random = seeded(seed);
      final homes = TwinHomes();
      final rows = [
        for (var i = 0; i < 150; i++) _payload(random, '2027-01-02'),
      ];
      homes.seed('records.json', rows);
      final ours = [
        for (final row in rows)
          switch (draftOf(homes.ours, 'x', row)) {
            null => null,
            final draft => [
              draft.problem,
              if (draft.problem == null)
                [draft.toData(), draft.toPayload(homes.ours.today() + 1)]
              else
                null,
            ],
          },
      ];
      final theirs = homes.python(_draft)! as List;
      for (final (i, row) in rows.indexed) {
        expect(asJson(ours[i]), theirs[i], reason: '$row');
      }
      final problems = {for (final found in ours.nonNulls) found.first};
      expect(problems, hasLength(greaterThan(6)));
      expect(problems, contains(null));
    });

    test('the same budget of each day, $seed', () {
      final homes = TwinHomes();
      homes.seed('code/log.json', _log(homes, seeded(seed)));
      final days = [for (var i = -40; i < 12; i++) homes.ours.today() + i];
      homes.seed('days.json', [for (final day in days) '$day']);
      final budget = ManualBudget.of(homes.ours);
      final ours = [
        for (final day in days)
          [
            dayProblem('$day', today: homes.ours.today()),
            budget.problemOn(day),
            [budget.usageOn(day).week, budget.usageOn(day).month],
          ],
      ];
      expect(asJson(ours), homes.python(_days));
    });

    test('the same log and plans after made-up records, $seed', () async {
      final random = seeded(seed + 50);
      final homes = TwinHomes();
      final today = homes.ours.today();
      String someDay() => '${today + (random.nextInt(14) - 6)}';
      homes.seed('code/log.json', _log(homes, random));
      final planned = [
        for (var i = 0; i < 5; i++)
          (
            i == 0 ? 'gone' : 'manual:${someDay()}T1$i:00',
            _payload(random, someDay(), isGood: true),
          ),
      ];
      homes.seed('records.json', [
        for (final (id, payload) in planned) [id, payload],
      ]);
      final plans = ManualPending(homes.ours);
      expect([
        for (final (id, payload) in planned) plans.add(id, payload, 'desk-1'),
      ], homes.python(_schedule));
      homes.expectSame(_pending);

      final records = [
        ...planned,
        for (var i = 0; i < 25; i++)
          ('r${random.nextInt(20)}', _payload(random, someDay())),
      ];
      homes.seed('records.json', [
        for (final (id, payload) in records) [id, payload],
      ]);
      final paid = <Object?>[];
      final ahead = {
        for (final MapEntry(:key, :value) in plans.daysAhead(records).entries)
          key: '$value',
      };
      final done = await ManualIngest(homes.ours).ingest(
        records,
        onIngested: (entry, before) async => paid.add([entry, before]),
      );
      final held = {
        for (final MapEntry(:key, :value) in plans.records().entries)
          key: value.toJson(),
      };
      final waiting = [
        for (final (id, payload) in plans.waiting()) [id, payload],
      ];
      final settled = plans.settle(['gone']);
      expect(
        asJson([ahead, done, paid, held, waiting, settled]),
        homes.python(_ingest),
      );
      expect(held, hasLength(greaterThan(2)));
      expect(settled, contains('gone'));
      homes
        ..expectSame('code/log.json')
        ..expectSame(_pending);
      if (done.isNotEmpty) homes.expectSame(_ledger);
    });
  }

  test('the limits are those of the phone', () {
    expect([manualPerWeek, manualPerMonth, manualDaysAhead].sum, 19);
  });
}
