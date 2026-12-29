import 'dart:async';
import 'dart:math';
import 'package:fl_chart/fl_chart.dart';
import 'dart:typed_data';
import '../data/profile_photo.dart';
import 'package:flutter/material.dart';
import '../data/models.dart';
import 'theme.dart';

class Bg extends StatelessWidget {
  const Bg({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
        color: Theme.of(context).brightness == Brightness.dark
            ? Theme.of(context).colorScheme.surface
            : null,
        decoration: Theme.of(context).brightness == Brightness.dark
            ? null
            : const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                colors: [Color(0xFFEAEDFF), Color(0xFFFBF3FF), Color(0xFFEFF5FF)])),
        child: child);
}

class GScaffold extends StatelessWidget {
  const GScaffold({super.key, this.title, this.subtitle, required this.body, this.actions, this.bottom, this.fab});
  final String? title, subtitle;
  final Widget body;
  final List<Widget>? actions;
  final Widget? bottom, fab;
  @override
  Widget build(BuildContext context) => Bg(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: title == null
              ? null
              : AppBar(
                  title: subtitle == null
                      ? Text(title!)
                      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(title!),
                          Text(subtitle!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: C.muted)),
                        ]),
                  actions: actions),
          body: SafeArea(top: title == null, bottom: bottom == null, child: body),
          bottomNavigationBar: bottom,
          floatingActionButton: fab,
        ),
      );
}

class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.color, this.onTap, this.margin = EdgeInsets.zero, this.border});
  final Widget child;
  final EdgeInsets padding, margin;
  final Color? color, border;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Container(
        margin: margin,
        decoration: BoxDecoration(
            color: color ?? Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(20),
            border: border == null ? null : Border.all(color: border!),
            boxShadow: [BoxShadow(color: const Color(0xFF3D3A7C).withOpacity(.07), blurRadius: 18, offset: const Offset(0, 6))]),
        child: Material(
          color: Colors.transparent,
          child: InkWell(borderRadius: BorderRadius.circular(20), onTap: onTap, child: Padding(padding: padding, child: child)),
        ),
      );
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, required this.color, this.icon, this.filled = false});
  final String text;
  final Color color;
  final IconData? icon;
  final bool filled;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: filled ? color : color.withOpacity(.12), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: filled ? Colors.white : color), const SizedBox(width: 4)],
          Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: filled ? Colors.white : color)),
        ]),
      );
}

class SevStyle {
  final Color color;
  final IconData icon;
  final String label;
  const SevStyle(this.color, this.icon, this.label);
}

SevStyle sevStyle(Severity s) => switch (s) {
      Severity.normal => const SevStyle(C.ok, Icons.check_circle_rounded, 'Normal'),
      Severity.attention => const SevStyle(C.warn, Icons.warning_amber_rounded, 'Attention'),
      Severity.critical => const SevStyle(C.crit, Icons.report_rounded, 'Critique'),
    };

/// Gravité : icône + texte + couleur (jamais la couleur seule).
class SevPill extends StatelessWidget {
  const SevPill(this.s, {super.key, this.filled = false});
  final Severity s;
  final bool filled;
  @override
  Widget build(BuildContext context) {
    final st = sevStyle(s);
    return Pill(st.label, color: st.color, icon: st.icon, filled: filled);
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill(this.s, {super.key});
  final AlertStatus s;
  @override
  Widget build(BuildContext context) {
    final c = switch (s) {
      AlertStatus.sent => C.crit,
      AlertStatus.seen => C.blue,
      AlertStatus.inProgress => C.warn,
      AlertStatus.handled => C.ok,
    };
    return Pill(alertStatusLabel(s), color: c);
  }
}

class Brand extends StatelessWidget {
  const Brand({super.key, this.size = 44, this.showTagline = true});
  final double size;
  final bool showTagline;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: size, height: size,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(size * .3),
              gradient: const LinearGradient(colors: [Color(0xFFFF4D5E), Color(0xFFC81430)], begin: Alignment.topLeft, end: Alignment.bottomRight),
              boxShadow: [BoxShadow(color: C.red.withOpacity(.35), blurRadius: 14, offset: const Offset(0, 6))]),
          child: Icon(Icons.monitor_heart_rounded, color: Colors.white, size: size * .6),
        ),
        const SizedBox(width: 10),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text.rich(TextSpan(children: [
            const TextSpan(text: 'Cardio', style: TextStyle(color: C.ink)),
            TextSpan(text: 'Care', style: TextStyle(color: C.red)),
          ]), style: TextStyle(fontSize: size * .55, fontWeight: FontWeight.w900, height: 1)),
          if (showTagline) Text('Suivi cardiaque intelligent', style: TextStyle(fontSize: size * .27, color: C.muted)),
        ]),
      ]);
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.radius = 20, this.color});
  final String name;
  final double radius;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    final initial = name.replaceAll('Dr. ', '').trim().isEmpty ? '?' : name.replaceAll('Dr. ', '').trim()[0].toUpperCase();
    return CircleAvatar(radius: radius, backgroundColor: c.withOpacity(.15),
        child: Text(initial, style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: radius * .85)));
  }
}

