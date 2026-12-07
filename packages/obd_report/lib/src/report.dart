/// Report data built from a saved scan, and its CSV and JSON exports.
library;

import 'dart:convert';

import 'package:diag_store/diag_store.dart';
import 'package:obd_decoders/obd_decoders.dart';
import 'package:obd_health/obd_health.dart';

const reportFormatVersion = 1;
const appName = 'Rogue OBD2 Diagnostic Tool';

/// What the installed fault-code library says about one code.
class CodeInfo {
  const CodeInfo({required this.description, this.severity, required this.verified, this.manufacturer});
  final String description;
  final String? severity;

  /// True for a verified manufacturer definition, false for a generic
  /// interpretation.
  final bool verified;
  final String? manufacturer;

  String get basis => verified ? 'Verified ${manufacturer ?? ''} definition'.replaceAll('  ', ' ') : 'Generic interpretation';
}

/// One fault code as reported in a scan.
class ReportCode {
  const ReportCode({required this.code, required this.status, this.module, this.info});
  final String code;
  final DtcStatus status;
  final String? module;

  /// Null when no installed library defines the code. Reports then say the
  /// code is unknown; they never supply a meaning.
  final CodeInfo? info;
}

class DiagnosticReport {
  DiagnosticReport({
    required this.scan,
    required this.codes,
    required this.health,
    required this.generatedAt,
    this.vehicleName,
  });

  final ScanRecord scan;
  final List<ReportCode> codes;
  final HealthReport health;
  final DateTime generatedAt;

  /// The user's name for the vehicle profile, when the scan is linked to one.
  final String? vehicleName;

  String? get manufacturer => scan.vin == null ? null : manufacturerFromVin(scan.vin!);
  List<int> get modelYears => scan.vin == null ? const [] : vinModelYearCandidates(scan.vin!);

  /// Builds the report: looks each code up with [lookup] and runs the health
  /// rules on the scan's own data.
  static Future<DiagnosticReport> build(
    ScanRecord scan, {
    required Future<CodeInfo?> Function(String code) lookup,
    String? vehicleName,
    DateTime? now,
  }) async {
    final codes = <ReportCode>[];
    final infos = <String, CodeInfo?>{};
    for (final (d, st, ecu) in scan.dtcs) {
      final info = infos.containsKey(d.code) ? infos[d.code] : (infos[d.code] = await lookup(d.code));
      codes.add(ReportCode(code: d.code, status: st, module: ecu, info: info));
    }
    final readiness = scan.milOn == null && scan.monitors.isEmpty
        ? null
        : ReadinessStatus(
            milOn: scan.milOn ?? false,
            dtcCount: scan.codesWith(DtcStatus.stored).length,
            compressionIgnition: false,
            monitors: scan.monitors,
          );
    final health = analyzeHealth(HealthInput(
      dtcs: [
        for (final c in codes)
          if (c.status != DtcStatus.freezeFrame)
            HealthDtc(code: c.code, status: c.status, module: c.module, description: c.info?.description, severity: c.info?.severity),
      ],
      readiness: readiness,
      live: scan.snapshot,
      adapterVoltage: scan.batteryVolts,
    ));
    return DiagnosticReport(scan: scan, codes: codes, health: health, generatedAt: now ?? DateTime.now(), vehicleName: vehicleName);
  }

  /// Base file name without extension, e.g. rogue-obd2-report-2026-12-07-1405.
  String get fileStem {
    final t = scan.time;
    String two(int v) => v.toString().padLeft(2, '0');
    return 'rogue-obd2-report${scan.simulated ? '-SIMULATED' : ''}-${t.year}-${two(t.month)}-${two(t.day)}-${two(t.hour)}${two(t.minute)}';
  }

  Map<String, Object?> toJson() => {
        'format': 'rogue-obd2-report',
        'formatVersion': reportFormatVersion,
        'generatedBy': appName,
        'generatedAt': generatedAt.toIso8601String(),
        'simulated': scan.simulated,
        if (scan.simulated) 'warning': 'SIMULATED DATA from the built-in test simulator, not a real vehicle.',
        'scan': {
          'time': scan.time.toIso8601String(),
          'kind': scan.full ? 'full' : 'quick',
          'protocol': scan.protocol,
          'adapter': scan.adapter,
          'batteryVolts': scan.batteryVolts,
          'checkEngineLight': scan.milOn,
          'stepsNotCompleted': scan.errors,
        },
        'vehicle': {
          'name': vehicleName,
          'vin': scan.vin,
          'manufacturerFromVin': manufacturer,
          'modelYearCandidates': modelYears,
        },
        'faultCodes': [
          for (final c in codes)
            {
              'code': c.code,
              'status': c.status.name,
              'module': c.module,
              'description': c.info?.description,
              'descriptionBasis': c.info == null ? 'unknown: not in the installed library' : c.info!.basis,
              'severity': c.info?.severity,
            }
        ],
        'readinessMonitors': [for (final m in scan.monitors) {'key': m.key, 'name': m.name, 'state': m.state.name}],
        'freezeFrame': _readings(scan.freezeFrame),
        'sensorSnapshot': _readings(scan.snapshot),
        'health': {
          'note': 'Suggestions from fixed rules applied to the data above. Not a confirmed diagnosis.',
          'summary': health.summary,
          'worstSeverity': health.worst?.name,
          'driveAdvice': health.drive.title,
          'findings': [
            for (final f in health.findings)
              {
                'id': f.id,
                'severity': f.severity.name,
                'title': f.title,
                'explanation': f.explanation,
                'evidence': [for (final e in f.evidence) {'label': e.label, 'value': e.value}],
                'advice': f.advice,
                'codes': f.codes,
              }
          ],
          'notChecked': health.notChecked,
        },
      };

