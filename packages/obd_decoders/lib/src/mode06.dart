/// Mode 06 on-board monitoring test results (SAE J1979 / ISO 15031-5).
///
/// On CAN vehicles each record carries its own unit and scaling id (UASID),
/// a measured value and the minimum and maximum limits, so pass or fail is
/// computed from the vehicle's own numbers. Scaling is applied only for the
/// UASIDs in [uasScalings]; any other record is shown as a raw number and
/// says so. Names of monitors (OBDMIDs) and tests (TIDs) come from the
/// standard tables below; anything outside them is labelled by its hex id,
/// never given an invented name.
library;

/// Result of comparing a test value against its limits.
enum TestOutcome { pass, fail, unknown }

/// Unit and scaling for one standard UASID.
class UasScaling {
  const UasScaling(this.unit, this.factor, {this.offset = 0, this.signed = false});
  final String unit;
  final double factor;
  final double offset;
  final bool signed;

  double apply(int raw) => raw * factor + offset;
}

/// Standard unit and scaling ids. Ids not listed are shown unscaled.
const uasScalings = <int, UasScaling>{
  0x01: UasScaling('', 1),
  0x02: UasScaling('', 0.1),
  0x03: UasScaling('', 0.01),
  0x04: UasScaling('', 0.001),
  0x07: UasScaling('rpm', 0.25),
  0x09: UasScaling('km/h', 1),
  0x0A: UasScaling('mV', 0.122),
  0x0B: UasScaling('V', 0.001),
  0x0C: UasScaling('V', 0.01),
  0x0E: UasScaling('A', 0.001),
  0x10: UasScaling('ms', 1),
  0x11: UasScaling('ms', 100),
  0x12: UasScaling('s', 1),
  0x14: UasScaling('Ω', 1),
  0x16: UasScaling('°C', 0.1, offset: -40),
  0x1A: UasScaling('kPa', 1),
  0x24: UasScaling('counts', 1),
  0x25: UasScaling('km', 1),
  0x2F: UasScaling('%', 0.01),
  0x81: UasScaling('', 1, signed: true),
  0x82: UasScaling('', 0.1, signed: true),
  0x83: UasScaling('', 0.01, signed: true),
  0x84: UasScaling('', 0.001, signed: true),
  0x8A: UasScaling('mV', 0.122, signed: true),
  0x8B: UasScaling('V', 0.001, signed: true),
  0x8C: UasScaling('V', 0.01, signed: true),
  0x8E: UasScaling('A', 0.001, signed: true),
  0x90: UasScaling('ms', 1, signed: true),
  0x96: UasScaling('°C', 0.1, signed: true),
  0xAF: UasScaling('%', 0.01, signed: true),
};

/// Standard on-board monitor ids (OBDMIDs).
String? obdMidName(int mid) {
  const banks = ['1', '2', '3', '4'];
  if (mid >= 0x01 && mid <= 0x10) {
    final i = mid - 1;
    return 'Oxygen sensor monitor, bank ${banks[i ~/ 4]} sensor ${i % 4 + 1}';
  }
  if (mid >= 0x21 && mid <= 0x24) return 'Catalyst monitor, bank ${mid - 0x20}';
  if (mid >= 0x31 && mid <= 0x34) return 'EGR monitor, bank ${mid - 0x30}';
  if (mid >= 0x35 && mid <= 0x38) return 'Variable valve timing monitor, bank ${mid - 0x34}';
  if (mid >= 0x41 && mid <= 0x50) {
    final i = mid - 0x41;
    return 'Oxygen sensor heater monitor, bank ${banks[i ~/ 4]} sensor ${i % 4 + 1}';
  }
  if (mid >= 0x61 && mid <= 0x64) return 'Heated catalyst monitor, bank ${mid - 0x60}';
  if (mid >= 0x71 && mid <= 0x74) return 'Secondary air monitor ${mid - 0x70}';
  if (mid >= 0x81 && mid <= 0x84) return 'Fuel system monitor, bank ${mid - 0x80}';
  if (mid == 0xA1) return 'Misfire monitor, general data';
  if (mid >= 0xA2 && mid <= 0xAD) return 'Misfire, cylinder ${mid - 0xA1}';
  return switch (mid) {
    0x39 => 'EVAP monitor (0.150 inch leak)',
    0x3A => 'EVAP monitor (0.090 inch leak)',
    0x3B => 'EVAP monitor (0.040 inch leak)',
    0x3C => 'EVAP monitor (0.020 inch leak)',
    0x3D => 'Purge flow monitor',
    _ => null,
  };
}

