import 'package:obd_decoders/obd_decoders.dart';
import 'package:test/test.dart';

void main() {
  group('Dtc', () {
    test('decodes the four systems from raw bytes', () {
      expect(Dtc.fromBytes(0x01, 0x71).code, 'P0171');
      expect(Dtc.fromBytes(0x43, 0x00).code, 'C0300');
      expect(Dtc.fromBytes(0x80, 0x01).code, 'B0001');
      expect(Dtc.fromBytes(0xC1, 0x00).code, 'U0100');
      expect(Dtc.fromBytes(0x3F, 0xFF).code, 'P3FFF');
    });

    test('round-trips through bytes', () {
      for (final c in ['P0171', 'P2BAF', 'C1234', 'B2AAA', 'U3000']) {
        final b = Dtc.parse(c).toBytes();
        expect(Dtc.fromBytes(b[0], b[1]).code, c);
      }
    });

    test('rejects malformed codes', () {
      expect(() => Dtc.parse('P4000'), throwsFormatException);
      expect(() => Dtc.parse('X0100'), throwsFormatException);
      expect(Dtc.isValid('p0300'), isTrue);
    });

    test('classifies generic and manufacturer ranges', () {
      expect(Dtc.parse('P0171').origin, DtcOrigin.generic);
      expect(Dtc.parse('P1234').origin, DtcOrigin.manufacturer);
      expect(Dtc.parse('P2096').origin, DtcOrigin.generic);
      expect(Dtc.parse('P3000').origin, DtcOrigin.manufacturer);
      expect(Dtc.parse('P3400').origin, DtcOrigin.generic);
      expect(Dtc.parse('U0100').origin, DtcOrigin.generic);
      expect(Dtc.parse('U1100').origin, DtcOrigin.manufacturer);
      expect(Dtc.parse('B1000').origin, DtcOrigin.manufacturer);
    });

    test('decodes CAN payload with count byte', () {
      final codes = decodeDtcPayload([0x02, 0x01, 0x71, 0x03, 0x00],
          hasCountByte: true);
      expect(codes.map((c) => c.code), ['P0171', 'P0300']);
    });

    test('decodes legacy payload and drops padding', () {
      final codes = decodeDtcPayload([0x01, 0x71, 0x00, 0x00, 0x00, 0x00],
          hasCountByte: false);
      expect(codes.map((c) => c.code), ['P0171']);
    });

    test('no codes on CAN', () {
      expect(decodeDtcPayload([0x00], hasCountByte: true), isEmpty);
    });
  });

  group('PIDs', () {
    test('engine speed', () {
      expect(decodePid(0x0C, [0x1A, 0xF8])!.single.value, 1726);
    });
    test('coolant and IAT offset by 40', () {
      expect(decodePid(0x05, [0x7B])!.single.value, 83);
      expect(decodePid(0x0F, [0x00])!.single.value, -40);
    });
    test('fuel trims are signed percentages', () {
      expect(decodePid(0x06, [0x80])!.single.value, 0);
      expect(decodePid(0x07, [0x00])!.single.value, -100);
      expect(decodePid(0x06, [0x8A])!.single.value, closeTo(7.8125, 1e-9));
    });
    test('MAF and module voltage', () {
      expect(decodePid(0x10, [0x01, 0xF4])!.single.value, 5.0);
      expect(decodePid(0x42, [0x37, 0x6E])!.single.value, closeTo(14.19, 1e-9));
    });
    test('narrow O2 sensor yields voltage and trim, 0xFF trim unused', () {
      final v = decodePid(0x14, [0x5A, 0xFF])!;
      expect(v[0].value, 0.45);
      expect(v[1].value, isNull);
    });
    test('evap pressure is signed', () {
      expect(decodePid(0x32, [0xFF, 0xFC])!.single.value, -1);
    });
    test('catalyst temperature', () {
      expect(decodePid(0x3C, [0x11, 0x94])!.single.value, closeTo(410.0, 1e-9));
      expect(mode01Pids[0x3D]!.name, contains('B2S1'));
    });
    test('unknown PID and short payload return null', () {
      expect(decodePid(0x7C, [0x00, 0x00, 0x00]), isNull);
      expect(decodePid(0x0C, [0x1A]), isNull);
    });
    test('fuel type enumeration', () {
      expect(decodePid(0x51, [0x04])!.single.text, 'Diesel');
    });
    test('supported bitmap', () {
      expect(decodeSupportedBitmap(0x00, [0xBE, 0x1F, 0xA8, 0x13]), [
        0x01, 0x03, 0x04, 0x05, 0x06, 0x07, 0x0C, 0x0D, 0x0E, 0x0F, 0x10,
        0x11, 0x13, 0x15, 0x1C, 0x1F, 0x20,
      ]);
      expect(decodeSupportedBitmap(0x20, [0x80, 0, 0, 0x01]), [0x21, 0x40]);
    });
  });

  group('Readiness', () {
    test('spark ignition', () {
      final r = decodeReadiness([0x81, 0x07, 0x65, 0x04]);
      expect(r.milOn, isTrue);
      expect(r.dtcCount, 1);
      expect(r.compressionIgnition, isFalse);
      expect(r.supported.map((m) => m.key), [
        'misfire', 'fuel_system', 'components', 'catalyst', 'evap',
        'o2_sensor', 'o2_heater',
      ]);
      expect(r.incomplete.map((m) => m.key), ['evap']);
    });
    test('compression ignition uses diesel monitors', () {
      final r = decodeReadiness([0x00, 0x0F, 0xC0, 0x40]);
      expect(r.compressionIgnition, isTrue);
      expect(r.supported.map((m) => m.key),
          containsAll(['pm_filter', 'egr_vvt']));
      expect(r.incomplete.single.key, 'pm_filter');
    });
  });

  group('VIN', () {
    test('check digit', () {
      expect(isVinCheckDigitValid('1M8GDM9AXKP042788'), isTrue);
      expect(isVinCheckDigitValid('1M8GDM9A1KP042788'), isFalse);
    });
    test('extracts from CAN payload with count byte', () {
      final vin = 'WVWZZZ1KZAW123456';
      expect(extractVin([0x01, ...vin.codeUnits]), vin);
    });
    test('extracts from legacy 5-message payload with padding', () {
      final vin = '1M8GDM9AXKP042788';
      final padded = [0, 0, 0, ...vin.codeUnits];
      final payload = <int>[];
      for (var i = 0; i < 5; i++) {
        payload
          ..add(i + 1)
          ..addAll(padded.sublist(i * 4, i * 4 + 4));
      }
      expect(extractVin(payload), vin);
    });
    test('rejects too-short data', () {
      expect(extractVin('ABC'.codeUnits), isNull);
    });
    test('model year candidates', () {
      expect(vinModelYearCandidates('1M8GDM9AXKP042788', maxYear: 2026),
          [2019, 1989]);
    });
    test('manufacturer lookup never guesses', () {
      expect(manufacturerFromVin('WVWZZZ1KZAW123456'), 'Volkswagen');
      expect(manufacturerFromVin('XXX00000000000000'), isNull);
    });
  });

  group('Units', () {
    test('conversions', () {
      expect(convert(100, ObdUnit.celsius, ObdUnit.fahrenheit), 212);
      expect(convert(100, ObdUnit.kmh, ObdUnit.mph), closeTo(62.137, 1e-3));
      expect(convert(1, ObdUnit.volts, ObdUnit.kpa), isNull);
    });
  });

  group('more Mode 01 PIDs', () {
    double v(int pid, List<int> d, [int i = 0]) => decodePid(pid, d)![i].value!;
    test('torque, odometer, pressures, temperatures', () {
      expect(v(0x61, [0x7D]), 0);
      expect(v(0x62, [0xAF]), 50);
      expect(v(0x63, [0x01, 0x90]), 400);
      expect(v(0x8E, [0x64]), -25);
      expect(v(0xA6, [0x00, 0x01, 0xE2, 0x40]), 12345.6);
      expect(v(0x53, [0x4E, 0x20]), 100);
      expect(v(0x54, [0xFF, 0x38]), -200);
      expect(v(0x55, [0x90, 0x80]), 12.5);
      expect(v(0x84, [0x64]), 60);
      expect(decodePid(0x63, [1, 0x90])![0].unit, ObdUnit.newtonMetres);
    });
    test('coolant sensors only where supported', () {
      final both = decodePid(0x67, [0x03, 0x82, 0x84])!;
      expect(both.map((e) => e.value), [90, 92]);
      final one = decodePid(0x67, [0x01, 0x82, 0x84])!;
      expect(one.single.key, 'coolant_temp_s1');
    });
    test('status PIDs', () {
      expect(decodePid(0x12, [0x04])!.single.text, 'From outside atmosphere or off');
      expect(decodePid(0x1D, [0x33])!.single.text, 'B1S1, B1S2, B3S1, B3S2');
      expect(decodePid(0x1E, [0x01])!.single.text, 'Active');
    });
    test('O2 sensor names follow the 2-bank or 4-bank layout', () {
      expect(decodePid(0x16, [0x5A, 0x80])!.first.name, 'O2 sensor B1S3 voltage');
      expect(decodePid(0x16, [0x5A, 0x80], o2FourBank: true)!.first.name, 'O2 sensor B2S1 voltage');
    });
    test('torque converts to lb-ft', () {
      expect(convert(100, ObdUnit.newtonMetres, ObdUnit.poundFeet), closeTo(73.756, 1e-3));
    });
  });

  group('Mode 09', () {
    test('CAN single message', () {
      final data = mode09Data(0x04, [
        [0x49, 0x04, 0x02, ...'CAL-ONE'.codeUnits, ...List.filled(9, 0), ...'CAL-TWO'.codeUnits, ...List.filled(9, 0)],
      ]);
      expect(decodeCalibrationIds(data), ['CAL-ONE', 'CAL-TWO']);
    });
    test('legacy messages are ordered by sequence number', () {
      final data = mode09Data(0x06, [
        [0x49, 0x06, 0x02, 0x55, 0x66, 0x77, 0x88],
        [0x49, 0x06, 0x01, 0x11, 0x22, 0x33, 0x44],
      ]);
      expect(decodeCvns(data), ['11223344', '55667788']);
    });
    test('ECU name and junk', () {
      expect(decodeEcuName([...'TCM-TransmissionCtl'.codeUnits, 0]), 'TCM-TransmissionCtl');
      expect(mode09Data(0x04, [
        [0x49, 0x02, 0x01, 1, 2, 3],
        [0x41, 0x04, 0x01, 1],
      ]), isEmpty);
    });
  });

  group('Mode 06', () {
    test('CAN records: scaling, signed limits and unknown UASIDs', () {
      final t = decodeMode06Can([
        0x01, 0x01, 0x0B, 0x01, 0xC2, 0x00, 0x00, 0x03, 0xE8, // 0.450 V in 0..1 V
        0x21, 0x80, 0x96, 0xFF, 0x9C, 0xFF, 0x38, 0x00, 0xC8, // -10.0 °C in -20..20
        0x3E, 0x90, 0x7B, 0x00, 0x10, 0x00, 0x00, 0x00, 0x0F, // unknown MID/UASID, fails
        0x22, // partial record ignored
      ]);
      expect(t, hasLength(3));
      expect(t[0].value, closeTo(0.45, 1e-9));
      expect(t[0].outcome, TestOutcome.pass);
      expect(t[1].value, closeTo(-10, 1e-9));
      expect(t[1].min, closeTo(-20, 1e-9));
      expect(t[1].outcome, TestOutcome.pass);
      expect(t[2].value, isNull);
      expect(t[2].monitorName, contains('not a standard monitor id'));
      expect(t[2].testName, 'Manufacturer test 0x90');
      expect(t[2].outcome, TestOutcome.fail);
    });

    test('supported-MID bitmap records are not tests', () {
      expect(decodeMode06Can([0x00, 0xC0, 0x00, 0x00, 0x01, 0, 0, 0, 0]), isEmpty);
    });

    test('monitor names', () {
      expect(obdMidName(0x06), 'Oxygen sensor monitor, bank 2 sensor 2');
      expect(obdMidName(0x45), 'Oxygen sensor heater monitor, bank 2 sensor 1');
      expect(obdMidName(0xA1), 'Misfire monitor, general data');
      expect(obdMidName(0xAD), 'Misfire, cylinder 12');
      expect(obdMidName(0xF0), isNull);
    });

    test('pre-CAN record limit type', () {
      final max = decodeMode06Legacy([0x01, 0x05, 0x00, 0x10, 0x00, 0x20])!;
      expect(max.limitIsMinimum, isFalse);
      expect(max.outcome, TestOutcome.pass);
      final min = decodeMode06Legacy([0x01, 0x85, 0x00, 0x10, 0x00, 0x20])!;
      expect(min.component, 5);
      expect(min.outcome, TestOutcome.fail);
    });
  });

  group('UDS', () {
    test('DTC records with status bits', () {
      final d = decodeUdsDtcs([0x02, 0xFF, 0x40, 0x35, 0x13, 0x09, 0x00, 0x00, 0x00, 0x00, 0xC1, 0x00, 0x00, 0x24]);
      expect(d.map((x) => x.display), ['C0035-13', 'U0100-00']);
      expect(d[0].status.testFailed, isTrue);
      expect(d[0].status.confirmed, isTrue);
      expect(d[0].genericFailureType, 'Circuit open');
      expect(d[1].status.labels, ['Pending', 'Failed since last clear']);
    });

    test('DID values as text or hex', () {
      expect(formatDidValue('AB12 '.codeUnits + [0, 0]), 'AB12');
      expect(formatDidValue([0x01, 0xFF]), '01 FF');
    });
  });
}