  static List<Map<String, Object?>> _readings(Map<int, List<PidValue>> m) => [
        for (final e in m.entries)
          for (final v in e.value)
            {'pid': e.key, 'key': v.key, 'name': v.name, 'value': v.value, 'text': v.text, 'unit': v.unit.symbol},
      ];

  String toJsonString() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// One table with a `section` column, so it opens cleanly in a
  /// spreadsheet.
  String toCsv() {
    final rows = <List<Object?>>[
      ['section', 'item', 'name', 'value', 'unit', 'status', 'module', 'note'],
      if (scan.simulated) ['warning', '', 'SIMULATED DATA', 'Built-in test simulator, not a real vehicle', '', '', '', ''],
      ['scan', 'time', 'Scan time', scan.time.toIso8601String(), '', '', '', scan.full ? 'full scan' : 'quick scan'],
      ['vehicle', 'vin', 'VIN', scan.vin ?? 'not reported', '', '', '', ''],
      ['vehicle', 'protocol', 'Protocol', scan.protocol ?? '', '', '', '', ''],
      if (scan.batteryVolts != null) ['vehicle', 'battery', 'Battery voltage', scan.batteryVolts!.toStringAsFixed(1), 'V', '', '', ''],
      for (final c in codes)
        ['fault_code', c.code, c.info?.description ?? 'Unknown: not in the installed library', '', '', c.status.name, c.module ?? '', c.info?.basis ?? ''],
      for (final m in scan.monitors) ['readiness', m.key, m.name, m.state.name, '', '', '', ''],
      for (final e in scan.freezeFrame.entries)
        for (final v in e.value) ['freeze_frame', v.key, v.name, v.text ?? _num(v.value), v.unit.symbol, '', '', ''],
      for (final e in scan.snapshot.entries)
        for (final v in e.value) ['sensor', v.key, v.name, v.text ?? _num(v.value), v.unit.symbol, '', '', ''],
      for (final f in health.findings)
        ['health_finding', f.id, f.title, f.evidence.map((e) => '${e.label}: ${e.value}').join('; '), '', f.severity.name, '', 'Suggestion, not a confirmed diagnosis'],
      for (final n in health.notChecked) ['not_checked', '', n, '', '', '', '', ''],
    ];
    return '${rows.map((r) => r.map(_csvCell).join(',')).join('\r\n')}\r\n';
  }
}

String _num(double? v) => v == null ? '' : (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2));

String _csvCell(Object? v) {
  var s = v?.toString() ?? '';
  // Stop spreadsheet formula injection from text that came off the vehicle.
  if (s.isNotEmpty && '=+-@'.contains(s[0]) && double.tryParse(s) == null) s = "'$s";
  if (s.contains(',') || s.contains('"') || s.contains('\n') || s.contains('\r')) {
    s = '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

/// Differences between two saved scans of the same vehicle.
class ReportComparison {
  ReportComparison(this.older, this.newer);
  final DiagnosticReport older;
  final DiagnosticReport newer;

  ScanComparison get scans => ScanComparison(older.scan, newer.scan);
  bool get sameVehicle => older.scan.vin != null && older.scan.vin == newer.scan.vin;
  bool get mixesSimulated => older.scan.simulated != newer.scan.simulated;

  /// True when sensor-based findings can be compared: both scans carry a
  /// sensor snapshot (full scans).
  bool get sensorsComparable => older.scan.snapshot.isNotEmpty && newer.scan.snapshot.isNotEmpty;

  static const _sensorRules = ['fuel_trim_', 'coolant_', 'charging_', 'battery_'];
  bool _comparable(Finding f) => sensorsComparable || !_sensorRules.any(f.id.startsWith);

  /// Findings present in the later report only, by rule id. Sensor-based
  /// findings are left out unless both scans have sensor readings, because
  /// a missing reading is not a change.
  List<Finding> get newFindings {
    final ids = {for (final f in older.health.findings) f.id};
    return newer.health.findings.where((f) => !ids.contains(f.id) && _comparable(f)).toList();
  }

  List<Finding> get resolvedFindings {
    final ids = {for (final f in newer.health.findings) f.id};
    return older.health.findings.where((f) => !ids.contains(f.id) && _comparable(f)).toList();
  }
}
