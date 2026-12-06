import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obd_health/obd_health.dart';

import '../state/connection.dart';
import '../state/health.dart';
import '../state/scan.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

StatusLevel severityLevel(Severity? s) => switch (s) {
      Severity.critical || Severity.high => StatusLevel.critical,
      Severity.medium => StatusLevel.warning,
      Severity.low => StatusLevel.info,
      Severity.informational => StatusLevel.idle,
      null => StatusLevel.ok,
    };

class HealthScreen extends ConsumerWidget {
  const HealthScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conn = ref.watch(connectionProvider);
    final scan = ref.watch(scanProvider);
    final report = ref.watch(healthProvider);
    final result = scan.result;
    if (result == null) {
      if (!conn.isReady) {
        return SectionPage(title: 'Vehicle Health', children: [NotConnectedCard(onConnect: () => context.go('/connect'))]);
      }
      return SectionPage(title: 'Vehicle Health', simulated: conn.simulated, children: [
        InfoCard(
          title: 'Scan the vehicle first',
          icon: Icons.monitor_heart_outlined,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('The health assessment is built from a scan. A full scan includes the sensor readings that most checks need.',
                style: TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 12),
            if (scan.running)
              Text(scan.step ?? 'Scanning...')
            else
              FilledButton.icon(
                onPressed: () => ref.read(scanProvider.notifier).run(full: true),
                icon: const Icon(Icons.manage_search),
                label: const Text('Run full scan'),
              ),
          ]),
        ),
      ]);
    }
    final r = report.value;
    return SectionPage(
      title: 'Vehicle Health',
      simulated: result.simulated,
      actions: [
        if (!scan.running)
          OutlinedButton.icon(
            onPressed: conn.isReady ? () => ref.read(scanProvider.notifier).run(full: true) : null,
            icon: const Icon(Icons.refresh),
            label: const Text('Scan again'),
          ),
      ],
      children: [
        if (report.hasError) InfoCard(title: 'Analysis failed', icon: Icons.error_outline, child: Text('${report.error}')),
        if (r == null && !report.hasError) const LinearProgressIndicator(),
        if (r != null) ...[
          _OverallCard(r, quick: !result.full),
          _DriveCard(r),
          for (final f in r.findings) FindingCard(f),
          if (r.notChecked.isNotEmpty)
            InfoCard(
              title: 'Not checked',
              icon: Icons.help_outline,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('These checks did not run because the data was missing. Nothing was assumed in their place.',
                    style: TextStyle(color: AppColors.textSecondary)),
                const SizedBox(height: 8),
                for (final n in r.notChecked) Text('•  $n'),
              ]),
            ),
        ],
      ],
    );
  }
}

class _OverallCard extends StatelessWidget {
  const _OverallCard(this.r, {required this.quick});
  final HealthReport r;
  final bool quick;
  @override
  Widget build(BuildContext context) => InfoCard(
        title: 'Overall assessment',
        icon: Icons.monitor_heart_outlined,
        trailing: StatusPill(r.worst == null ? 'No problems found' : 'Worst: ${r.worst!.label}', severityLevel(r.worst)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(r.summary, style: const TextStyle(fontSize: 15)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final s in Severity.values)
              if (r.count(s) > 0) StatusPill('${r.count(s)} ${s.label.toLowerCase()}', severityLevel(s)),
          ]),
          const SizedBox(height: 8),
          Text(
            'This is a suggestion from fixed rules applied to the data the vehicle reported. It is not a confirmed diagnosis; '
            'a qualified technician should confirm any fault before parts are replaced.'
            '${quick ? ' This was a quick scan without sensor readings, so several checks could not run.' : ''}',
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ]),
      );
}

class _DriveCard extends StatelessWidget {
  const _DriveCard(this.r);
  final HealthReport r;
  @override
  Widget build(BuildContext context) {
    final d = r.drive;
    final level = switch (d) {
      DriveAdvice.stop => StatusLevel.critical,
      DriveAdvice.gently => StatusLevel.warning,
      DriveAdvice.bookCheck => StatusLevel.info,
      DriveAdvice.noRestriction => StatusLevel.ok,
    };
    return InfoCard(
      title: 'Can it be driven to a repair facility?',
      icon: Icons.directions_car,
      trailing: StatusPill(d.title, level),
      child: Text(d.detail),
    );
  }
}

class FindingCard extends StatelessWidget {
  const FindingCard(this.f, {super.key});
  final Finding f;
  @override
  Widget build(BuildContext context) => InfoCard(
        title: f.title,
        icon: Icons.label_important_outline,
        trailing: StatusPill(f.severity.label, severityLevel(f.severity)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(f.explanation),
          if (f.evidence.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Based on', style: TextStyle(fontWeight: FontWeight.w600)),
            KeyValueList([for (final e in f.evidence) (e.label, e.value)]),
          ],
          const SizedBox(height: 8),
          Text(f.advice, style: const TextStyle(color: AppColors.textSecondary)),
        ]),
      );
}