/// Standard test ids. TIDs 0x80 and above are defined by the manufacturer.
String? standardTidName(int mid, int tid) {
  if (mid >= 0x01 && mid <= 0x10) {
    return switch (tid) {
      0x01 => 'Rich to lean sensor threshold voltage',
      0x02 => 'Lean to rich sensor threshold voltage',
      0x03 => 'Low sensor voltage for switch time',
      0x04 => 'High sensor voltage for switch time',
      0x05 => 'Rich to lean switch time',
      0x06 => 'Lean to rich switch time',
      0x07 => 'Minimum sensor voltage for test cycle',
      0x08 => 'Maximum sensor voltage for test cycle',
      0x09 => 'Time between sensor transitions',
      0x0A => 'Sensor period',
      _ => null,
    };
  }
  if (mid >= 0xA1 && mid <= 0xAD) {
    return switch (tid) {
      0x0B => 'Misfire count, average of last 10 driving cycles',
      0x0C => 'Misfire count, last or current driving cycle',
      _ => null,
    };
  }
  return null;
}

/// One CAN Mode 06 test record.
class MonitorTest {
  MonitorTest({
    required this.mid,
    required this.tid,
    required this.uasId,
    required this.rawValue,
    required this.rawMin,
    required this.rawMax,
  });

  final int mid;
  final int tid;
  final int uasId;
  final int rawValue;
  final int rawMin;
  final int rawMax;

  UasScaling? get scaling => uasScalings[uasId];

  /// UASIDs 0x80 and above are signed (two's complement).
  bool get isSigned => uasId >= 0x80;

  int _num(int raw) => isSigned && raw >= 0x8000 ? raw - 0x10000 : raw;

  String get monitorName => obdMidName(mid) ?? 'Monitor 0x${_h(mid)} (not a standard monitor id)';

  String get testName {
    final std = standardTidName(mid, tid);
    if (std != null) return std;
    if (tid >= 0x80) return 'Manufacturer test 0x${_h(tid)}';
    return 'Test 0x${_h(tid)}';
  }

  bool get manufacturerDefined => tid >= 0x80;

  TestOutcome get outcome {
    final v = _num(rawValue), lo = _num(rawMin), hi = _num(rawMax);
    if (lo > hi) return TestOutcome.unknown;
    return v >= lo && v <= hi ? TestOutcome.pass : TestOutcome.fail;
  }

  double? get value => scaling?.apply(_num(rawValue));
  double? get min => scaling?.apply(_num(rawMin));
  double? get max => scaling?.apply(_num(rawMax));
  String get unit => scaling?.unit ?? '';

  @override
  String toString() => 'MID ${_h(mid)} TID ${_h(tid)}: $rawValue [$rawMin..$rawMax] ${outcome.name}';
}

/// One pre-CAN Mode 06 record: a value and a single limit whose type is in
/// bit 7 of the component id. Scaling is manufacturer-defined, so values are
/// raw.
class LegacyMonitorTest {
  LegacyMonitorTest({required this.tid, required this.componentId, required this.rawValue, required this.rawLimit});
  final int tid;

  /// Component id with the limit-type bit removed.
  final int componentId;
  final int rawValue;
  final int rawLimit;

  bool get limitIsMinimum => (componentId & 0x80) != 0;
  int get component => componentId & 0x7F;

  TestOutcome get outcome => (limitIsMinimum ? rawValue >= rawLimit : rawValue <= rawLimit) ? TestOutcome.pass : TestOutcome.fail;

  String get testName => tid >= 0x80 ? 'Manufacturer test 0x${_h(tid)}' : 'Test 0x${_h(tid)}';
}

/// Parses a CAN Mode 06 response payload (bytes after 0x46). Each record is
/// MID, TID, UASID, value, min, max (9 bytes). Trailing bytes that do not
/// form a whole record are ignored.
List<MonitorTest> decodeMode06Can(List<int> payload) {
  final out = <MonitorTest>[];
  for (var i = 0; i + 9 <= payload.length; i += 9) {
    final r = payload.sublist(i, i + 9);
    if (r[0] % 0x20 == 0) continue; // supported-MID bitmap, not a test
    out.add(MonitorTest(
      mid: r[0],
      tid: r[1],
      uasId: r[2],
      rawValue: (r[3] << 8) | r[4],
      rawMin: (r[5] << 8) | r[6],
      rawMax: (r[7] << 8) | r[8],
    ));
  }
  return out;
}

/// Parses a pre-CAN Mode 06 frame payload (bytes after 0x46): TID, CID,
/// value (2), limit (2).
LegacyMonitorTest? decodeMode06Legacy(List<int> payload) {
  if (payload.length < 6 || payload[0] == 0x00) return null;
  return LegacyMonitorTest(
    tid: payload[0],
    componentId: payload[1],
    rawValue: (payload[2] << 8) | payload[3],
    rawLimit: (payload[4] << 8) | payload[5],
  );
}

String _h(int v) => v.toRadixString(16).padLeft(2, '0').toUpperCase();
