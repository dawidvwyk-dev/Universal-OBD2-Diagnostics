/// PDF layout for diagnostic reports and scan comparisons.
library;

import 'dart:typed_data';

import 'package:obd_decoders/obd_decoders.dart';
import 'package:obd_health/obd_health.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'report.dart';

const _accent = PdfColor.fromInt(0xFF1E88E5);
const _muted = PdfColor.fromInt(0xFF5F6B7A);
const _simulated = PdfColor.fromInt(0xFF8E24AA);
const _line = PdfColor.fromInt(0xFFD5DAE1);

PdfColor _severityColor(Severity? s) => switch (s) {
      Severity.critical => const PdfColor.fromInt(0xFFC62828),
      Severity.high => const PdfColor.fromInt(0xFFE65100),
      Severity.medium => const PdfColor.fromInt(0xFFF9A825),
      Severity.low => _accent,
      Severity.informational => _muted,
      null => const PdfColor.fromInt(0xFF2E7D32),
    };

/// The built-in PDF fonts cover Latin-1 only. Other characters are
/// replaced so the PDF never shows broken glyphs.
String _t(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    b.write(switch (r) {
      0x2013 || 0x2014 => '-',
      0x2018 || 0x2019 => "'",
      0x201C || 0x201D => '"',
      0x2192 => '->',
      0x2264 => '<=',
      0x2265 => '>=',
      0x03A9 => 'Ohm',
      _ when r < 0x20 && r != 0x0A => ' ',
      _ when r > 0xFF => '?',
      _ => String.fromCharCode(r),
    });
  }
  return b.toString();
}

String _time(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

String _value(PidValue v) {
  if (v.text != null) return v.text!;
  final x = v.value;
  if (x == null) return 'not available';
  final n = x == x.roundToDouble() ? x.toStringAsFixed(0) : x.toStringAsFixed(2);
  return '$n ${v.unit.symbol}'.trim();
}

pw.Widget _p(String s, {pw.TextStyle? style}) => pw.Text(_t(s), style: style);

pw.Widget _section(String title) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 14, bottom: 6),
      padding: const pw.EdgeInsets.only(bottom: 3),
      decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _accent, width: 1.2))),
      child: pw.Text(_t(title), style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: _accent)),
    );

pw.Widget _pill(String text, PdfColor c) => pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: pw.BoxDecoration(border: pw.Border.all(color: c), borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8))),
      child: pw.Text(_t(text), style: pw.TextStyle(fontSize: 8, color: c, fontWeight: pw.FontWeight.bold)),
    );

pw.Widget _table(List<String> headers, List<List<String>> rows, {Map<int, pw.TableColumnWidth>? widths}) =>
    pw.TableHelper.fromTextArray(
      headers: [for (final h in headers) _t(h)],
      data: [
        for (final r in rows) [for (final c in r) _t(c)]
      ],
      headerStyle: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
      cellStyle: const pw.TextStyle(fontSize: 8.5),
      headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFEEF2F7)),
      headerAlignment: pw.Alignment.centerLeft,
      border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: 0.5), bottom: pw.BorderSide(color: _line)),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      columnWidths: widths,
    );

pw.Widget _kv(List<(String, String)> rows) => pw.Table(
      columnWidths: const {0: pw.FixedColumnWidth(150), 1: pw.FlexColumnWidth()},
      children: [
        for (final (k, v) in rows)
          pw.TableRow(children: [
            pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 2), child: _p(k, style: const pw.TextStyle(color: _muted, fontSize: 9.5))),
            pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 2), child: _p(v, style: const pw.TextStyle(fontSize: 9.5))),
          ]),
      ],
    );

pw.Widget _simBanner() => pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(6),
      color: const PdfColor.fromInt(0xFFF3E5F5),
      child: pw.Text('SIMULATED DATA: produced by the built-in test simulator, not read from a real vehicle.',
          style: pw.TextStyle(color: _simulated, fontWeight: pw.FontWeight.bold, fontSize: 9.5)),
    );

pw.Widget _header(pw.Context ctx, String title, bool simulated) => pw.Column(children: [
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text(appName, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: _accent, fontSize: 11)),
        pw.Text(_t(title), style: const pw.TextStyle(color: _muted, fontSize: 9)),
      ]),
      pw.SizedBox(height: 4),
      if (simulated) _simBanner(),
      pw.SizedBox(height: 6),
    ]);

pw.Widget _footer(pw.Context ctx, DateTime generated) => pw.Column(children: [
      pw.Divider(color: _line),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Expanded(
          child: pw.Text(
            'Generated ${_time(generated)}. Read-only diagnostic data. Health findings are suggestions, not a confirmed diagnosis.',
            style: const pw.TextStyle(color: _muted, fontSize: 7.5),
          ),
        ),
        pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: const pw.TextStyle(color: _muted, fontSize: 7.5)),
      ]),
    ]);

