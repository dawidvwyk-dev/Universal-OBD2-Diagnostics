import 'dart:convert';
import 'dart:typed_data';

import 'package:diag_store/diag_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obd_report/obd_report.dart';

import '../reports/output.dart';
import '../state/connection.dart';
import '../state/reports.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

String _date(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});
  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  bool? _includeSimulated;
  final _selected = <int>[];
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final conn = ref.watch(connectionProvider);
    final includeSim = _includeSimulated ?? conn.simulated;
    final scans = ref.watch(reportScansProvider(includeSim));
    final list = scans.value ?? const <Scan>[];
    _selected.removeWhere((id) => !list.any((s) => s.id == id));
    return SectionPage(
      title: 'Diagnostic Reports',
      children: [
        const Text(
          'Every scan is saved in the encrypted history. Choose a scan to export its report as PDF, CSV or JSON, or to print it. '
          'Tick two scans to compare them.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Include simulated scans'),
          subtitle: const Text('Reports from the simulator are marked SIMULATED on every page and in every file.'),
          value: includeSim,
          onChanged: (v) => setState(() => _includeSimulated = v),
        ),
        if (_selected.length == 2) _ComparisonCard(_selected[0], _selected[1], onExport: _exportComparison),
        if (scans.isLoading && list.isEmpty) const LinearProgressIndicator(),
        if (!scans.isLoading && list.isEmpty)
          const InfoCard(
            title: 'No saved scans yet',
            icon: Icons.description_outlined,
            child: Text('Run a quick or full scan. It is saved automatically and appears here.', style: TextStyle(color: AppColors.textSecondary)),
          ),
        for (final s in list)
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: _ScanRow(
                compact: isCompact(context),
                checkbox: Checkbox(
                  value: _selected.contains(s.id),
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      _selected.add(s.id);
                      if (_selected.length > 2) _selected.removeAt(0);
                    } else {
                      _selected.remove(s.id);
                    }
                  }),
                ),
                details: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text('${s.kind == 'full' ? 'Full' : 'Quick'} scan · ${_date(s.time)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (s.simulated) const StatusPill('SIMULATED', StatusLevel.info),
                  ]),
                  Text(s.vin ?? 'VIN not reported', style: const TextStyle(color: AppColors.textSecondary)),
                ]),
                buttons: _busy
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        TextButton.icon(onPressed: () => _export(s.id, 'pdf'), icon: const Icon(Icons.picture_as_pdf_outlined), label: const Text('PDF')),
                        IconButton(tooltip: 'Print', onPressed: () => _print(s.id), icon: const Icon(Icons.print_outlined)),
                        PopupMenuButton<String>(
                          tooltip: 'More formats',
                          onSelected: (f) => _export(s.id, f),
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'csv', child: Text('Export CSV')),
                            PopupMenuItem(value: 'json', child: Text('Export JSON')),
                          ],
                        ),
                      ]),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _run(Future<String?> Function() f) async {
    setState(() => _busy = true);
    String? msg;
    try {
      msg = await f();
    } catch (e) {
      msg = 'The report could not be created: $e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (msg != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<DiagnosticReport> _report(int id) async {
    final r = await ref.read(reportProvider(id).future);
    if (r == null) throw StateError('scan $id is no longer in the history');
    return r;
  }

  Future<void> _export(int id, String format) => _run(() async {
        final r = await _report(id);
        final out = ref.read(reportOutputProvider);
        final (Uint8List bytes, String mime) = switch (format) {
          'pdf' => (await buildReportPdf(r), 'application/pdf'),
          'csv' => (Uint8List.fromList(utf8.encode('﻿${r.toCsv()}')), 'text/csv'),
          _ => (Uint8List.fromList(utf8.encode(r.toJsonString())), 'application/json'),
        };
        return out.export(bytes, fileName: '${r.fileStem}.$format', mimeType: mime);
      });

  Future<void> _print(int id) => _run(() async {
        final r = await _report(id);
        await ref.read(reportOutputProvider).print(await buildReportPdf(r), name: r.fileStem);
        return null;
      });

  Future<void> _exportComparison(int a, int b, {required bool print}) => _run(() async {
        final ra = await _report(a), rb = await _report(b);
        final c = ra.scan.time.isAfter(rb.scan.time) ? ReportComparison(rb, ra) : ReportComparison(ra, rb);
        final pdf = await buildComparisonPdf(c);
        final name = '${c.newer.fileStem.replaceFirst('report', 'comparison')}.pdf';
        final out = ref.read(reportOutputProvider);
        if (print) {
          await out.print(pdf, name: name);
          return null;
        }
        return out.export(pdf, fileName: name, mimeType: 'application/pdf');
      });
}

class _ComparisonCard extends ConsumerWidget {
  const _ComparisonCard(this.a, this.b, {required this.onExport});
  final int a, b;
  final Future<void> Function(int a, int b, {required bool print}) onExport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ra = ref.watch(reportProvider(a)).value;
    final rb = ref.watch(reportProvider(b)).value;
    if (ra == null || rb == null) return const LinearProgressIndicator();
    final c = ra.scan.time.isAfter(rb.scan.time) ? ReportComparison(rb, ra) : ReportComparison(ra, rb);
    final sc = c.scans;
    String codes(Set<String> s) => s.isEmpty ? 'none' : (s.toList()..sort()).join(', ');
    return InfoCard(
      title: 'Comparison: ${_date(c.older.scan.time)} to ${_date(c.newer.scan.time)}',
      icon: Icons.compare_arrows,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (!c.sameVehicle)
          const Text('These scans do not report the same VIN, so they may be different vehicles.', style: TextStyle(color: AppColors.warning)),
        if (!c.sensorsComparable)
          const Text('One of these is a quick scan without sensor readings, so sensor-based findings are not compared.',
              style: TextStyle(color: AppColors.textSecondary)),
        if (c.mixesSimulated)
          const Text('One of these scans is simulated.', style: TextStyle(color: AppColors.warning)),
        KeyValueList([
          ('New codes', codes(sc.newCodes)),
          ('Codes gone', codes(sc.resolvedCodes)),
          ('Codes still present', codes(sc.persistingCodes)),
          ('New health findings', c.newFindings.isEmpty ? 'none' : c.newFindings.map((f) => f.title).join('; ')),
          ('Findings no longer present', c.resolvedFindings.isEmpty ? 'none' : c.resolvedFindings.map((f) => f.title).join('; ')),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          OutlinedButton.icon(onPressed: () => onExport(a, b, print: false), icon: const Icon(Icons.picture_as_pdf_outlined), label: const Text('Comparison PDF')),
          OutlinedButton.icon(onPressed: () => onExport(a, b, print: true), icon: const Icon(Icons.print_outlined), label: const Text('Print comparison')),
        ]),
      ]),
    );
  }
}

/// One saved scan: on phones the buttons sit under the details instead of
/// beside them.
class _ScanRow extends StatelessWidget {
  const _ScanRow({required this.compact, required this.checkbox, required this.details, required this.buttons});
  final bool compact;
  final Widget checkbox;
  final Widget details;
  final Widget buttons;

  @override
  Widget build(BuildContext context) {
    if (!compact) return Row(children: [checkbox, Expanded(child: details), buttons]);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      checkbox,
      Expanded(
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [details, const SizedBox(height: 4), buttons]),
        ),
      ),
    ]);
  }
}
