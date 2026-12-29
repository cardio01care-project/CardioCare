import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/format.dart';
import '../../core/widgets.dart' show sevStyle;
import '../../data/models.dart';

String shortPatientId(Patient p) => p.id.split('-').first.toUpperCase();

Future<Uint8List> reportPdf(String doctor, Patient patient, ({DateTime start, DateTime end}) period,
    List<Reading> readings, List<AlertItem> alerts) async {
  final document = pw.Document();
  pw.Widget heading(String title) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 16, bottom: 6),
        child: pw.Text(title, style: pw.TextStyle(
            color: PdfColors.indigo800, fontSize: 15, fontWeight: pw.FontWeight.bold)),
      );
  pw.Widget table(List<String> headers, List<List<String>> data) =>
      pw.TableHelper.fromTextArray(
        headers: headers,
        data: data,
        headerDecoration: const pw.BoxDecoration(color: PdfColors.indigo800),
        headerStyle: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 10),
        cellStyle: const pw.TextStyle(fontSize: 10),
        cellAlignment: pw.Alignment.centerLeft,
        oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
        border: null,
      );

  final stats = <List<String>>[];
  for (final source in Provenance.values) {
    final values = readings.where((r) => r.source == source).map((r) => r.bpm).toList();
    if (values.isEmpty) continue;
    stats.add([
      switch (source) {
        Provenance.real => 'Réelles',
        Provenance.simulated => 'Simulées',
        Provenance.unknown => 'Non vérifiées',
      },
      '${values.length}',
      '${values.reduce((a, b) => a < b ? a : b)}',
      '${values.reduce((a, b) => a > b ? a : b)}',
      (values.reduce((a, b) => a + b) / values.length).toStringAsFixed(1),
    ]);
  }
  document.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    footer: (context) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 12),
      child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text('Projet pédagogique, non dispositif médical', style: const pw.TextStyle(fontSize: 10)),
        pw.Text('${context.pageNumber} / ${context.pagesCount}'),
      ]),
    ),
    build: (_) => [
      pw.Text('CardioCare  |  Rapport du patient',
          style: pw.TextStyle(fontSize: 21, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 10),
      pw.Text('Médecin : $doctor'),
      pw.Text('Du ${fmtLong(period.start)} au ${fmtLong(period.end)}'),
      heading('${patient.name}  |  ID ${shortPatientId(patient)}'),
      pw.Text('Âge : ${patient.age == null ? "Non renseigné" : "${patient.age} ans"}     Sexe : ${patient.sex}'),
      pw.Text('Maladies connues : ${patient.conditions.isEmpty ? "Non renseignées" : patient.conditions.join(", ")}'),
      heading('Mesures cardiaques (BPM)  |  ${readings.length}'),
      if (readings is PartialHistory)
        pw.Text('Historique partiel du ${fmtLong(readings.from)} à ${fmtTime(readings.from)} au ${fmtLong(readings.to)} à ${fmtTime(readings.to)}'),
      if (stats.isEmpty)
        pw.Text('Aucune mesure sur cette période')
      else
        table(['Mesures', 'Nombre', 'Min', 'Max', 'Moyenne'], stats),
      heading('Alertes  |  ${alerts.length}'),
      if (alerts.isEmpty)
        pw.Text('Aucune alerte sur cette période')
      else
        table(['Date', 'Type', 'Gravité', 'Statut', 'Note'], [
          for (final a in alerts)
            [
              '${fmtLong(a.at)}\n${fmtTime(a.at)}',
              alertTypeLabel(a.type),
              sevStyle(a.severity).label,
              alertStatusLabel(a.status),
              a.note ?? '',
            ],
        ]),
    ],
  ));
  return document.save();
}
