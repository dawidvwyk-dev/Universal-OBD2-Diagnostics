/// Vehicle health analysis.
///
/// Every finding comes from a fixed rule applied to data the vehicle
/// actually reported, and lists that data as evidence. Nothing is filled in:
/// when a reading is missing, the rule that needs it does not run and the
/// report says what was not checked. The result is a suggestion for the
/// driver and the workshop, not a confirmed diagnosis.
library;

import 'package:obd_decoders/obd_decoders.dart';
import 'package:obd_engine/obd_engine.dart';

/// Ordered from most to least severe.
enum Severity {
  critical('Critical'),
  high('High'),
  medium('Medium'),
  low('Low'),
  informational('Informational');

  const Severity(this.label);
  final String label;

  bool worseThan(Severity o) => index < o.index;

  static Severity? fromName(String? s) => switch (s) {
        'critical' => Severity.critical,
        'high' => Severity.high,
        'medium' => Severity.medium,
        'low' => Severity.low,
        'informational' => Severity.informational,
        _ => null,
      };
}

/// One reading a finding is based on.
class Evidence {
  const Evidence(this.label, this.value);
  final String label;
  final String value;
  @override
  String toString() => '$label: $value';
}

class Finding {
  const Finding({
    required this.id,
    required this.severity,
    required this.title,
    required this.explanation,
    required this.evidence,
    required this.advice,
    this.codes = const [],
  });

  /// Stable rule id, for example `fuel_trim_lean_b1`.
  final String id;
  final Severity severity;
  final String title;
  final String explanation;
  final List<Evidence> evidence;
  final String advice;

  /// Fault codes this finding relates to.
  final List<String> codes;
}

/// A fault code as reported, with the description from the installed
/// fault-code library when it has one.
class HealthDtc {
  const HealthDtc({required this.code, required this.status, this.module, this.description, this.severity});
  final String code;
  final DtcStatus status;
  final String? module;
  final String? description;

  /// Library severity name (critical, high, medium, low, informational).
  final String? severity;
}

class HealthInput {
  const HealthInput({
    this.dtcs = const [],
    this.readiness,
    this.live = const {},
    this.adapterVoltage,
    this.monitors,
  });
  final List<HealthDtc> dtcs;
  final ReadinessStatus? readiness;

  /// One reading per Mode 01 PID (a full scan's sensor snapshot).
  final Map<int, List<PidValue>> live;

  /// Voltage measured by the adapter at the OBD port (ATRV).
  final double? adapterVoltage;

  /// Mode 06 results, when they were read.
  final MonitorReport? monitors;
}

enum DriveAdvice {
  stop('Not advised',
      'Do not drive. Stop somewhere safe, switch the engine off and have the vehicle checked where it is or towed.'),
  gently('Drive gently to a repair facility',
      'The vehicle can be driven a short distance at moderate speed to a repair facility. Avoid hard acceleration, heavy loads and long trips.'),
  bookCheck('Book a check soon', 'The vehicle can be driven normally. Have the findings checked at the next convenient opportunity.'),
  noRestriction('No restriction from this data', 'Nothing in the data the vehicle reported suggests a driving restriction.');

  const DriveAdvice(this.title, this.detail);
  final String title;
  final String detail;

  static DriveAdvice forSeverity(Severity? worst) => switch (worst) {
        Severity.critical => DriveAdvice.stop,
        Severity.high => DriveAdvice.gently,
        Severity.medium => DriveAdvice.bookCheck,
        _ => DriveAdvice.noRestriction,
      };
}

class HealthReport {
  HealthReport({required this.findings, required this.notChecked});

  /// Most severe first.
  final List<Finding> findings;

  /// Checks that could not run because the vehicle did not report the data.
  final List<String> notChecked;

  Severity? get worst => findings.isEmpty ? null : findings.first.severity;
  DriveAdvice get drive => DriveAdvice.forSeverity(worst);

  int count(Severity s) => findings.where((f) => f.severity == s).length;