List<pw.Widget> _findings(List<Finding> findings) => [
      for (final f in findings)
        pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 8),
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(
            border: pw.Border(left: pw.BorderSide(color: _severityColor(f.severity), width: 3)),
            color: const PdfColor.fromInt(0xFFF8F9FB),
          ),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Row(children: [
              pw.Expanded(child: _p(f.title, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
              _pill(f.severity.label, _severityColor(f.severity)),
            ]),
            pw.SizedBox(height: 3),
            _p(f.explanation, style: const pw.TextStyle(fontSize: 9)),
            if (f.evidence.isNotEmpty) ...[
              pw.SizedBox(height: 4),
              pw.Text('Based on', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
              _kv([for (final e in f.evidence) (e.label, e.value)]),
            ],
            pw.SizedBox(height: 3),
            _p(f.advice, style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
          ]),
        ),
    ];

/// Renders the full report.
Future<Uint8List> buildReportPdf(DiagnosticReport r) async {
  final doc = pw.Document(title: 'Diagnostic report', author: appName, creator: appName);
  final s = r.scan;
  final h = r.health;
  final years = r.modelYears;
  final realCodes = r.codes.where((c) => c.status != DtcStatus.freezeFrame).toList();
  final ffCode = r.codes.where((c) => c.status == DtcStatus.freezeFrame).firstOrNull;
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(36, 28, 36, 28),
    maxPages: 60,
    header: (ctx) => _header(ctx, 'Diagnostic report', s.simulated),
    footer: (ctx) => _footer(ctx, r.generatedAt),
    build: (ctx) => [
      pw.Text('Vehicle diagnostic report', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 4),
      _p('${s.full ? 'Full' : 'Quick'} scan on ${_time(s.time)}', style: const pw.TextStyle(color: _muted)),
      _section('Vehicle'),
      _kv([
        if (r.vehicleName != null) ('Vehicle', r.vehicleName!),
        ('VIN', s.vin ?? 'Not reported by the vehicle'),
        ('Manufacturer (from VIN)', r.manufacturer ?? (s.vin == null ? 'Unknown' : 'Not in the built-in list')),
        if (years.isNotEmpty) ('Model year (from VIN)', years.join(' or ')),
        ('Protocol', s.protocol ?? 'Unknown'),
        ('Adapter', s.adapter ?? 'Unknown'),
        if (s.batteryVolts != null) ('Battery voltage', '${s.batteryVolts!.toStringAsFixed(1)} V'),
        if (s.milOn != null) ('Check-engine light', s.milOn! ? 'ON' : 'off'),
      ]),
      _section('Health summary'),
      pw.Row(children: [
        _pill(h.worst == null ? 'No problems found' : 'Worst: ${h.worst!.label}', _severityColor(h.worst)),
        pw.SizedBox(width: 6),
        _pill('Driving: ${h.drive.title}', _severityColor(h.worst)),
      ]),
      pw.SizedBox(height: 6),
      _p(h.summary, style: const pw.TextStyle(fontSize: 10.5)),
      pw.SizedBox(height: 3),
      _p(h.drive.detail, style: const pw.TextStyle(fontSize: 9.5)),
      pw.SizedBox(height: 3),
      _p('This assessment comes from fixed rules applied to the data in this report. It is a suggestion, not a confirmed '
          'diagnosis; a qualified technician should confirm any fault before parts are replaced.',
          style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
      _section('Fault codes (${realCodes.map((c) => c.code).toSet().length})'),
      if (realCodes.isEmpty)
        _p('No fault codes were reported.')
      else
        _table(
          ['Code', 'Description', 'Status', 'Module', 'Severity', 'Basis'],
          [
            for (final c in realCodes)
              [
                c.code,
                c.info?.description ?? 'Unknown: not in the installed fault-code library',
                c.status.name,
                c.module ?? '',
                c.info?.severity ?? 'not rated',
                c.info?.basis ?? 'none',
              ],
          ],
          widths: const {
            0: pw.FixedColumnWidth(40),
            1: pw.FlexColumnWidth(),
            2: pw.FixedColumnWidth(52),
            3: pw.FixedColumnWidth(48),
            4: pw.FixedColumnWidth(52),
            5: pw.FixedColumnWidth(70),
          },
        ),
      if (h.findings.isNotEmpty) ...[_section('Health findings'), ..._findings(h.findings)],
      if (h.notChecked.isNotEmpty) ...[
        _section('Not checked'),
        _p('These checks did not run because the data was missing. Nothing was assumed in their place.',
            style: const pw.TextStyle(fontSize: 9, color: _muted)),
        for (final n in h.notChecked) pw.Bullet(text: _t(n), style: const pw.TextStyle(fontSize: 9)),
      ],
      if (s.monitors.isNotEmpty) ...[
        _section('Readiness monitors'),
        _table(['Monitor', 'State'], [for (final m in s.monitors) [m.name, m.state == MonitorState.complete ? 'Complete' : 'Incomplete']]),
      ],
      if (s.freezeFrame.isNotEmpty) ...[
        _section('Freeze frame${ffCode == null ? '' : ' (stored with ${ffCode.code})'}'),
        _table(['Reading', 'Value'], [for (final vs in s.freezeFrame.values) for (final v in vs) [v.name, _value(v)]]),
      ],
      if (s.snapshot.isNotEmpty) ...[
        _section('Sensor snapshot (${s.snapshot.length} sensors)'),
        _table(['Reading', 'Value'], [for (final vs in s.snapshot.values) for (final v in vs) [v.name, _value(v)]]),
      ],
      if (s.errors.isNotEmpty) ...[
        _section('Steps that could not be completed'),
        for (final e in s.errors) pw.Bullet(text: _t(e), style: const pw.TextStyle(fontSize: 9)),
      ],
    ],
  ));
  return doc.save();
}

