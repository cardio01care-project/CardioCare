import 'package:intl/intl.dart';

String fmtTime(DateTime d) => DateFormat('HH:mm').format(d);
String fmtTimeS(DateTime d) => DateFormat('HH:mm:ss').format(d);
String fmtLong(DateTime d) => DateFormat('d MMM yyyy', 'fr_FR').format(d);

String fmtAgo(DateTime d) {
  final n = DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return "Aujourd'hui ${fmtTime(d)}";
  if (diff == 1) return 'Hier ${fmtTime(d)}';
  return DateFormat('dd/MM HH:mm').format(d);
}

String fmtDuration(int s) {
  if (s < 60) return '$s secondes';
  final m = s ~/ 60, r = s % 60;
  return r == 0 ? '$m min' : '$m min $r s';
}
