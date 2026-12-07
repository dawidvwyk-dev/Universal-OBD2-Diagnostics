import 'dart:convert';
import 'dart:io';

import 'package:diag_store/diag_store.dart';
import 'package:obd_decoders/obd_decoders.dart';
import 'package:obd_health/obd_health.dart';
import 'package:obd_report/obd_report.dart';
import 'package:test/test.dart';

PidValue v(String key, String name, double value, ObdUnit u) => PidValue(key: key, name: name, value: value, unit: u);

ScanRecord leanScan({bool simulated = true, DateTime? time, double ltft = 18, List<String> codes = const ['P0171', 'P1234']}) => ScanRecord(
      time: time ?? DateTime(2026, 12, 7, 14, 5),
      full: true,
      simulated: simulated,
      vin: '1M8GDM9AXKP042788',
      protocol: 'ISO 15765-4 CAN (11 bit, 500 kbaud)',
      adapter: 'Simulator, ELM327 v2.3',
      batteryVolts: 14.1,
      milOn: true,
      dtcs: [
        for (final c in codes) (Dtc.parse(c), DtcStatus.stored, '7E8'),
        (Dtc.parse('P0171'), DtcStatus.freezeFrame, null),
      ],
      snapshot: {
        0x0C: [v('rpm', 'Engine speed', 790, ObdUnit.rpm)],
        0x05: [v('coolant', 'Coolant temperature', 90, ObdUnit.celsius)],
        0x06: [v('stft_b1', 'Short-term fuel trim bank 1', 9.4, ObdUnit.percent)],
        0x07: [v('ltft_b1', 'Long-term fuel trim bank 1', ltft, ObdUnit.percent)],
        0x42: [v('module_voltage', 'Control module voltage', 14.1, ObdUnit.volts)],
      },
      freezeFrame: {
        0x0C: [v('rpm', 'Engine speed', 2150, ObdUnit.rpm)],
      },
      monitors: const [
        ReadinessMonitor('misfire', 'Misfire', MonitorState.complete),
        ReadinessMonitor('catalyst', 'Catalyst', MonitorState.incomplete),
      ],
    );

Future<CodeInfo?> lookup(String code) async =>
    code == 'P0171' ? const CodeInfo(description: 'Fuel mixture too lean (bank 1)', severity: 'medium', verified: false) : null;

void main() {
  test('report runs the health rules on the saved scan', () async {
    final r = await DiagnosticReport.build(leanScan(), lookup: lookup);
    expect(r.health.findings.map((f) => f.id), containsAll(['dtc_P0171', 'dtc_P1234', 'fuel_trim_lean_b1', 'readiness_incomplete']));
    expect(r.health.drive, DriveAdvice.bookCheck);
    expect(r.fileStem, 'rogue-obd2-report-SIMULATED-2026-12-07-1405');
  });

  test('JSON marks simulated data and unknown codes', () async {
    final r = await DiagnosticReport.build(leanScan(), lookup: lookup);
    final j = jsonDecode(r.toJsonString()) as Map<String, dynamic>;
    expect(j['simulated'], isTrue);
    expect(j['warning'], contains('SIMULATED'));
    final codes = (j['faultCodes'] as List).cast<Map<String, dynamic>>();
    final unknown = codes.firstWhere((c) => c['code'] == 'P1234');
    expect(unknown['description'], isNull);
    expect(unknown['descriptionBasis'], startsWith('unknown'));
    expect(codes.firstWhere((c) => c['code'] == 'P0171')['descriptionBasis'], 'Generic interpretation');
    expect((j['health'] as Map)['note'], contains('Not a confirmed diagnosis'));
  });

  test('real scans carry no simulated warning', () async {
    final r = await DiagnosticReport.build(leanScan(simulated: false), lookup: lookup);
    expect(r.toJson().containsKey('warning'), isFalse);
    expect(r.toCsv(), isNot(contains('SIMULATED')));
  });

  test('CSV cells', () async {
    final r = await DiagnosticReport.build(leanScan(), lookup: lookup);
    final csv = r.toCsv();
    final lines = csv.split('\r\n');
    expect(lines.first, 'section,item,name,value,unit,status,module,note');
    expect(lines[1], startsWith('warning,'));
    expect(csv, contains('fault_code,P1234,Unknown: not in the installed library,,,stored,7E8,'));
    // Cells containing commas are quoted.
    expect(csv, contains(',"Suggestion, not a confirmed diagnosis"'));
    // A value that starts like a formula is neutralised.
    final evil = ScanRecord(time: DateTime(2026), full: false, simulated: false, vin: '=HYPERLINK("x")');
    final e = await DiagnosticReport.build(evil, lookup: lookup);
    expect(e.toCsv(), contains('''"'=HYPERLINK(""x"")"'''));
  });

  test('PDF renders, including the comparison', () async {
    final a = await DiagnosticReport.build(leanScan(time: DateTime(2026, 12, 1), codes: ['P0171', 'P0300']), lookup: lookup);
    final b = await DiagnosticReport.build(leanScan(ltft: 2), lookup: lookup);
    final pdf = await buildReportPdf(b);
    expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');
    final cmp = ReportComparison(a, b);
    expect(cmp.scans.newCodes, {'P1234'});
    expect(cmp.scans.resolvedCodes, {'P0300'});
    expect(cmp.resolvedFindings.map((f) => f.id), contains('fuel_trim_lean_b1'));
    expect(cmp.sameVehicle, isTrue);
    // A quick scan has no sensor readings: that is not a resolved finding.
    final quick = await DiagnosticReport.build(
        ScanRecord(time: DateTime(2026, 12, 8), full: false, simulated: true, vin: b.scan.vin, dtcs: b.scan.dtcs), lookup: lookup);
    final q = ReportComparison(a, quick);
    expect(q.sensorsComparable, isFalse);
    expect(q.resolvedFindings.map((f) => f.id), isNot(contains('fuel_trim_lean_b1')));
    final cpdf = await buildComparisonPdf(cmp);
    expect(String.fromCharCodes(cpdf.sublist(0, 5)), '%PDF-');
    final out = Platform.environment['REPORT_OUT'];
    if (out != null) {
      File('$out/report.pdf').writeAsBytesSync(pdf);
      File('$out/compare.pdf').writeAsBytesSync(cpdf);
    }
  });

  test('characters outside the PDF fonts do not break rendering', () async {
    final s = ScanRecord(time: DateTime(2026), full: false, simulated: false, adapter: 'Adapter “Ω” → test ≥ 1');
    final r = await DiagnosticReport.build(s, lookup: lookup);
    expect((await buildReportPdf(r)).length, greaterThan(1000));
  });
}
