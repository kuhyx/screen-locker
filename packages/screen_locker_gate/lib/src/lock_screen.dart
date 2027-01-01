/// The lock on one monitor: what it shows now, and the sick day over it.
library;

import 'dart:math';

import 'package:design_system/design_system.dart';
import 'package:gatelock_window/gatelock_window.dart';
import 'package:kuhy_credit/kuhy_credit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_locker_gate/src/bits.dart';
import 'package:screen_locker_gate/src/form_view.dart';
import 'package:screen_locker_gate/src/glyphs.dart';
import 'package:screen_locker_gate/src/lock_flow.dart';
import 'package:screen_locker_gate/src/lock_view.dart';
import 'package:screen_locker_pc/gate_window.dart';
import 'package:sickdays_picker/sickdays_picker.dart';

/// All that one monitor shows.
class LockScreen extends StatelessWidget {
  /// Draws [flow] on the monitor [at].
  const new({
    required this.flow,
    required this.window,
    required this.at,
    required this.writer,
    required this.canClose,
    super.key,
  });

  /// What all monitors share.
  final LockFlow flow;

  /// The lock.
  final GateWindow window;

  /// The monitor.
  final GateSurface at;

  /// Writes the sick days.
  final SickDayWriter writer;

  /// Whether a button closes it without a workout.
  final bool canClose;

