import 'package:flutter/material.dart';
import '../core/format.dart';
import '../core/widgets.dart';
import '../core/theme.dart';
import '../data/models.dart';

class AlertTile extends StatelessWidget {
  const AlertTile(this.a, {super.key, this.showName = false, this.onTap});
  final AlertItem a;
  final bool showName;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final st = sevStyle(a.severity);
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      onTap: onTap,
      child: Row(children: [
        Container(
            width: 42, height: 42,
            decoration: BoxDecoration(color: st.color.withOpacity(.12), borderRadius: BorderRadius.circular(12)),
            child: Icon(st.icon, color: st.color)),
        const SizedBox(width: 12),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (showName) Text(a.patientName, style: const TextStyle(fontWeight: FontWeight.w800)),
          Text('${alertTypeLabel(a.type)}${a.bpm != null ? ' – ${a.bpm} BPM' : ''}',
              style: TextStyle(fontWeight: showName ? FontWeight.w500 : FontWeight.w800, fontSize: showName ? 12.5 : 14)),
          Text('${fmtAgo(a.at)}${a.durationS > 0 ? ' • ${a.durationS} s' : ''} • ${a.source.label}',
              style: const TextStyle(fontSize: 12, color: C.muted)),
          if (a.deliveryLabel != null)
            Text(a.deliveryLabel!, style: const TextStyle(fontSize: 12)),
        ])),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          SevPill(a.severity),
          const SizedBox(height: 4),
          if (a.deliveryLabel == null || a.status != AlertStatus.sent) StatusPill(a.status),
        ]),
        if (onTap != null) const Icon(Icons.chevron_right_rounded, color: C.muted),
      ]),
    );
  }
}
