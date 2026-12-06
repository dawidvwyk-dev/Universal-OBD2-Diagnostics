/// Mode 05 oxygen sensor test results (pre-CAN vehicles only; CAN vehicles
/// report these through Mode 06).
library;

import 'mode06.dart' show standardTidName;

/// One Mode 05 result: test id, oxygen sensor number (1 = bank 1 sensor 1,
/// 2 = bank 1 sensor 2, ...), and the raw byte.
class O2SensorTest {
  O2SensorTest({required this.tid, required this.sensor, required this.raw});
  final int tid;
  final int sensor;
  final int raw;

  String get testName => standardTidName(0x01, tid) ?? (tid >= 0x80 ? 'Manufacturer test 0x${_h(tid)}' : 'Test 0x${_h(tid)}');

  /// Voltage tests are scaled at 0.005 V per bit. Time tests have no single
  /// scaling across vehicles, so they stay raw.
  bool get isVoltage => const {0x01, 0x02, 0x03, 0x04, 0x07, 0x08}.contains(tid);
  double? get volts => isVoltage ? raw * 0.005 : null;

  String get sensorLabel => 'Bank ${(sensor - 1) ~/ 4 + 1} sensor ${(sensor - 1) % 4 + 1}';
}

/// Parses a Mode 05 payload (bytes after 0x45): TID, sensor, value.
O2SensorTest? decodeMode05(List<int> payload) {
  if (payload.length < 3 || payload[0] == 0x00) return null;
  return O2SensorTest(tid: payload[0], sensor: payload[1], raw: payload[2]);
}

String _h(int v) => v.toRadixString(16).padLeft(2, '0').toUpperCase();
