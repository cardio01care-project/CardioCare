import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/supabase_api.dart';
import '../../domain/doctor_alerts_controller.dart';

/// IndexedStack tabs and covered routes stay mounted when hidden.
class DoctorAlertsView extends StatefulWidget {
  const DoctorAlertsView({super.key, required this.builder});
  final Widget Function(BuildContext, DoctorAlertSnapshot) builder;

  @override
  State<DoctorAlertsView> createState() => _DoctorAlertsViewState();
}

class _DoctorAlertsViewState extends State<DoctorAlertsView> {
  DoctorAlertsController? _active;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = TickerMode.valuesOf(context).enabled
        ? context.read<DoctorAlertsController>()
        : null;
    if (identical(_active, next)) return;
    _active?.detach();
    _active = next;
    next?.attach();
  }

  @override
  void dispose() {
    _active?.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_active == null) return const SizedBox.shrink();
    final feed = context.watch<DoctorAlertsController>();
    final data = feed.data;
    if (feed.failed) {
      return Center(
          child: TextButton(
        onPressed: feed.refresh,
        child: const Text('Chargement impossible • Réessayer'),
      ));
    }
    if (data == null) return const Center(child: CircularProgressIndicator());
    return widget.builder(context, data);
  }
}