class ProfileAvatar extends StatefulWidget {
  const ProfileAvatar(this.accountId, this.name, {super.key, required this.radius, this.color});
  final String accountId, name;
  final double radius;
  final Color? color;

  @override
  State<ProfileAvatar> createState() => _ProfileAvatarState();
}

class _ProfileAvatarState extends State<ProfileAvatar> {
  late Future<Uint8List?> photo = ProfilePhoto.read(widget.accountId);

  @override
  void didUpdateWidget(ProfileAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.accountId != widget.accountId) photo = ProfilePhoto.read(widget.accountId);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    key: ValueKey(widget.accountId),
    future: photo,
    builder: (_, snapshot) => snapshot.hasData
      ? CircleAvatar(radius: widget.radius, backgroundImage: MemoryImage(snapshot.data!))
      : Avatar(widget.name, radius: widget.radius, color: widget.color),
  );
}

class DisclaimerNote extends StatelessWidget {
  const DisclaimerNote({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: C.blue.withOpacity(.08), borderRadius: BorderRadius.circular(14)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.info_outline_rounded, size: 18, color: C.blue),
          const SizedBox(width: 8),
          Expanded(
              child: Text(
                  compact
                      ? "Projet pédagogique : n'est pas un dispositif médical et ne remplace pas un avis médical."
                      : "Projet pédagogique : cette application n'est pas un dispositif médical, ne pose aucun diagnostic et ne remplace ni avis médical ni service d'urgence. En cas de symptôme grave (douleur thoracique, malaise, essoufflement intense), contactez les secours sans attendre une alerte.",
                  style: const TextStyle(fontSize: 12, height: 1.35, color: C.ink))),
        ]),
      );
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 18, 2, 8),
        child: Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
          if (trailing != null) trailing!,
        ]),
      );
}

class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, required this.color, this.icon});
  final String label, value;
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: Theme.of(context).colorScheme.outlineVariant)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 3)],
            Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
          ]),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        ]),
      );
}

class NumStepper extends StatelessWidget {
  const NumStepper({super.key, required this.value, required this.unit, required this.min, required this.max, required this.onChanged});
  final int value, min, max;
  final String unit;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: Theme.of(context).colorScheme.outlineVariant)),
        child: Row(children: [
          IconButton(onPressed: value > min ? () => onChanged(value - 1) : null, icon: const Icon(Icons.remove_circle_outline)),
          Expanded(
              child: Center(
                  child: Text.rich(TextSpan(children: [
            TextSpan(text: '$value', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            TextSpan(text: '  $unit', style: const TextStyle(fontSize: 13, color: C.muted)),
          ])))),
          IconButton(onPressed: value < max ? () => onChanged(value + 1) : null, icon: const Icon(Icons.add_circle_outline)),
        ]),
      );
}

/// Charge des données et les recharge quand [refreshOn] émet.
class AsyncView<T> extends StatefulWidget {
  const AsyncView({super.key, required this.load, required this.builder, this.refreshOn});
  final Future<T> Function() load;
  final Widget Function(BuildContext, T) builder;
  final Stream<void>? refreshOn;
  @override
  State<AsyncView<T>> createState() => _AsyncViewState<T>();
}

class _AsyncViewState<T> extends State<AsyncView<T>> {
  late Future<T> _f = widget.load();
  StreamSubscription<void>? _s;
  @override
  void initState() {
    super.initState();
    _s = widget.refreshOn?.listen((_) {
      if (mounted) setState(() => _f = widget.load());
    });
  }

  @override
  void dispose() {
    _s?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _f,
        builder: (c, snap) {
          if (snap.hasError) {
            return Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.cloud_off_rounded, size: 40, color: C.muted),
              const SizedBox(height: 8),
              const Text('Chargement impossible'),
              TextButton(onPressed: () => setState(() => _f = widget.load()), child: const Text('Réessayer')),
            ]));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return widget.builder(c, snap.data as T);
        },
      );
}