  GateTheme get _theme => at.theme;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([flow, window]),
    builder: (context, _) => Padding(
      padding: EdgeInsets.all(_theme.sm),
      child: Stack(
        children: [
          // The keys must not reach what the sick day covers, and Offstage
          // hides it from a screen reader too.
          Positioned.fill(
            child: Offstage(
              offstage: flow.layer != SickLayer.none,
              child: ExcludeFocus(
                excluding: flow.layer != SickLayer.none,
                child: GateScroll(
                  key: ValueKey(flow.view.runtimeType),
                  name: '${at.monitor.name} ${flow.view.runtimeType}',
                  center: true,
                  child: _shown(context, flow.view),
                ),
              ),
            ),
          ),
          if (flow.layer != SickLayer.none)
            Positioned.fill(child: _layer(context)),
          const Positioned(right: 0, bottom: 0, child: KuhyCredit()),
          // A failure never ends the lock, so it has to show.
          if (window.failed)
            Positioned(
              left: 0,
              top: 0,
              child: Text(
                Sign.warn,
                style: _theme.title(
                  Theme.of(context).colorScheme.error,
                  bold: true,
                ),
              ),
            ),
          if (canClose)
            Positioned(
              right: 0,
              top: 0,
              child: GateButton(Sign.close, window.close, theme: _theme),
            ),
        ],
      ),
    ),
  );

  Widget _column(List<Widget> children) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: _theme.md,
    children: children,
  );

  /// The sign that a screen starts with, [scale] times the usual size.
  Widget _head(String sign, Color color, {double scale = 1}) {
    final style = _theme.display(color, bold: true);
    return Text(sign, style: style.copyWith(fontSize: style.fontSize! * scale));
  }

  /// The keys start at a button that [hasKeys]. None does where the first one
  /// is a sick day: a blind Enter must not make one.
  Widget _button(
    String sign,
    VoidCallback onPressed, {
    bool isMain = false,
    bool hasKeys = false,
  }) => GateButton(
    sign,
    onPressed,
    theme: _theme,
    isMain: isMain,
    autofocus: at.first && hasKeys,
  );

  /// A sick day with one click, and the choice of what stays locked on it.
  List<Widget> get _sick => [
    _button(Sign.sick, flow.markSick),
    _button('${Sign.sick}▾', () => flow.layOver(SickLayer.choice)),
  ];

  Widget _shown(BuildContext context, LockView view) => switch (view) {
    WaitView(:final sign, :final isGood) => _column([
      _head(
        sign,
        isGood ? context.statusColors.success : context.statusColors.warning,
      ),
      Text(Sign.wait, style: _theme.display(mutedOf(context))),
    ]),
    RetryView() => _retry(context, view),
    PenaltyView(:final left) => _column([
      _head('${Sign.phone}${Sign.fail}', context.statusColors.warning),
      _head('$left', textOf(context), scale: 2.5),
      line(_theme, _sick),
    ]),
    FormView(:final form, :final budget) => ManualFormView(
      form: form,
      budget: budget,
      at: at,
      onSubmit: () => flow.submit(form),
      onBack: flow.check,
    ),
    PlannedView(:final day) => _column([
      _head(
        '${Sign.clock} ${Sign.ok}',
        context.statusColors.success,
        scale: 1.3,
      ),
      Text(day, style: _theme.subtitle(context.statusColors.success)),
      _button(Sign.back, flow.check, hasKeys: true),
    ]),
    OpenView(:final rewards, :final streak) => _column([
      _head(
        '${Sign.open} ${Sign.ok}',
        context.statusColors.success,
        scale: 1.5,
      ),
      for (final reward in rewards)
        Text(reward, style: _theme.title(context.statusColors.warning)),
      if (streak > 0)
        Text(
          '${Sign.streak * min(streak, 10)} $streak',
          style: _theme.label(mutedOf(context)),
        ),
    ]),
    OfferView(:final count) => _column([
      _head(Sign.optional, context.statusColors.warning),
      Text(
        dots(count, weeklyWorkoutMinimum),
        style: _theme.title(mutedOf(context)),
      ),
      line(_theme, [
        _button(Sign.skip, flow.skip),
        _button(
          '${Sign.go} ${Sign.lift}',
          flow.check,
          isMain: true,
          hasKeys: true,
        ),
        ..._sick,
      ]),
    ]),
    SickRefusedView() => _column([
      _head('${Sign.sick} ${Sign.fail}', Theme.of(context).colorScheme.error),
      _button(Sign.back, flow.start, hasKeys: true),
    ]),
  };

  Widget _retry(BuildContext context, RetryView view) => _column([
    _head('${Sign.lift} ${Sign.fail}', Theme.of(context).colorScheme.error),
    if (view.status case final status?)
      Text(signOf(status), style: _theme.display(context.statusColors.warning)),
    if (view.doubts > 0)
      Text(
        [for (var i = 0; i < view.doubts; i++) '${Sign.sync}${Sign.fail}']
            .join(' '),
        style: _theme.title(context.statusColors.warning),
      ),
    if (view.budget case final budget?)
      Text(budget, style: _theme.body(mutedOf(context))),
    line(_theme, [
      _button(Sign.retry, flow.check, isMain: true, hasKeys: true),
      ..._sick,
      if (flow.isRelaxed)
        _button(Sign.skip, flow.skip)
      else if (view.canWrite)
        _button(Sign.form, flow.write)
      else
        Text(
          '${Sign.form} ${Sign.close}',
          style: _theme.body(Theme.of(context).colorScheme.error),
        ),
    ]),
  ]);

  Widget _layer(BuildContext context) => FocusScope(
    autofocus: at.first,
    child: ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: Center(
        child: flow.layer == SickLayer.choice
            ? SingleChildScrollView(
                child: KeepPanel(
                  day: writer.days.pool.today,
                  writer: writer,
                  onSaved: _saved,
                  onCancel: () => flow.layOver(SickLayer.none),
                ),
              )
            : _column([
                _head(
                  '${Sign.sick} ${Sign.lift} ${Sign.locked}',
                  context.statusColors.warning,
                ),
                _button(
                  Sign.back,
                  () => flow.layOver(SickLayer.none),
                  hasKeys: true,
                ),
              ]),
      ),
    ),
  );

  Future<void> _saved(SickDay? entry) => flow.savedSick(
    isSick: entry?.isSick ?? false,
    kept: entry == null || entry.keep.isEmpty
        ? 'nothing'
        : (entry.keep.toList()..sort()).join(', '),
  );
}