/// Renders a comparison of two reports.
Future<Uint8List> buildComparisonPdf(ReportComparison c) async {
  final doc = pw.Document(title: 'Scan comparison', author: appName, creator: appName);
  final sc = c.scans;
  final changes = sc.readingChanges.values.where((p) => p.$1.value != null && p.$2.value != null && p.$1.value != p.$2.value).toList();
  final simulated = c.older.scan.simulated || c.newer.scan.simulated;
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(36, 28, 36, 28),
    maxPages: 40,
    header: (ctx) => _header(ctx, 'Scan comparison', simulated),
    footer: (ctx) => _footer(ctx, c.newer.generatedAt),
    build: (ctx) => [
      pw.Text('Scan comparison', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 4),
      _kv([
        ('Earlier scan', '${_time(c.older.scan.time)}${c.older.scan.simulated ? ' (SIMULATED)' : ''}'),
        ('Later scan', '${_time(c.newer.scan.time)}${c.newer.scan.simulated ? ' (SIMULATED)' : ''}'),
        ('VIN', c.sameVehicle ? c.newer.scan.vin! : 'Not the same reported VIN (${c.older.scan.vin ?? 'none'} / ${c.newer.scan.vin ?? 'none'})'),
        ('Health, earlier', c.older.health.worst?.label ?? 'No problems found'),
        ('Health, later', c.newer.health.worst?.label ?? 'No problems found'),
      ]),
      _section('Fault codes'),
      _table(['Change', 'Codes'], [
        ['New', sc.newCodes.isEmpty ? 'none' : (sc.newCodes.toList()..sort()).join(', ')],
        ['Gone', sc.resolvedCodes.isEmpty ? 'none' : (sc.resolvedCodes.toList()..sort()).join(', ')],
        ['Still present', sc.persistingCodes.isEmpty ? 'none' : (sc.persistingCodes.toList()..sort()).join(', ')],
      ]),
      _section('Health findings'),
      if (!c.sensorsComparable)
        _p('One of these scans has no sensor readings (quick scan), so findings based on sensors are not compared.',
            style: const pw.TextStyle(fontSize: 9, color: _muted)),
      if (c.newFindings.isEmpty && c.resolvedFindings.isEmpty) _p('No change in findings.'),
      if (c.newFindings.isNotEmpty) ...[pw.Text('New in the later scan', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)), ..._findings(c.newFindings)],
      if (c.resolvedFindings.isNotEmpty) ...[
        pw.Text('No longer found', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        for (final f in c.resolvedFindings) pw.Bullet(text: _t('${f.title} (${f.severity.label})'), style: const pw.TextStyle(fontSize: 9)),
      ],
      _section('Sensor readings that changed'),
      if (changes.isEmpty)
        _p(c.older.scan.snapshot.isEmpty || c.newer.scan.snapshot.isEmpty
            ? 'Both scans need to be full scans to compare sensor readings.'
            : 'No sensor reading changed.')
      else
        _table(['Reading', 'Earlier', 'Later'], [for (final (a, b) in changes) [b.name, _value(a), _value(b)]]),
      pw.SizedBox(height: 6),
      _p('Single readings taken at different moments and engine states; a change is not by itself a fault.',
          style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
    ],
  ));
  return doc.save();
}
