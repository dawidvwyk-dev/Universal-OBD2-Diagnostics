import 'package:obd_decoders/obd_decoders.dart';
import 'package:obd_engine/obd_engine.dart';
import 'package:obd_health/obd_health.dart';
import 'package:obd_sim/obd_sim.dart';
import 'package:test/test.dart';

/// Reads a vehicle the way a full scan does, then analyses it.
Future<HealthReport> scanAndAnalyse(VirtualVehicle v, {bool monitors = false, Map<String, String> severities = const {}}) async {
  final e = ElmEmulator(vehicle: v, clock: () => 30);
  final s = ObdSession(simulatorTransport(e));
  await s.connect();
  final live = s.supportedPids.values.expand((x) => x).where((p) => p % 0x20 != 0 && mode01Pids[p]?.isLiveValue == true).toSet().toList();
  final dtcs = <HealthDtc>[];
  for (final st in [DtcStatus.stored, DtcStatus.pending, DtcStatus.permanent]) {
    final r = await s.readDtcs(st);
    for (final m in r.byEcu.entries) {
      for (final d in m.value) {
        dtcs.add(HealthDtc(code: d.code, status: st, module: m.key, severity: severities[d.code], description: severities.containsKey(d.code) ? 'desc' : null));
      }
    }
  }
  return analyzeHealth(HealthInput(
    dtcs: dtcs,
    readiness: await s.readReadiness(),
    live: await s.readPids(live),
    adapterVoltage: await s.readBatteryVoltage(),
    monitors: monitors ? await s.readMonitorTests() : null,
  ));
}

PidValue pv(double v) => PidValue(key: 'k', name: 'n', value: v, unit: ObdUnit.none);

void main() {
  test('healthy vehicle: no findings, no restriction', () async {
    final r = await scanAndAnalyse(Scenarios.healthyCan(), monitors: true);
    expect(r.findings, isEmpty);
    expect(r.drive, DriveAdvice.noRestriction);
    expect(r.notChecked, isEmpty);
    expect(r.summary, startsWith('Suggested assessment'));
  });

  test('lean bank 1: trims agree with P0171 and the evidence lists them', () async {
    final r = await scanAndAnalyse(Scenarios.leanBank1(), severities: {'P0171': 'medium'});
    final lean = r.findings.firstWhere((f) => f.id == 'fuel_trim_lean_b1');
    expect(lean.severity, Severity.medium);
    expect(lean.explanation, contains('agrees with the stored code P0171'));
    expect(lean.evidence.map((e) => e.label), containsAll(['Short-term fuel trim bank 1', 'Long-term fuel trim bank 1', 'Total correction']));
    expect(r.findings.any((f) => f.id == 'dtc_P0171'), isTrue);
    expect(r.drive, DriveAdvice.bookCheck);
  });

  test('misfire: codes and Mode 06 counts correlated, drive gently', () async {
    final r = await scanAndAnalyse(Scenarios.misfire(), monitors: true, severities: {'P0300': 'high', 'P0302': 'high', 'P0304': 'high'});
    final m = r.findings.firstWhere((f) => f.id == 'misfire');
    expect(m.severity, Severity.high);
    expect(m.explanation, contains('agree'));
    expect(m.evidence.firstWhere((e) => e.label == 'Cylinders over the limit').value, '2, 4');
    expect(r.drive, DriveAdvice.gently);
    expect(r.findings.first.severity, Severity.high);
    expect(r.findings.any((f) => f.id == 'readiness_incomplete'), isTrue);
  });

  test('weak charging is detected with the engine running', () async {
    final r = await scanAndAnalyse(Scenarios.weakCharging());
    final f = r.findings.single;
    expect(f.id, 'charging_low');
    expect(f.evidence.first.value, '12.10 V');
  });

  test('unknown code is never given an invented meaning', () async {
    final r = await scanAndAnalyse(Scenarios.legacyIso9141());
    final f = r.findings.firstWhere((f) => f.id == 'dtc_P0420');
    expect(f.title, 'P0420: meaning not in the installed library');
    expect(f.explanation, contains('cannot be rated'));
  });

  test('missing data is reported as not checked, never assumed', () {
    final r = analyzeHealth(const HealthInput());
    expect(r.findings, isEmpty);
    expect(r.notChecked, hasLength(5));
    expect(r.summary, contains('no problems were found in the data the vehicle reported'));
  });

  test('overheating is critical and says stop', () {
    final r = analyzeHealth(HealthInput(live: {0x05: [pv(121)], 0x0C: [pv(800)]}));
    expect(r.findings.first.id, 'coolant_overheat');
    expect(r.drive, DriveAdvice.stop);
  });

  test('engine-off battery thresholds use the adapter voltage', () {
    expect(analyzeHealth(HealthInput(live: {0x0C: [pv(0)]}, adapterVoltage: 11.6)).findings.single.id, 'battery_discharged');
    expect(analyzeHealth(HealthInput(live: {0x0C: [pv(0)]}, adapterVoltage: 12.0)).findings.single.id, 'battery_low');
    expect(analyzeHealth(HealthInput(live: {0x0C: [pv(0)]}, adapterVoltage: 12.6)).findings, isEmpty);
  });

  test('trims are not judged with the engine off', () {
    final r = analyzeHealth(HealthInput(live: {0x0C: [pv(0)], 0x06: [pv(30)], 0x07: [pv(20)]}));
    expect(r.findings.where((f) => f.id.startsWith('fuel_trim')), isEmpty);
    expect(r.notChecked, contains('Fuel trims: the engine was not running'));
  });
}