class BpmChart extends StatelessWidget {
  const BpmChart({super.key, required this.spots, this.low, this.high, this.dark = false, this.height = 180, this.color});
  final List<FlSpot> spots;
  final int? low, high;
  final bool dark;
  final double height;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    if (spots.length < 2) {
      return SizedBox(height: height, child: Center(child: Text('En attente de mesures…', style: TextStyle(color: dark ? Colors.white70 : C.muted))));
    }
    final ys = spots.map((s) => s.y);
    final lo = min(ys.reduce(min), (low ?? 999).toDouble());
    final hi = max(ys.reduce(max), (high ?? 0).toDouble());
    final minY = max(0, ((lo - 10) / 20).floor() * 20).toDouble();
    final maxY = (((hi + 10) / 20).ceil() * 20).toDouble();
    final line = color ?? (dark ? const Color(0xFF4DFFB0) : C.ok);
    final grid = dark ? Colors.white12 : C.line;
    final txt = dark ? Colors.white60 : C.muted;
    return SizedBox(
      height: height,
      child: LineChart(LineChartData(
        minY: minY, maxY: maxY,
        gridData: FlGridData(show: true, drawVerticalLine: false, getDrawingHorizontalLine: (_) => FlLine(color: grid, strokeWidth: 1)),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(), rightTitles: const AxisTitles(), bottomTitles: const AxisTitles(),
          leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 32,
              interval: ((maxY - minY) / 4).clamp(10, 100).toDouble(),
              getTitlesWidget: (v, m) => Text('${v.toInt()}', style: TextStyle(fontSize: 10, color: txt)))),
        ),
        extraLinesData: ExtraLinesData(horizontalLines: [
          if (low != null) HorizontalLine(y: low!.toDouble(), color: C.warn.withOpacity(.7), strokeWidth: 1, dashArray: [6, 4]),
          if (high != null) HorizontalLine(y: high!.toDouble(), color: C.crit.withOpacity(.7), strokeWidth: 1, dashArray: [6, 4]),
        ]),
        lineBarsData: [
          LineChartBarData(spots: spots, isCurved: true, curveSmoothness: .2, color: line, barWidth: 2.5, dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(show: true, gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                  colors: [line.withOpacity(.25), line.withOpacity(0)]))),
        ],
      )),
    );
  }
}

List<FlSpot> toSpots(List<Reading> r, {int max = 200}) {
  if (r.isEmpty) return [];
  final k = (r.length / max).ceil().clamp(1, 1000);
  final out = <FlSpot>[];
  for (var i = 0; i < r.length; i += k) {
    final chunk = r.sublist(i, min(i + k, r.length));
    out.add(FlSpot(out.length.toDouble(), chunk.map((e) => e.bpm).reduce((a, b) => a + b) / chunk.length));
  }
  return out;
}

class BpmGauge extends StatelessWidget {
  const BpmGauge({super.key, required this.bpm, required this.color, this.size = 150});
  final int? bpm;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) {
    final frac = bpm == null ? 0.0 : ((bpm! - 40) / 140).clamp(0.0, 1.0);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: frac),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      builder: (_, f, __) => SizedBox(
        width: size, height: size,
        child: Stack(alignment: Alignment.center, children: [
          CustomPaint(size: Size.square(size), painter: _GaugePainter(f, color)),
          Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.favorite_rounded, color: color, size: size * .14),
            AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: Text(bpm?.toString() ?? '--', key: ValueKey(bpm),
                    style: TextStyle(fontSize: size * .34, fontWeight: FontWeight.w900, color: Colors.white, height: 1.05))),
            Text('BPM', style: TextStyle(fontSize: size * .09, color: Colors.white70, fontWeight: FontWeight.w600)),
          ]),
        ]),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  _GaugePainter(this.frac, this.color);
  final double frac;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(10, 10, size.width - 20, size.height - 20);
    final p = Paint()..style = PaintingStyle.stroke..strokeWidth = 12..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 135 * pi / 180, 270 * pi / 180, false, p..color = Colors.white24);
    canvas.drawArc(r, 135 * pi / 180, 270 * pi / 180 * frac, false, p..color = color);
  }

  @override
  bool shouldRepaint(_GaugePainter o) => o.frac != frac || o.color != color;
}
