import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:obd_decoders/obd_decoders.dart';
import 'package:obd_health/obd_health.dart';

import 'advanced.dart';
import 'connection.dart';
import 'scan.dart';
import 'storage.dart';

/// Health analysis of the latest scan, plus the Mode 06 results when they
/// were read on Advanced Diagnostics. Null until a scan has run.
final healthProvider = FutureProvider<HealthReport?>((ref) async {
  final scan = ref.watch(scanProvider.select((s) => s.result));
  if (scan == null) return null;
  final monitors = ref.watch(advancedProvider.select((a) => a.monitors.result));
  final make = ref.watch(connectionProvider.select((c) => c.identity?.manufacturer));
  final libraryReady = ref.watch(dtcLibraryProvider.future);
  final repoReady = ref.watch(repositoryProvider.future);
  await libraryReady;
  final repo = await repoReady;
  final dtcs = <HealthDtc>[];
  for (final (rep, st) in [(scan.stored, DtcStatus.stored), (scan.pending, DtcStatus.pending), (scan.permanent, DtcStatus.permanent)]) {
    if (rep == null) continue;
    for (final e in rep.byEcu.entries) {
      for (final d in e.value) {
        final def = await repo.lookupDtc(d.code, manufacturer: make);
        final name = scan.identity?.ecuNames[e.key];
        dtcs.add(HealthDtc(
          code: d.code,
          status: st,
          module: name == null ? e.key : '$name (${e.key})',
          description: def?.description,
          severity: def?.severity,
        ));
      }
    }
  }
  return analyzeHealth(HealthInput(
    dtcs: dtcs,
    readiness: scan.readiness,
    live: scan.snapshot,
    adapterVoltage: scan.voltage,
    monitors: monitors,
  ));
});
