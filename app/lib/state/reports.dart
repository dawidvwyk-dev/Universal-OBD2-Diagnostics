import 'package:diag_store/diag_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:obd_decoders/obd_decoders.dart';
import 'package:obd_report/obd_report.dart';

import 'storage.dart';

/// Saved scans, newest first. Simulated scans are included only when asked.
final reportScansProvider = StreamProvider.family<List<Scan>, bool>((ref, includeSimulated) async* {
  final repo = await ref.watch(repositoryProvider.future);
  yield* repo.watchScans(includeSimulated: includeSimulated);
});

/// Builds the report for a saved scan from the encrypted history.
final reportProvider = FutureProvider.family<DiagnosticReport?, int>((ref, scanId) async {
  final repo = await ref.watch(repositoryProvider.future);
  await ref.watch(dtcLibraryProvider.future);
  final scan = await repo.loadScan(scanId);
  if (scan == null) return null;
  final make = scan.vin == null ? null : manufacturerFromVin(scan.vin!);
  String? vehicleName;
  if (scan.vin != null && !scan.simulated) vehicleName = (await repo.vehicleByVin(scan.vin!))?.name;
  return DiagnosticReport.build(
    scan,
    vehicleName: vehicleName,
    lookup: (code) async {
      final d = await repo.lookupDtc(code, manufacturer: make);
      if (d == null) return null;
      return CodeInfo(description: d.description, severity: d.severity, verified: d.confidence == 'verified', manufacturer: d.manufacturer);
    },
  );
});
