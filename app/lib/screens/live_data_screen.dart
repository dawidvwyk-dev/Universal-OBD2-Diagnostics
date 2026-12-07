import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obd_decoders/obd_decoders.dart';

import '../state/connection.dart';
import '../state/live.dart';
import '../state/settings.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/gauges.dart';
import '../widgets/value_format.dart';

class LiveDataScreen extends ConsumerStatefulWidget {
  const LiveDataScreen({super.key});
  @override
  ConsumerState<LiveDataScreen> createState() => _LiveDataScreenState();
}

enum LiveView { digital, gauges, graphs }

class _LiveDataScreenState extends ConsumerState<LiveDataScreen> {
  LiveView _view = LiveView.digital;
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final conn = ref.watch(connectionProvider);
    final live = ref.watch(liveProvider);
    final settings = ref.watch(settingsProvider);
    if (!conn.isReady) {
      return SectionPage(title: 'Live Data', children: [NotConnectedCard(onConnect: () => context.go('/connect'))]);
    }
    final s = conn.session!;
    final available = s.supportedPids.values.expand((e) => e).toSet().where((p) => mode01Pids[p]?.isLiveValue ?? false).toList()..sort();
    final ctl = ref.read(liveProvider.notifier);
    return SectionPage(
      title: 'Live Data',
      simulated: conn.simulated,
      actions: [
        SegmentedButton<LiveView>(
          // Phones show the labels without icons so all three fit.
          showSelectedIcon: !isCompact(context),
          segments: [
            ButtonSegment(value: LiveView.digital, icon: isCompact(context) ? null : const Icon(Icons.pin_outlined), label: const Text('Digital')),
            ButtonSegment(value: LiveView.gauges, icon: isCompact(context) ? null : const Icon(Icons.speed), label: const Text('Gauges')),
            ButtonSegment(value: LiveView.graphs, icon: isCompact(context) ? null : const Icon(Icons.show_chart), label: const Text('Graphs')),
          ],
          selected: {_view},
          onSelectionChanged: (v) => setState(() => _view = v.first),
        ),
        const SizedBox(width: 8),
        live.running
            ? FilledButton.icon(onPressed: ctl.stop, icon: const Icon(Icons.pause), label: const Text('Pause'))
            : FilledButton.icon(onPressed: ctl.start, icon: const Icon(Icons.play_arrow), label: const Text('Start')),
      ],
      children: [
        InfoCard(
          title: 'Sensors this vehicle supports (${available.length})',
          icon: Icons.tune,
          trailing: Text(live.running ? '${live.updatesPerSecond.toStringAsFixed(1)} updates/s · every ${settings.refreshMs} ms' : 'Paused',
              style: const TextStyle(color: AppColors.textSecondary)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(
                width: 260,
                child: TextField(
                  key: const Key('sensor-filter'),
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Find a sensor', isDense: true),
                  onChanged: (v) => setState(() => _filter = v.trim().toLowerCase()),
                ),
              ),
              Text('${live.selected.where(available.contains).length} selected', style: const TextStyle(color: AppColors.textSecondary)),
              if (live.selected.isNotEmpty) TextButton(onPressed: ctl.clearSelection, child: const Text('Clear selection')),
            ]),
            const SizedBox(height: 8),
            for (final cat in PidCategory.values)
              if (available.any((p) => mode01Pids[p]!.category == cat && _matches(p))) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 4),
                  child: Text(_categoryName(cat), style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final p in available.where((p) => mode01Pids[p]!.category == cat && _matches(p)))
                    FilterChip(
                      label: Text(mode01Pids[p]!.name),
                      selected: live.selected.contains(p),
                      onSelected: (_) => ctl.toggle(p),
                    ),
                ]),
              ],
          ]),
        ),
        if (live.error != null) Text(live.error!, style: const TextStyle(color: AppColors.critical)),
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth > 1100 ? 4 : (c.maxWidth > 760 ? 3 : (c.maxWidth > 480 ? 2 : 1));
          final w = (c.maxWidth - (cols - 1) * 12) / cols;
          final traces = live.traces.values.where((t) => live.selected.contains(t.pid)).toList();
          if (traces.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Choose sensors above and press Start.', style: TextStyle(color: AppColors.textSecondary)),
            );
          }
          if (_view == LiveView.graphs) {
            return Column(children: [
              for (final t in traces) Padding(padding: const EdgeInsets.only(bottom: 12), child: _GraphTile(t, settings.units)),
            ]);
          }
          return Wrap(spacing: 12, runSpacing: 12, children: [
            for (final t in traces) SizedBox(width: w, child: _SensorTile(t, settings.units, _view == LiveView.gauges)),
          ]);
        }),
      ],
    );
  }

  bool _matches(int pid) => _filter.isEmpty || mode01Pids[pid]!.name.toLowerCase().contains(_filter);
}

String _categoryName(PidCategory c) => switch (c) {
      PidCategory.engine => 'Engine',
      PidCategory.fuel => 'Fuel',
      PidCategory.emissions => 'Emissions',
      PidCategory.oxygen => 'Oxygen sensors',
      PidCategory.vehicle => 'Vehicle',
      PidCategory.status => 'Status',
    };

class _GraphTile extends StatelessWidget {
  const _GraphTile(this.t, this.units);
  final SensorTrace t;
  final UnitSystem units;

  @override
  Widget build(BuildContext context) {
    final (value, unit) = formatValue(t.value, units);
    double conv(double x) => displayValue(x, t.value.unit, units).$1;
    final now = t.times.isEmpty ? DateTime.now() : t.times.last;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(t.value.name, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.textSecondary))),
            Text('$value $unit', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 8),
          TraceChart(
            values: [for (final x in t.history) conv(x)],
            seconds: [for (final d in t.times) -now.difference(d).inMilliseconds / 1000],
            unit: unit,
          ),
        ]),
      ),
    );
  }
}

class _SensorTile extends StatelessWidget {
  const _SensorTile(this.t, this.units, this.gauge);
  final SensorTrace t;
  final UnitSystem units;
  final bool gauge;

  @override
  Widget build(BuildContext context) {
    final (value, unit) = formatValue(t.value, units);
    String fmt(double? x) {
      if (x == null) return '-';
      return formatValue(PidValue(key: '', name: '', value: x, unit: t.value.unit), units).$1;
    }

    final def = mode01Pids[t.pid]!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t.value.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 6),
          if (gauge && def.min != null && def.max != null && t.value.value != null)
            SizedBox(
              height: 150,
              child: ArcGauge(value: t.value.value, min: def.min!, max: def.max!, label: value, unit: unit),
            )
          else
            Text.rich(TextSpan(children: [
              TextSpan(text: value, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
              TextSpan(text: ' $unit', style: const TextStyle(color: AppColors.textSecondary)),
            ])),
          const SizedBox(height: 6),
          Sparkline(t.history),
          const SizedBox(height: 4),
          Text('min ${fmt(t.min)} · max ${fmt(t.max)}', style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
        ]),
      ),
    );
  }
}
