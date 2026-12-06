import 'package:obd_decoders/obd_decoders.dart';
import 'package:obd_engine/obd_engine.dart';
import 'package:obd_protocols/obd_protocols.dart';
import 'package:obd_sim/obd_sim.dart';
import 'package:test/test.dart';

Future<(ObdSession, ElmEmulator)> connected(VirtualVehicle v, [SimAdapterProfile p = SimAdapterProfile.genuineElm]) async {
  final e = ElmEmulator(vehicle: v, profile: p, clock: () => 0);
  final s = ObdSession(simulatorTransport(e));
  await s.connect();
  return (s, e);
}

void main() {
  group('Mode 06', () {
    test('CAN: every supported monitor is read and scaled', () async {
      final (s, _) = await connected(Scenarios.healthyCan());
      final r = await s.readMonitorTests();
      expect(r.can, isTrue);
      final tests = r.byEcu['7E8']!;
      expect(tests, hasLength(13));
      expect(r.failed, 0);
      final sw = tests.firstWhere((t) => t.mid == 0x01 && t.tid == 0x05);
      expect(sw.monitorName, 'Oxygen sensor monitor, bank 1 sensor 1');
      expect(sw.testName, 'Rich to lean switch time');
      expect(sw.value, 72);
      expect(sw.unit, 'ms');
      final mfr = tests.firstWhere((t) => t.mid == 0x01 && t.tid == 0x81);
      expect(mfr.testName, 'Manufacturer test 0x81');
      expect(mfr.value, closeTo(0.64, 1e-9));
      expect(mfr.unit, 'V');
      // The transmission module has no tests and is not given any.
      expect(r.byEcu.containsKey('7E9'), isFalse);
    });

    test('CAN: failing misfire counts are reported as failures', () async {
      final (s, _) = await connected(Scenarios.misfire());
      final r = await s.readMonitorTests();
      final failed = r.byEcu['7E8']!.where((t) => t.outcome == TestOutcome.fail).toList();
      expect(failed.map((t) => t.monitorName).toSet(), {'Misfire, cylinder 2', 'Misfire, cylinder 4'});
      expect(r.failed, 4);
    });

    test('pre-CAN: raw values with one limit each', () async {
      final (s, _) = await connected(Scenarios.legacyIso9141());
      final r = await s.readMonitorTests();
      expect(r.can, isFalse);
      final t = r.legacy['10']!;
      expect(t, hasLength(2));
      expect(t[0].outcome, TestOutcome.pass);
      expect(t[1].limitIsMinimum, isTrue);
      expect(t[1].outcome, TestOutcome.fail);
    });

    test('vehicle without Mode 06 gives an empty report', () async {
      final (s, _) = await connected(Scenarios.diesel29Bit());
      expect((await s.readMonitorTests()).isEmpty, isTrue);
    });
  });

  group('Mode 05', () {
    test('pre-CAN oxygen sensor tests for each fitted sensor', () async {
      final (s, _) = await connected(Scenarios.legacyIso9141());
      final r = await s.readO2SensorTests();
      final s1 = r.where((t) => t.sensor == 1).toList();
      expect(s1.map((t) => t.tid), [1, 2, 5, 6, 7, 8]);
      expect(s1.first.volts, closeTo(0.45, 1e-9));
      expect(s1.firstWhere((t) => t.tid == 5).volts, isNull); // time: raw only
      expect(r.where((t) => t.sensor == 2).map((t) => t.tid), [7, 8]);
    });

    test('CAN vehicles do not use Mode 05', () async {
      final (s, e) = await connected(Scenarios.healthyCan());
      final before = e.requestCount;
      expect(await s.readO2SensorTests(), isEmpty);
      expect(e.requestCount, before);
    });
  });

  group('UDS read-only', () {
    test('engine module: codes with status and identification', () async {
      final (s, _) = await connected(Scenarios.misfire());
      final m = s.obdModules().first;
      expect(m.requestHex, '7E0');
      final r = await s.readModule(m);
      expect(r.dtcs!.map((d) => d.display), ['P0300-00', 'P0302-00', 'P0304-00']);
      final p0304 = r.dtcs!.firstWhere((d) => d.code.code == 'P0304');
      expect(p0304.status.pending, isTrue);
      expect(p0304.status.confirmed, isFalse);
      expect(formatDidValue(r.dids[0xF190]!), Scenarios.testVin);
      expect(formatDidValue(r.dids[0xF189]!), '01 02 03');
      expect(r.dids.containsKey(0xF18C), isFalse); // not offered, not invented
    });

    test('functional addressing is restored afterwards', () async {
      final (s, _) = await connected(Scenarios.healthyCan());
      await s.readModule(s.obdModules().first);
      final ids = await s.request(const ObdRequest(0x01, [0x00]));
      expect(ids.map((r) => r.ecu).toSet(), {'7E8', '7E9'});
    });

    test('module that only answers physically addressed requests', () async {
      final (s, _) = await connected(Scenarios.extraModule());
      expect(s.ecus, ['7E8', '7E9']);
      const abs = UdsTarget(name: 'ABS', requestId: 0x760, responseId: 0x768);
      final r = await s.readModule(abs);
      expect(r.dtcs!.map((d) => d.display), ['C0035-13', 'U0100-00']);
      expect(r.dtcs!.first.genericFailureType, 'Circuit open');
      expect(formatDidValue(r.dids[0xF197]!), 'SIM ABS');
    });

    test('29-bit CAN addressing', () async {
      final (s, _) = await connected(Scenarios.diesel29Bit());
      final m = s.obdModules().single;
      expect(m.requestHex, '18DA10F1');
      final r = await s.readModule(m);
      expect(r.dtcs, isEmpty);
      expect(formatDidValue(r.dids[0xF190]!), 'WF0XXXTTGXKA12345');
    });

    test('module without UDS reports why', () async {
      final (s, _) = await connected(Scenarios.healthyCan());
      final r = await s.readModule(s.obdModules()[1]);
      expect(r.dtcs, isNull);
      expect(r.dtcError, contains('did not answer'));
    });

    test('pre-CAN vehicles cannot be module-addressed', () async {
      final (s, _) = await connected(Scenarios.legacyIso9141());
      const t = UdsTarget(name: 'ECM', requestId: 0x7E0, responseId: 0x7E8);
      await expectLater(s.readModule(t), throwsA(isA<ObdException>()));
    });

    test('non-standard address pair needs adapter flow control', () async {
      final (s, _) = await connected(Scenarios.extraModule(), SimAdapterProfile.cloneV15);
      const t = UdsTarget(name: 'X', requestId: 0x713, responseId: 0x77D);
      await expectLater(s.readModule(t), throwsA(isA<ObdException>()));
    });
  });

  group('read-only allowlist', () {
    for (final req in const [
      ObdRequest(0x14, [0xFF, 0xFF, 0xFF]), // UDS clear DTCs
      ObdRequest(0x2E, [0xF1, 0x90, 0x41]), // write DID
      ObdRequest(0x31, [0x01, 0x02, 0x03]), // routine control
      ObdRequest(0x10, [0x03]), // session change
      ObdRequest(0x27, [0x01]), // security access
      ObdRequest(0x11, [0x01]), // ECU reset
      ObdRequest(0x34, [0x00]), // request download
      ObdRequest(0x19, [0x82, 0xFF]), // reporting sub-function with bit 7
      ObdRequest(0x19, [0x05]), // not in the reporting list
    ]) {
      test('${req.toHex()} is never sent', () async {
        final (s, e) = await connected(Scenarios.healthyCan());
        final before = e.requestCount;
        await expectLater(s.request(req), throwsA(isA<SafetyException>()));
        expect(e.requestCount, before);
      });
    }

    test('a write permit does not unlock UDS writes', () async {
      final (s, _) = await connected(Scenarios.healthyCan());
      final p = s.gate.authorize(WriteAction.clearDtcs, vin: null, userConfirmed: true);
      await expectLater(s.request(const ObdRequest(0x14, [0xFF, 0xFF, 0xFF]), permit: p), throwsA(isA<SafetyException>()));
    });

    test('reads are allowed', () {
      expect(isReadOnlyRequest(const ObdRequest(0x22, [0xF1, 0x90])), isTrue);
      expect(isReadOnlyRequest(const ObdRequest(0x19, [0x02, 0xFF])), isTrue);
      expect(isReadOnlyRequest(const ObdRequest(0x06, [0x00])), isTrue);
      expect(isReadOnlyRequest(const ObdRequest(0x04)), isFalse);
    });
  });

  group('manufacturer profiles', () {
    const valid = '''
{"format":1,"id":"test","name":"Test fixture","wmis":["ZZZ"],
 "verified":{"source":"unit test fixture","date":"2026-12-06"},
 "modules":[{"name":"ABS","bus":"can11","requestId":"760","responseId":"768","dids":{"F1A0":"Coding"}}]}''';

    test('valid profile parses', () {
      final p = parseManufacturerProfile(valid);
      expect(p.appliesTo('ZZZ12345678901234'), isTrue);
      expect(p.appliesTo('WVW12345678901234'), isFalse);
      expect(p.modules.single.target.requestId, 0x760);
      expect(p.modules.single.dids[0xF1A0], 'Coding');
    });

    test('unverified profile is rejected', () {
      expect(() => parseManufacturerProfile(valid.replaceAll('"verified":{"source":"unit test fixture","date":"2026-12-06"},', '')),
          throwsA(isA<ProfileFormatException>()));
    });

    test('profiles cannot add services', () {
      expect(() => parseManufacturerProfile(valid.replaceFirst('"format":1,', '"format":1,"services":["2E"],')),
          throwsA(isA<ProfileFormatException>()));
    });

    test('bad ids are rejected', () {
      expect(() => parseManufacturerProfile(valid.replaceFirst('"760"', '"7DF"')), throwsA(isA<ProfileFormatException>()));
      expect(() => parseManufacturerProfile(valid.replaceFirst('"768"', '"9999"')), throwsA(isA<ProfileFormatException>()));
    });
  });
}
