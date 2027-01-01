import 'package:crdt_sync/crdt_sync.dart';
import 'package:screen_locker_pc/src/decision/source_health.dart';
import 'package:screen_locker_pc/src/manual/manual_draft.dart';
import 'package:screen_locker_pc/src/manual/manual_schedule.dart';
import 'package:screen_locker_pc/src/sync/firebase_access.dart';
import 'package:screen_locker_pc/src/sync/synced_workouts.dart';
import 'package:screen_locker_pc/src/sync/workout_push.dart';
import 'package:test/test.dart';

import 'fake_store.dart';
import 'twin_homes.dart';

const _recover = '''
from screen_locker._credential_recovery import recover_session
asked = []
def mint(token):
    asked.append(token)
    if token.startswith('old'):
        raise RuntimeError('refused')
result = recover_session(config_root=_home / '.config',
    app_name='screen_locker', mint=mint)
out([asked, result.recovered])
''';

const _plan = '''
from screen_locker._manual_schedule import schedule_future_workout
from screen_locker._manual_sync_draft import reconstruct_draft
draft = reconstruct_draft(json.loads((_home / 'draft.json').read_text()))
said = []
for day in json.loads((_home / 'days.json').read_text()):
    result = schedule_future_workout(LOG, draft, day)
    said.append([result.scheduled, result.record_id])
''';

const _thought = 'I swam for a long time, and then a little more of it.';

const _draft = <String, Object?>{
  'kind': 'manual_workout',
  'sport': 'other',
  'start_time': '17:00',
  'end_time': '19:00',
  'location_name': 'Pool',
  'transport_method': 'bike',
  'cost': '20',
  'rpe': 6,
  'activity_type': 'swimming',
  'activity_details': _thought,
  'went_well': _thought,
  'to_improve': _thought,
  'overall_feeling': _thought,
};

void main() {
  test('the logins of the other programs are asked in turn', () async {
    for (final tokens in <Map<String, Object?>>[
      {},
      {'a': '{broken', 'b': '{"refresh_token": ""}', 'c': '{}'},
      {
        'zeta': '{"refresh_token": "never asked"}',
        'Beta': '{"refresh_token": "old one"}',
        'screen_locker': '{"refresh_token": "its own"}',
        'mail': '{"refresh_token": "new"}',
        'broken': '{',
      },
      {'a': '{"refresh_token": "old"}', 'b': '{"refresh_token": "older"}'},
    ]) {
      final homes = TwinHomes();
      for (final MapEntry(key: app, :value) in tokens.entries) {
        homes.seed('.config/$app/firebase_auth.json', value);
      }
      final asked = <String>[];
      final problem = await FirebaseAccess(
        homes.ours,
        DegradedSources(),
        open: () => throw RemoteSyncError('not asked'),
        mint: (token) async {
          asked.add(token);
          if (token.startsWith('old')) throw RemoteSyncError('refused');
        },
      ).recover();
      expect([asked, problem == null], homes.python(_recover));
    }
  });

  for (final mood in StoreMood.values) {
    test('the same plans over a store that is ${mood.name}', () async {
      final homes = TwinHomes()..seed('draft.json', _draft);
      const days = [
        ...['2026-12-31', '2027-01-01', '2027-01-03', '2027-01-03'],
        ...['2027-01-09', '2027-02-30', '2027-01-05', '2027-01-06', 'never'],
        ...['2027-01-07', ' 2027-01-08 '],
      ];
      homes.seed('days.json', days);
      final store = TwinStore(homes)..ours.mood = mood;
      Future<void> noPause(Duration _) async {}
      final said = <Object?>[];
      for (final day in days) {
        final access = store.access();
        final (:isPlanned, :id, reason: _) = await ManualSchedule(
          SyncedWorkouts(access, pause: noPause),
          WorkoutPush(access, pause: noPause),
        ).plan(ManualDraft.fromPayload(_draft), day);
        said.add([isPlanned, if (isPlanned) id]);
      }
      final ours = store.oursAfter(said)! as List;
      final theirs =
          store.python('''
$_plan
said = [s if s[0] else [False] for s in said]
''')!
              as List;
      expect(ours, theirs);
      expect(said.where((plan) => (plan! as List).first == true), hasLength(3));
      homes.expectSame('code/manual_pending.json');
    });
  }
}
