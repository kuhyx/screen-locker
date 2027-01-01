/// The page: what is true now, whether the locker works, and why.
library;

import 'package:design_system/design_system.dart';
import 'package:kuhy_credit/kuhy_credit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_locker_web/src/answers.dart';
import 'package:screen_locker_web/src/fact_row.dart';
import 'package:screen_locker_web/src/health_card.dart';
import 'package:screen_locker_web/src/now_card.dart';
import 'package:screen_locker_web/src/poller.dart';
import 'package:screen_locker_web/src/status_api.dart';
import 'package:screen_locker_web/src/why_card.dart';

/// Shows what [api] tells, and keeps it fresh while somebody looks.
class StatusPage extends StatefulWidget {
  /// Creates the page.
  const new({required this.api, super.key});

  /// Who is asked.
  final StatusApi api;

  @override
  State<StatusPage> createState() => _StatusPageState();
}

class _StatusPageState extends State<StatusPage> {
  late final Poller<StatusAnswer> _now = Poller(widget.api.status);
  late final Poller<HealthAnswer> _health = Poller(widget.api.health);
  late final Poller<DecisionsAnswer> _why = Poller(widget.api.decisions);
  late final List<Poller<Object>> _all = [_now, _health, _why];
  late final AppLifecycleListener _sight;

  @override
  void initState() {
    super.initState();
    // The first load also happens in a hidden tab, as a robot has only those.
    _start();
    _sight = AppLifecycleListener(onShow: _start, onHide: _stop);
  }

  void _start() {
    for (final poller in _all) {
      poller.start();
    }
  }

  void _stop() {
    for (final poller in _all) {
      poller.stop();
    }
  }

  @override
  void dispose() {
    _sight.dispose();
    for (final poller in _all) {
      poller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppPage(
    name: 'Status',
    body: ListenableBuilder(
      listenable: Listenable.merge(_all),
      builder: (context, _) => SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _cards(context),
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _cards(BuildContext context) {
    final errors = {for (final poller in _all) ?poller.error};
    return [
      if (errors.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.md),
          child: AppCard(
            child: Column(
              children: [
                for (final error in errors)
                  Mark(
                    Icons.error_outline,
                    error,
                    color: context.statusColors.danger,
                  ),
              ],
            ),
          ),
        ),
      if (_now.data == null && errors.isEmpty) const Muted('Loading…'),
      if (_now.data case final now?) NowCard(now),
      if (_health.data case final health?) HealthCard(health),
      if (_why.data case final why?) WhyCard(why),
      const Align(alignment: Alignment.centerLeft, child: KuhyCredit()),
    ];
  }
}