  /// Overall assessment, always phrased as a suggestion.
  String get summary => switch (worst) {
        Severity.critical => 'Suggested assessment: a serious problem is indicated. Driving on could damage the engine or be unsafe.',
        Severity.high => 'Suggested assessment: a significant problem is indicated and should be repaired soon.',
        Severity.medium => 'Suggested assessment: problems are indicated that need attention but are not urgent.',
        Severity.low => 'Suggested assessment: only minor points were found.',
        Severity.informational => 'Suggested assessment: no problems were found, only points for information.',
        null => 'Suggested assessment: no problems were found in the data the vehicle reported.',
      };
}

const _misfireCodes = {
  'P0300', 'P0301', 'P0302', 'P0303', 'P0304', 'P0305', 'P0306', //
  'P0307', 'P0308', 'P0309', 'P0310', 'P0311', 'P0312',
};

double? _v(Map<int, List<PidValue>> live, int pid) {
  final l = live[pid];
  if (l == null || l.isEmpty) return null;
  return l.first.value;
}

String _f(double v, [int digits = 1]) => v.toStringAsFixed(digits);

/// Runs every rule. Rules whose inputs are missing are listed in
/// [HealthReport.notChecked] instead.
HealthReport analyzeHealth(HealthInput input) {
  final out = <Finding>[];
  final notChecked = <String>[];
  final live = input.live;
  final codes = {for (final d in input.dtcs) d.code};
  final rpm = _v(live, 0x0C);
  final running = rpm == null ? null : rpm >= 400;

  // ---- fault codes ----
  final seen = <String>{};
  for (final d in [...input.dtcs]..sort((a, b) => a.status.index.compareTo(b.status.index))) {
    if (!seen.add(d.code)) continue;
    final statuses = input.dtcs.where((x) => x.code == d.code).map((x) => x.status.name).toSet().join(', ');
    final modules = input.dtcs.where((x) => x.code == d.code && x.module != null).map((x) => x.module!).toSet();
    final sev = Severity.fromName(d.severity);
    final onlyPending = input.dtcs.where((x) => x.code == d.code).every((x) => x.status == DtcStatus.pending);
    final onlyPermanent = input.dtcs.where((x) => x.code == d.code).every((x) => x.status == DtcStatus.permanent);
    out.add(Finding(
      id: 'dtc_${d.code}',
      severity: sev ?? Severity.medium,
      title: d.description == null ? '${d.code}: meaning not in the installed library' : '${d.code}: ${d.description}',
      explanation: sev == null
          ? 'The vehicle reported this code, but no installed fault-code description defines it, so its severity '
              'cannot be rated. It is treated as needing a check.'
          : onlyPending
              ? 'The vehicle has seen this fault once but not yet confirmed it (pending). Severity is from the code library.'
              : onlyPermanent
                  ? 'This permanent code stays until the vehicle confirms the repair on a later drive. Severity is from the code library.'
                  : 'Severity is from the code library and is a generic rating; the actual cause can vary by vehicle.',
      evidence: [
        Evidence('Reported as', statuses),
        if (modules.isNotEmpty) Evidence('Reported by module', modules.join(', ')),
      ],
      advice: sev == null ? 'Have the code checked with manufacturer information.' : 'Open the code for possible causes and checks.',
      codes: [d.code],
    ));
  }

  // ---- misfire ----
  final misfireCodes = codes.intersection(_misfireCodes).toList()..sort();
  final misfireTests = input.monitors?.byEcu.values
          .expand((l) => l)
          .where((t) => t.mid >= 0xA2 && t.mid <= 0xAD && t.outcome == TestOutcome.fail)
          .toList() ??
      const <MonitorTest>[];
  if (misfireCodes.isNotEmpty || misfireTests.isNotEmpty) {
    final cyls = {for (final t in misfireTests) t.mid - 0xA1}.toList()..sort();
    out.add(Finding(
      id: 'misfire',
      severity: Severity.high,
      title: 'Engine misfire',
      explanation: 'Unburnt fuel from a misfiring cylinder overheats the catalytic converter and can destroy it. '
          '${misfireCodes.isNotEmpty && misfireTests.isNotEmpty ? 'The fault codes and the on-board misfire counts agree.' : ''}'
              .trim(),
      evidence: [
        if (misfireCodes.isNotEmpty) Evidence('Misfire codes', misfireCodes.join(', ')),
        for (final t in misfireTests)
          Evidence('${t.monitorName}, ${t.testName}', '${t.rawValue} counts (limit ${t.rawMin} to ${t.rawMax})'),
        if (cyls.isNotEmpty) Evidence('Cylinders over the limit', cyls.join(', ')),
      ],
      advice: 'Avoid hard acceleration and long trips. If the check-engine light flashes while driving, slow down and stop as soon as it is safe.',
      codes: misfireCodes,
    ));
  }

  // ---- fuel trims ----
  final fuelStatus = live[0x03]?.first.text;
  final closedLoop = fuelStatus?.toLowerCase().startsWith('closed loop');
  var trimsChecked = false;
  for (final (bank, sPid, lPid, lean, rich) in const [
    (1, 0x06, 0x07, 'P0171', 'P0172'),
    (2, 0x08, 0x09, 'P0174', 'P0175'),
  ]) {
    final st = _v(live, sPid), lt = _v(live, lPid);
    if (st == null || lt == null) continue;
    if (running != true || closedLoop == false) continue;
    trimsChecked = true;
    final total = st + lt;
    final ev = [
      Evidence('Short-term fuel trim bank $bank', '${_f(st)} %'),
      Evidence('Long-term fuel trim bank $bank', '${_f(lt)} %'),
      Evidence('Total correction', '${_f(total)} %'),
      Evidence('Engine speed', '${_f(rpm!, 0)} rpm'),
      if (fuelStatus != null) Evidence('Fuel system', fuelStatus),
    ];
    if (total > 25 || total < -25) {
      final isLean = total > 0;
      final code = isLean ? lean : rich;
      out.add(Finding(
        id: 'fuel_trim_${isLean ? 'lean' : 'rich'}_b$bank',
        severity: Severity.medium,
        title: 'Engine running ${isLean ? 'lean' : 'rich'} on bank $bank',
        explanation: 'The engine module is ${isLean ? 'adding' : 'removing'} more than 25 % fuel to keep the mixture correct. '
            '${codes.contains(code) ? 'This agrees with the stored code $code.' : 'No matching ${isLean ? 'lean' : 'rich'} code is stored yet.'}',
        evidence: ev,
        advice: isLean
            ? 'Common causes are air leaks after the airflow sensor, a dirty airflow sensor or low fuel pressure.'
            : 'Common causes are a leaking injector, high fuel pressure or a faulty oxygen sensor.',
        codes: [if (codes.contains(code)) code],
      ));
    } else if (lt > 10 || lt < -10) {
      out.add(Finding(
        id: 'fuel_trim_ltft_b$bank',
        severity: Severity.low,
        title: 'Long-term fuel correction elevated on bank $bank',
        explanation: 'The long-term correction is beyond ±10 %. The engine is compensating, but the total is still within ±25 %.',
        evidence: ev,
        advice: 'Worth checking at the next service, particularly if fuel economy has dropped.',
      ));
    } else if (codes.contains(lean) || codes.contains(rich)) {
      final c = codes.contains(lean) ? lean : rich;
      out.add(Finding(
        id: 'fuel_trim_normal_b$bank',
        severity: Severity.informational,
        title: 'Fuel trims on bank $bank are currently normal despite $c',
        explanation: 'The fault may be intermittent, or only appear under load or at idle. A drive with live data recording helps find it.',
        evidence: ev,
        advice: 'Record live data during the conditions when the fault appears.',
        codes: [c],
      ));
    }
  }
  if (!trimsChecked) {
    notChecked.add(running == false
        ? 'Fuel trims: the engine was not running'
        : closedLoop == false
            ? 'Fuel trims: the fuel system was not in closed loop'
            : 'Fuel trims: not reported in this scan (run a full scan with the engine running)');
  }

  // ---- coolant temperature ----
  final coolant = _v(live, 0x05);
  final runtime = _v(live, 0x1F);
  if (coolant == null) {
    notChecked.add('Coolant temperature: not reported in this scan');
  } else {
    final ev = [
      Evidence('Coolant temperature', '${_f(coolant, 0)} °C'),
      if (rpm != null) Evidence('Engine speed', '${_f(rpm, 0)} rpm'),
      if (runtime != null) Evidence('Time since engine start', '${_f(runtime / 60, 0)} min'),
    ];
    if (coolant >= 118) {
      out.add(Finding(
        id: 'coolant_overheat',
        severity: Severity.critical,
        title: 'Engine overheating',
        explanation: 'Coolant at or above 118 °C is beyond the normal operating range of road vehicles and can damage the engine.',
        evidence: ev,
        advice: 'Stop safely and switch the engine off. Do not open the coolant cap while hot.',
      ));
    } else if (coolant >= 110) {
      out.add(Finding(
        id: 'coolant_high',
        severity: Severity.high,
        title: 'Coolant temperature high',
        explanation: 'Coolant at or above 110 °C is above the usual operating range. Check the coolant level and cooling fan.',
        evidence: ev,
        advice: 'Watch the temperature gauge. Stop if it keeps rising.',
      ));
    } else if (running == true && runtime != null && runtime >= 900 && coolant < 70) {
      out.add(Finding(
        id: 'coolant_cold',
        severity: Severity.low,
        title: 'Engine not reaching operating temperature',
        explanation: 'After 15 minutes of running the coolant is below 70 °C. A thermostat stuck open is a common cause. '
            '${codes.contains('P0128') ? 'This agrees with the stored code P0128.' : ''}'
                .trim(),
        evidence: ev,
        advice: 'Check the thermostat. A cold engine uses more fuel and heats the cabin poorly.',
        codes: [if (codes.contains('P0128')) 'P0128'],
      ));
    }
  }

  // ---- charging and battery ----
  final moduleV = _v(live, 0x42);
  if (running == true && moduleV != null) {
    final ev = [Evidence('Control module voltage', '${_f(moduleV, 2)} V'), Evidence('Engine speed', '${_f(rpm!, 0)} rpm')];
    if (moduleV < 13.0) {
      out.add(Finding(
        id: 'charging_low',
        severity: Severity.medium,
        title: 'Charging voltage low',
        explanation: 'With the engine running the system voltage is below 13.0 V, so the battery is probably not being charged fully.',
        evidence: ev,
        advice: 'Have the alternator, its drive belt and the battery connections checked.',
      ));
    } else if (moduleV > 15.0) {
      out.add(Finding(
        id: 'charging_high',
        severity: Severity.high,
        title: 'Charging voltage too high',
        explanation: 'Above 15.0 V the battery can be overcharged and electronics can be damaged. A faulty voltage regulator is a common cause.',
        evidence: ev,
        advice: 'Have the charging system checked soon.',
      ));
    }
  } else if (running == false && (input.adapterVoltage ?? moduleV) != null) {
    final v = input.adapterVoltage ?? moduleV!;
    final ev = [Evidence(input.adapterVoltage != null ? 'Voltage at the OBD port' : 'Control module voltage', '${_f(v, 2)} V'), const Evidence('Engine', 'not running')];
    if (v < 11.8) {
      out.add(Finding(
        id: 'battery_discharged',
        severity: Severity.medium,
        title: 'Battery discharged',
        explanation: 'With the engine off, below 11.8 V usually means the battery is largely discharged and may not start the engine.',
        evidence: ev,
        advice: 'Charge the battery and have it tested.',
      ));
    } else if (v < 12.2) {
      out.add(Finding(
        id: 'battery_low',
        severity: Severity.low,
        title: 'Battery not fully charged',
        explanation: 'With the engine off, a healthy charged battery normally reads about 12.4 to 12.7 V.',
        evidence: ev,
        advice: 'A longer drive or a charger should bring it up. Have it tested if this keeps happening.',
      ));
    }
  } else {
    notChecked.add(running == null
        ? 'Charging and battery: engine speed was not reported, so it is not known whether the engine was running'
        : 'Charging voltage: not reported in this scan');
  }

  // ---- readiness ----
  final rd = input.readiness;
  if (rd == null) {
    notChecked.add('Readiness monitors: not reported');
  } else {
    if (rd.milOn && input.dtcs.every((d) => d.status == DtcStatus.pending)) {
      out.add(const Finding(
        id: 'mil_no_codes',
        severity: Severity.medium,
        title: 'Check-engine light on without a stored code',
        explanation: 'The vehicle reports the warning light on, but no confirmed code was read. The code may be held by a module '
            'this scan could not reach.',
        evidence: [Evidence('Check-engine light', 'on')],
        advice: 'Read the control modules on Advanced Diagnostics, or have the vehicle checked with a manufacturer tool.',
      ));
    }
    final inc = rd.incomplete.toList();
    if (inc.isNotEmpty) {
      out.add(Finding(
        id: 'readiness_incomplete',
        severity: Severity.informational,
        title: '${inc.length} readiness monitor${inc.length == 1 ? '' : 's'} incomplete',
        explanation: 'These self-tests have not finished since codes were last cleared or the battery was disconnected. '
            'An emissions inspection may not accept the vehicle until they complete.',
        evidence: [for (final m in inc) Evidence(m.name, 'incomplete')],
        advice: 'Normal mixed driving over a few days usually completes them.',
      ));
    }
  }

  // ---- other on-board test failures ----
  final mon = input.monitors;
  if (mon == null) {
    notChecked.add('On-board test results (Mode 06): not read. Read them on Advanced Diagnostics to include them');
  } else {
    final failed = mon.byEcu.values.expand((l) => l).where((t) => t.outcome == TestOutcome.fail && !(t.mid >= 0xA2 && t.mid <= 0xAD));
    final byMid = <int, List<MonitorTest>>{};
    for (final t in failed) {
      byMid.putIfAbsent(t.mid, () => []).add(t);
    }
    for (final e in byMid.entries) {
      out.add(Finding(
        id: 'mode06_${e.key.toRadixString(16)}',
        severity: Severity.medium,
        title: 'On-board test outside limits: ${e.value.first.monitorName}',
        explanation: 'The vehicle\'s own self-test result is outside the limits it reports. This often comes before a fault code is set.',
        evidence: [
          for (final t in e.value)
            Evidence(t.testName, t.value == null ? '${t.rawValue} (limits ${t.rawMin} to ${t.rawMax}, raw)' : '${_f(t.value!, 3)} ${t.unit} (limits ${_f(t.min!, 3)} to ${_f(t.max!, 3)})'),
        ],
        advice: 'Have the related component checked.',
      ));
    }
    final legacyFailed = mon.legacy.values.expand((l) => l).where((t) => t.outcome == TestOutcome.fail).toList();
    if (legacyFailed.isNotEmpty) {
      out.add(Finding(
        id: 'mode06_legacy',
        severity: Severity.low,
        title: '${legacyFailed.length} on-board test${legacyFailed.length == 1 ? '' : 's'} outside limits',
        explanation: 'On this older vehicle the test ids are set by the manufacturer, so which component failed needs manufacturer information.',
        evidence: [for (final t in legacyFailed) Evidence('${t.testName}, component ${t.component}', 'value ${t.rawValue}, ${t.limitIsMinimum ? 'minimum' : 'maximum'} ${t.rawLimit}')],
        advice: 'Look the test ids up in the manufacturer information.',
      ));
    }
  }

  out.sort((a, b) => a.severity.index.compareTo(b.severity.index));
  return HealthReport(findings: out, notChecked: notChecked);
}
