/// Offers the [StatusTools] to Claude over the standard input and output.
library;

import 'dart:convert';

import 'package:dart_mcp/server.dart';
import 'package:screen_locker_pc/src/mcp/status_tools.dart';

// So a client runs them without a question. A tool that writes must not get
// this.
final _readOnly = ToolAnnotations(
  readOnlyHint: true,
  idempotentHint: true,
  openWorldHint: false,
);

const _statusHelp = '''
Return the full read-only status snapshot.

Today's and this week's workouts, the projected shutdown time, the steps of the lock decision, and the budget of manual workouts. Reads files only (no phone, sudo or network) and never changes anything.''';

const _summaryHelp = '''
Return the one-line summary of the status bar plus the compliance state.

compliance_state is "ok", "warn" or "lock".''';

const _explainHelp = '''
Return why the screen is or is not being locked right now.

Which skip condition applied, all steps in order, and whether an automatic upgrade is pending. The heat check is reported as not evaluated, so that no weather request is made.''';

const _flagsHelp = '''
Return the single yes/no facts behind the lock decision for today.

Each one is false when its file is missing or unreadable. is_scheduled_skip_today is the free-day pool that all lock apps share: true means that diet-guard, wake-alarm, leetcode-guard and home-guard stand down today too. is_sick_day_today says whether a sick day switches the workout lock off; a sick day that keeps the workout lock reads false.''';

/// The server; it ends when the input does.
base class StatusMcpServer extends MCPServer with ToolsSupport {
  /// Serves [tools] on [channel].
  new(super.channel, StatusTools tools)
    : super.fromStreamChannel(
        implementation: Implementation(name: 'screen-locker', version: '1.0.0'),
      ) {
    final none = ObjectSchema();
    void read(
      String name,
      String title,
      String help,
      Future<Map<String, Object?>> Function() ask,
    ) => registerTool(
      Tool(
        name: name,
        title: title,
        description: help,
        inputSchema: none,
        annotations: _readOnly,
      ),
      (_) async => _result(await ask()),
    );
    read('get_status', 'Workout gate status', _statusHelp, tools.status);
    read('get_summary', 'One-line status summary', _summaryHelp, tools.line);
    read(
      'explain_lock',
      'Why the screen is locked',
      _explainHelp,
      tools.explain,
    );
    read('get_flags', 'Lock-decision predicates', _flagsHelp, tools.flags);
  }

  static CallToolResult _result(Map<String, Object?> answer) => CallToolResult(
    content: [
      TextContent(text: const JsonEncoder.withIndent('  ').convert(answer)),
    ],
    structuredContent: answer,
  );
}
