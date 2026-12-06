/// Advanced read-only diagnostics: on-board test results (Modes 05 and 06)
/// and UDS module reads (services 0x19 and 0x22).
library;

import 'package:obd_decoders/obd_decoders.dart';
import 'package:obd_protocols/obd_protocols.dart';

import 'session.dart';
import 'uds_target.dart';

/// Mode 06 results per module.
class MonitorReport {
  MonitorReport({required this.can, this.byEcu = const {}, this.legacy = const {}});

  /// True for the CAN record format (scaled values with min and max).
  final bool can;
  final Map<String, List<MonitorTest>> byEcu;

  /// Pre-CAN results (raw values, one limit each).
  final Map<String, List<LegacyMonitorTest>> legacy;

  bool get isEmpty => byEcu.values.every((l) => l.isEmpty) && legacy.values.every((l) => l.isEmpty);
  int get failed =>
      byEcu.values.expand((l) => l).where((t) => t.outcome == TestOutcome.fail).length +
      legacy.values.expand((l) => l).where((t) => t.outcome == TestOutcome.fail).length;
  int get total => byEcu.values.fold(0, (a, l) => a + l.length) + legacy.values.fold(0, (a, l) => a + l.length);
}

/// Identification and fault codes read from one module over UDS.
class ModuleReport {
  ModuleReport({required this.target, this.dtcs, this.dids = const {}, this.dtcError, this.notes = const []});
  final UdsTarget target;

  /// Null when the module refused or did not answer the DTC request.
  final List<UdsDtc>? dtcs;
  final String? dtcError;

  /// Raw DID values that the module returned.
  final Map<int, List<int>> dids;
  final List<String> notes;
}

extension AdvancedDiagnostics on ObdSession {
  /// Reads every supported Mode 06 test. Nothing is assumed for monitors
  /// the vehicle does not report.
  Future<MonitorReport> readMonitorTests() async {
    final supported = await _supported(0x06);
    final ids = {for (final s in supported.values) ...s}.where((m) => m % 0x20 != 0).toList()..sort();
    if (protocol.isCan) {
      final byEcu = <String, List<MonitorTest>>{};
      for (final mid in ids) {
        for (final r in await request(ObdRequest(0x06, [mid]), allowEmpty: true, timeout: const Duration(seconds: 3))) {
          byEcu.putIfAbsent(r.ecu, () => []).addAll(decodeMode06Can(r.payload));
        }
      }
      return MonitorReport(can: true, byEcu: byEcu);
    }
    final legacy = <String, List<LegacyMonitorTest>>{};
    for (final tid in ids) {
      for (final r in await request(ObdRequest(0x06, [tid]), allowEmpty: true)) {
        final t = decodeMode06Legacy(r.payload);
        if (t != null) legacy.putIfAbsent(r.ecu, () => []).add(t);
      }
    }
    return MonitorReport(can: false, legacy: legacy);
  }

  /// Supported-id bitmaps for a service that uses 0x00, 0x20, ... queries.
  Future<Map<String, Set<int>>> _supported(int service) async {
    final out = <String, Set<int>>{};
    var base = 0x00;
    while (base <= 0xE0) {
      final replies = await request(ObdRequest(service, [base]), allowEmpty: true);
      var more = false;
      for (final r in replies) {
        // CAN: 00 + 4 bytes. Some pre-CAN replies carry an extra byte
        // before the bitmap; the bitmap is always the last 4 bytes.
        if (r.payload.length < 5) continue;
        final ids = decodeSupportedBitmap(base, r.payload.sublist(r.payload.length - 4));
        out.putIfAbsent(r.ecu, () => <int>{}).addAll(ids);
        if (ids.contains(base + 0x20)) more = true;
      }
      if (!more) break;
      base += 0x20;
    }
    return out;
  }

  /// Mode 05 oxygen sensor tests. Only pre-CAN vehicles answer Mode 05;
  /// CAN vehicles report the same tests through Mode 06.
  ///
  /// Sensors come from PID 13 (oxygen sensors present). A sensor that
  /// answers neither test 01 nor test 07 is skipped.
  Future<List<O2SensorTest>> readO2SensorTests() async {
    if (protocol.isCan) return const [];
    final present = await request(const ObdRequest(0x01, [0x13]), allowEmpty: true);
    if (present.isEmpty || present.first.payload.length < 2) return const [];
    final bits = present.first.payload[1];
    final sensors = [
      for (var i = 0; i < 8; i++)
        if (bits & (1 << i) != 0) i + 1
    ];
    final out = <O2SensorTest>[];
    const t = Duration(milliseconds: 1500);
    for (final sensor in sensors) {
      Future<O2SensorTest?> one(int tid) async {
        final r = await request(ObdRequest(0x05, [tid, sensor]), allowEmpty: true, timeout: t);
        for (final e in r) {
          final v = decodeMode05(e.payload);
          if (v != null && v.sensor == sensor) return v;
        }
        return null;
      }

      final first = await one(0x01) ?? await one(0x07);
      if (first == null) continue;
      for (var tid = 0x01; tid <= 0x0A; tid++) {
        final v = tid == first.tid ? first : await one(tid);
        if (v != null) out.add(v);
      }
    }
    return out;
  }

  /// Reads a module's fault codes (UDS 19 02, all status bits) and the
  /// standard identification DIDs plus [extraDids]. Read-only: no session
  /// change, no security access.
  Future<ModuleReport> readModule(UdsTarget target, {Map<int, String> extraDids = const {}}) {
    return withPhysicalAddressing(target, () async {
      List<EcuReply> fromTarget(List<EcuReply> rs) => rs.where((r) => r.ecu == target.source).toList();
      List<UdsDtc>? dtcs;
      String? dtcError;
      final notes = <String>[];
      try {
        final r = fromTarget(
            await request(const ObdRequest(udsReadDtcInformation, [0x02, 0xFF]), allowEmpty: true, timeout: const Duration(seconds: 3)));
        if (r.isEmpty) {
          dtcError = 'The module did not answer the fault code request (UDS 19 02). It may not support UDS, '
              'or it may only answer in a diagnostic session this app does not open.';
        } else {
          dtcs = decodeUdsDtcs(r.first.payload);
        }
      } on ObdException catch (e) {
        dtcError = e.message;
      }
      final dids = <int, List<int>>{};
      for (final did in {...standardDids.keys, ...extraDids.keys}) {
        try {
          final r = fromTarget(await request(ObdRequest(udsReadDataByIdentifier, [did >> 8, did & 0xFF]),
              allowEmpty: true, timeout: const Duration(seconds: 2)));
          if (r.isNotEmpty && r.first.payload.length > 2) dids[did] = r.first.payload.sublist(2);
        } on ObdException catch (e) {
          notes.add('DID ${did.toRadixString(16).toUpperCase()}: ${e.message}');
        }
      }
      return ModuleReport(target: target, dtcs: dtcs, dtcError: dtcError, dids: dids, notes: notes);
    });
  }

  /// The emissions modules found at connect time, as UDS targets.
  List<UdsTarget> obdModules({Map<String, String> names = const {}}) => [
        for (final e in ecus)
          if (UdsTarget.fromObdSource(e, name: names[e]) case final t?) t,
      ];
}
