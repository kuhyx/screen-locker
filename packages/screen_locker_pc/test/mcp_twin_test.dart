import 'dart:async';
import 'dart:convert';

import 'package:screen_locker_pc/src/decision/lock_facts.dart';
import 'package:screen_locker_pc/src/mcp/status_mcp_server.dart';
import 'package:screen_locker_pc/src/mcp/status_tools.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

const _flags = '''
from screen_locker import _mcp as mcp
mcp._LOG_FILE = LOG
out(mcp.get_flags())
''';

const _tools = '''
import asyncio
from screen_locker import _mcp as mcp
tools = asyncio.run(mcp.mcp.list_tools())
out([[t.name, t.title, t.annotations.read_only_hint] for t in tools])
''';

const Map<String, Object?> _payload = {
  'summary_line': 'GYM 2/4',
  'compliance_state': 'warn',
  'snapshot': {
    'week': 2,
    'lock_explanation': {'stage': 'hold'},
  },
};

void main() {
  test('the same flags', () async {
    final seen = <String>{};
    for (var round = 0; round < 12; round++) {
      final homes = TwinHomes();
      final today = homes.ours.today();
      final entry = {
        'timestamp': '${today}T10:00:00+00:00',
        'workout_data': {'type': 'phone_verified'},
      };
      if (round.isOdd) {
        homes.seed('code/log.json', {
          '$today': [
            {...entry, 'hmac': homes.ours.integrity.sign(entry)},
          ],
        });
      }
      if (round & 2 != 0) {
        homes.seedSigned('code/early_bird_pending.json', {'date': '$today'});
      }
      final mark = switch (round ~/ 4) {
        1 => 'sickdays.add_sick_day(sickdays.today(), keep=())',
        2 => 'freedays.mark(freedays.today())',
        _ => 'None',
      };
      for (final run in [homes.python, homes.pythonOnOurs]) {
        run('import sickdays, freedays; $mark');
      }
      final flags = await StatusTools(
        DecisionInputs(homes.ours),
        payload: () => _payload,
      ).flags();
      expect(flags, homes.python(_flags), reason: '$round');
      seen.addAll([
        for (final MapEntry(:key, :value) in flags.entries) '$key $value',
      ]);
    }
    for (final name in [
      'has_logged_today',
      'is_early_bird_pending',
      'is_scheduled_skip_today',
      'is_sick_day_today',
    ]) {
      expect(seen, containsAll(['$name true', '$name false']));
    }
  });

  test('the server lists and runs the tools of Python', () async {
    final homes = TwinHomes();
    final pipe = StreamChannelController<String>();
    var payload = _payload;
    final server = StatusMcpServer(
      pipe.foreign,
      StatusTools(DecisionInputs(homes.ours), payload: () => payload),
    );
    final answers = StreamIterator(pipe.local.stream);
    var id = 0;
    Future<Map<String, Object?>> ask(String method, Object params) async {
      pipe.local.sink.add(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': ++id,
          'method': method,
          'params': params,
        }),
      );
      expect(await answers.moveNext(), isTrue);
      return jsonDecode(answers.current) as Map<String, Object?>;
    }

    Future<Object?> call(String name) async {
      final answer = await ask('tools/call', {'name': name});
      return (answer['result']! as Map)['structuredContent'];
    }

    await ask('initialize', {
      'protocolVersion': '2025-06-18',
      'capabilities': <String, Object?>{},
      'clientInfo': {'name': 'test', 'version': '1'},
    });
    pipe.local.sink.add(
      jsonEncode({'jsonrpc': '2.0', 'method': 'notifications/initialized'}),
    );
    final listed = await ask('tools/list', <String, Object?>{});
    expect([
      for (final tool in (listed['result']! as Map)['tools'] as List)
        if (tool case {
          'name': final name,
          'title': final title,
          'annotations': {'readOnlyHint': final hint},
        })
          [name, title, hint],
    ], unorderedEquals(homes.python(_tools)! as List));
    expect(await call('get_status'), _payload['snapshot']);
    expect(await call('get_summary'), {
      'summary_line': 'GYM 2/4',
      'compliance_state': 'warn',
    });
    expect(await call('explain_lock'), {'stage': 'hold'});
    expect(await call('get_flags'), containsPair('has_logged_today', false));
    payload = const {};
    expect(
      jsonEncode(await ask('tools/call', {'name': 'get_status'})),
      contains('the status has no snapshot'),
    );
    await pipe.local.sink.close();
    await server.done;
  });
}
