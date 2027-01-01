/// The modes of `screen_locker`, and which arguments each takes.
///
/// The first argument names the mode. The names with dashes are those of
/// Python, as other apps call them.
library;

import 'package:python_compat/arguments.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/cli/backfill_command.dart';
import 'package:screen_locker_pc/src/cli/manual_command.dart';
import 'package:screen_locker_pc/src/cli/rest_command.dart';
import 'package:screen_locker_pc/src/manual/manual_draft.dart';

/// Runs one mode with what it was given; returns the exit code.
typedef RunMode = Future<int> Function(Map<String, Object> values);

/// Runs a mode that reads its arguments itself.
typedef RunWithWords = Future<int> Function(List<String> words);

/// A mode: what it is for, and what it takes.
typedef Mode = ({String use, Arguments takes});

const _nothing = Arguments();

/// Every mode, in the order of the help.
const Map<String, Mode> modes = {
  '--production': (use: 'the real lock', takes: _nothing),
  '--demo': (use: 'a lock that closes again', takes: _nothing),
  '--status': (use: 'the workouts of this week', takes: _nothing),
  '--summary': (use: 'the status in one line', takes: _nothing),
  '--state': (use: 'the status in one word', takes: _nothing),
  '--sync-only': (use: 'take the workouts of the phone', takes: _nothing),
  '--apply-bonuses': (use: 'pay what the gates earned', takes: _nothing),
  '--log-manual-workout': (
    use: 'write a workout down by hand',
    takes: manualArguments,
  ),
  '--declare-rest-day': (use: 'plan a rest day', takes: restArguments),
  '--backfill-workout-ledger': (
    use: 'sign the credits that the ledger lacks',
    takes: backfillArguments,
  ),
  'web': (use: 'the server of the status page', takes: _nothing),
  'mcp': (use: 'the tools for Claude', takes: _nothing),
  'watch-runs': (use: 'sync when a run arrives', takes: _nothing),
  'post-sync': (
    use: 'check that the lock is on and that runs can arrive',
    takes: Arguments(options: {'--quiet': Option.flag()}),
  ),
  'path-unit': (use: 'print the unit that watches the gates', takes: _nothing),
};

/// The mode that reads its own arguments: the server for the phone.
const pokeMode = 'poke';

/// Starts the mode that the arguments name.
class CommandLine {
  /// Prints answers with [emit] and mistakes with [warn].
  const new({
    required this.run,
    required this.poke,
    required this.emit,
    required this.warn,
  });

  /// What each of [modes] does.
  final Map<String, RunMode> run;

  /// What [pokeMode] does.
  final RunWithWords poke;

  /// Prints one line.
  final void Function(String line) emit;

  /// Prints one line to stderr.
  final void Function(String line) warn;

  /// Runs it; wrong arguments give 2, and so does no argument at all.
  Future<int> start(List<String> arguments) async {
    if (arguments.isEmpty) return _refuse('which mode?\n$usage');
    final [name, ...words] = arguments;
    if (name == '-h' || name == '--help') {
      emit(usage);
      return 0;
    }
    if (name == pokeMode) return await poke(words);
    final mode = modes[name];
    if (mode == null) return _refuse('unknown argument(s): $name\n$usage');
    if (words.contains('-h') || words.contains('--help')) {
      emit(_usageOf(name, mode));
      return 0;
    }
    try {
      return await run[name]!(_read(mode.takes, words));
    } on UsageError catch (error) {
      warn('error: ${error.message}');
      return 2;
    }
  }

  int _refuse(String why) {
    warn('error: $why');
    return 2;
  }

  static Map<String, Object> _read(Arguments takes, List<String> words) {
    final read = takes.read(words);
    if (read.unknown.isNotEmpty) {
      throw UsageError('unknown argument(s): ${read.unknown.join(' ')}');
    }
    final sport = read.values['--sport'];
    if (sport != null && !sports.contains(sport)) {
      final names = [...sports]..sort(compareByCodePoint);
      throw UsageError(
        'argument --sport: invalid choice: ${pythonReprOf('$sport')} '
        '(choose from ${names.map(pythonReprOf).join(', ')})',
      );
    }
    return read.values;
  }

  /// The help.
  static String get usage => [
    'usage: screen_locker MODE ...',
    for (final MapEntry(key: name, value: mode) in modes.entries)
      '  ${name.padRight(27)}${mode.use}',
    '  ${pokeMode.padRight(27)}the server that the phone tells of a workout',
  ].join('\n');

  static String _usageOf(String name, Mode mode) => [
    'usage: screen_locker $name',
    for (final place in mode.takes.places) '[${place.name}]',
    for (final MapEntry(key: option, value: kind) in mode.takes.options.entries)
      if (kind.required)
        '$option ...'
      else
        '[$option${kind.values == 0 ? '' : ' ...'}]',
  ].join(' ');
}
