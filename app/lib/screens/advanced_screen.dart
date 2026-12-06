import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obd_decoders/obd_decoders.dart';
import 'package:obd_engine/obd_engine.dart';

import '../state/advanced.dart';
import '../state/connection.dart';
import '../state/settings.dart';
import '../state/storage.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/dtc_details.dart';
import '../widgets/value_format.dart';

class AdvancedScreen extends ConsumerWidget {
  const AdvancedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conn = ref.watch(connectionProvider);
    if (!conn.isReady) {
      return SectionPage(
        title: 'Advanced Diagnostics',
        children: [NotConnectedCard(onConnect: () => context.go('/connect'))],
      );
    }
    final s = conn.session!;
    return SectionPage(
      title: 'Advanced Diagnostics',
      simulated: conn.simulated,
      children: [
        const Text(
          'Every read on this page only asks the vehicle for information. Nothing is changed, no test is started, '
          'and no diagnostic session or security access is opened.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        const FreezeFrameCard(),
        const MonitorTestsCard(),
        if (!s.protocol.isCan) const O2TestsCard(),
        const ModulesCard(),
      ],
    );
  }
}

/// Button with a spinner while its read runs.
class _ReadButton extends StatelessWidget {
  const _ReadButton({required this.running, required this.onPressed, this.label = 'Read'});
  final bool running;
  final VoidCallback onPressed;
  final String label;
  @override
  Widget build(BuildContext context) => running
      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
      : OutlinedButton(onPressed: onPressed, child: Text(label));
}

class _Muted extends StatelessWidget {
  const _Muted(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(text, style: const TextStyle(color: AppColors.textSecondary));
}

class _Error extends StatelessWidget {
  const _Error(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(text, style: const TextStyle(color: AppColors.warning));
}

class FreezeFrameCard extends ConsumerWidget {
  const FreezeFrameCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final job = ref.watch(advancedProvider.select((a) => a.freeze));
    final units = ref.watch(settingsProvider).units;
    final r = job.result;
    return InfoCard(
      title: 'Freeze frame (Mode 02)',
      icon: Icons.ac_unit,
      trailing: _ReadButton(running: job.running, onPressed: () => ref.read(advancedProvider.notifier).readFreezeFrame()),
      child: switch ((job.error, r)) {
        (final String e, _) => _Error(e),
        (_, null) => const _Muted('Sensor values the engine module saved at the moment a fault code was stored.'),
        (_, (null, _)) => const _Muted('The vehicle has no freeze frame stored.'),
        (_, (final Dtc dtc, final values)) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Stored with $dtc', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            if (values.isEmpty)
              const _Muted('The vehicle reported the code but no values with it.')
            else
              KeyValueList([
                for (final vs in values.values)
                  for (final v in vs) (v.name, '${formatValue(v, units).$1} ${formatValue(v, units).$2}'.trim()),
              ]),
          ],
        ),
      },
    );
  }
}

class _OutcomePill extends StatelessWidget {
  const _OutcomePill(this.o);
  final TestOutcome o;
  @override
  Widget build(BuildContext context) => switch (o) {
    TestOutcome.pass => const StatusPill('Pass', StatusLevel.ok),
    TestOutcome.fail => const StatusPill('Fail', StatusLevel.critical),
    TestOutcome.unknown => const StatusPill('Limits invalid', StatusLevel.idle),
  };
}

String _num(double v) {
  if (v == v.roundToDouble() && v.abs() < 1e6) return v.toStringAsFixed(0);
  final a = v.abs();
  return v.toStringAsFixed(a >= 100 ? 1 : (a >= 1 ? 2 : 3));
}

class MonitorTestsCard extends ConsumerWidget {
  const MonitorTestsCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final job = ref.watch(advancedProvider.select((a) => a.monitors));
    final names = ref.watch(connectionProvider).identity?.ecuNames ?? const {};
    final r = job.result;
    return InfoCard(
      title: 'On-board test results (Mode 06)',
      icon: Icons.rule,
      trailing: _ReadButton(running: job.running, onPressed: () => ref.read(advancedProvider.notifier).readMonitors()),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (job.error != null)
            _Error(job.error!)
          else if (r == null)
            const _Muted(
              'The results of the self-tests the engine module runs while driving: catalyst, oxygen sensors, '
              'EGR, evaporative system, misfire and more. Each result is compared with the limits the vehicle itself reports.',
            )
          else if (r.isEmpty)
            const _Muted(
              'The vehicle did not report any on-board test results. Some vehicles only report them after the '
              'tests have run during a drive, and some do not support Mode 06.',
            )
          else ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusPill('${r.total} results', StatusLevel.info),
                StatusPill(
                  r.failed == 0 ? 'None outside limits' : '${r.failed} outside limits',
                  r.failed == 0 ? StatusLevel.ok : StatusLevel.critical,
                ),
              ],
            ),
            const SizedBox(height: 8),
            const _Muted(
              'Pass or fail uses the limits the vehicle sent with each result. Tests numbered 0x80 and above '
              'are defined by the manufacturer: the result is real, but what exactly they measure is not published.',
            ),
            if (r.can)
              for (final e in r.byEcu.entries) ..._canEcu(e.key, names[e.key], e.value)
            else
              for (final e in r.legacy.entries) ..._legacyEcu(e.key, e.value),
          ],
        ],
      ),
    );
  }

  List<Widget> _canEcu(String ecu, String? name, List<MonitorTest> tests) {
    final byMid = <int, List<MonitorTest>>{};
    for (final t in tests) {
      byMid.putIfAbsent(t.mid, () => []).add(t);
    }
    return [
      const SizedBox(height: 12),
      Text('Module ${name == null ? ecu : '$name ($ecu)'}', style: const TextStyle(fontWeight: FontWeight.w600)),
      for (final e in byMid.entries)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(e.value.first.monitorName),
          subtitle: Text('${e.value.length} result${e.value.length == 1 ? '' : 's'}'),
          trailing: _OutcomePill(
            e.value.any((t) => t.outcome == TestOutcome.fail)
                ? TestOutcome.fail
                : e.value.every((t) => t.outcome == TestOutcome.pass)
                ? TestOutcome.pass
                : TestOutcome.unknown,
          ),
          initiallyExpanded: e.value.any((t) => t.outcome == TestOutcome.fail),
          children: [for (final t in e.value) _CanTestRow(t)],
        ),
    ];
  }

  List<Widget> _legacyEcu(String ecu, List<LegacyMonitorTest> tests) => [
    const SizedBox(height: 12),
    Text('Module $ecu', style: const TextStyle(fontWeight: FontWeight.w600)),
    const _Muted(
      'This vehicle uses a pre-CAN protocol. Its test ids and scaling are set by the manufacturer, so '
      'values are shown as the raw numbers the vehicle sent.',
    ),
    for (final t in tests)
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text('${t.testName}, component ${t.component}'),
        subtitle: Text('Value ${t.rawValue} · ${t.limitIsMinimum ? 'minimum' : 'maximum'} ${t.rawLimit} (raw)'),
        trailing: _OutcomePill(t.outcome),
      ),
  ];
}

class _CanTestRow extends StatelessWidget {
  const _CanTestRow(this.t);
  final MonitorTest t;
  @override
  Widget build(BuildContext context) {
    final scaled = t.value != null;
    final unit = t.unit.isEmpty ? '' : ' ${t.unit}';
    final detail = scaled
        ? 'Value ${_num(t.value!)}$unit · limits ${_num(t.min!)} to ${_num(t.max!)}$unit'
        : 'Value ${t.rawValue} · limits ${t.rawMin} to ${t.rawMax} (raw: unit id 0x${t.uasId.toRadixString(16).padLeft(2, '0').toUpperCase()} '
              'is not in the scaling table)';
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 8),
      dense: true,
      title: Text(t.testName),
      subtitle: Text(detail),
      trailing: _OutcomePill(t.outcome),
    );
  }
}

class O2TestsCard extends ConsumerWidget {
  const O2TestsCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final job = ref.watch(advancedProvider.select((a) => a.o2));
    final r = job.result;
    return InfoCard(
      title: 'Oxygen sensor tests (Mode 05)',
      icon: Icons.air,
      trailing: _ReadButton(running: job.running, onPressed: () => ref.read(advancedProvider.notifier).readO2()),
      child: switch ((job.error, r)) {
        (final String e, _) => _Error(e),
        (_, null) => const _Muted(
          'Older (pre-CAN) vehicles report oxygen sensor test values here. Reading can take '
          'up to a minute on slow protocols.',
        ),
        (_, final List<O2SensorTest> l) when l.isEmpty => const _Muted('The vehicle did not report any oxygen sensor test values.'),
        (_, final List<O2SensorTest> l) => KeyValueList([
          for (final t in l)
            (
              '${t.sensorLabel}: ${t.testName}',
              t.volts != null ? '${t.volts!.toStringAsFixed(3)} V' : '${t.raw} (raw; scaling varies by vehicle)',
            ),
        ]),
      },
    );
  }
}

class ModulesCard extends ConsumerStatefulWidget {
  const ModulesCard({super.key});
  @override
  ConsumerState<ModulesCard> createState() => _ModulesCardState();
}

class _ModulesCardState extends ConsumerState<ModulesCard> {
  final _req = TextEditingController();
  final _resp = TextEditingController();
  String? _formError;

  @override
  void dispose() {
    _req.dispose();
    _resp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final conn = ref.watch(connectionProvider);
    final s = conn.session!;
    final adv = ref.watch(advancedProvider);
    final lib = ref.watch(profileLibraryProvider).value;
    if (!s.protocol.isCan) {
      return const InfoCard(
        title: 'Control modules (UDS)',
        icon: Icons.memory,
        child: _Muted(
          'Reading individual control modules needs a CAN vehicle (most 2008 and newer). '
          'This vehicle uses an older protocol.',
        ),
      );
    }
    final obd = s.obdModules(names: conn.identity?.ecuNames ?? const {});
    final vin = conn.identity?.vin;
    final profiles = lib?.profiles.where((p) => p.appliesTo(vin)).toList() ?? const <ManufacturerProfile>[];
    final custom = adv.modules.entries.where(
      (e) => !obd.any((t) => t.toString() == e.key) && !profiles.any((p) => p.modules.any((m) => m.target.toString() == e.key)),
    );
    return InfoCard(
      title: 'Control modules (UDS)',
      icon: Icons.memory,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Muted(
            'Reads fault codes with their status (ISO 14229 service 19) and standard identification such as '
            'part and software numbers (service 22). Modules that are not emissions-related, such as ABS or airbag, '
            'sit at addresses that differ by manufacturer.',
          ),
          const SizedBox(height: 12),
          const Text('Emissions modules found on this vehicle', style: TextStyle(fontWeight: FontWeight.w600)),
          for (final t in obd) _ModuleTile(t, adv.modules[t.toString()]),
          const SizedBox(height: 12),
          const Text('Manufacturer profiles', style: TextStyle(fontWeight: FontWeight.w600)),
          if (profiles.isEmpty)
            const _Muted(
              'No verified manufacturer profile is installed for this vehicle. Profiles are only added once '
              'their module addresses are confirmed on a real vehicle or from manufacturer documentation, because a '
              'guessed address would show nothing or the wrong module.',
            )
          else
            for (final p in profiles) ...[
              _Muted('${p.name} (verified ${p.verifiedDate}: ${p.verifiedSource})'),
              for (final m in p.modules) _ModuleTile(m.target, adv.modules[m.target.toString()], extraDids: m.dids),
            ],
          if (lib != null && lib.problems.isNotEmpty) _Error('Profiles not loaded: ${lib.problems.join('; ')}'),
          const SizedBox(height: 12),
          const Text('Module at a known address', style: TextStyle(fontWeight: FontWeight.w600)),
          _Muted(
            'If you know a module\'s CAN ids from service information, enter them here. '
            '${s.protocol.is29Bit ? '29-bit ids are 8 hex digits, for example 18DA28F1.' : 'For example request 760, response 768.'} '
            'Only read requests are sent.',
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 150,
                child: TextField(
                  key: const Key('uds-request-id'),
                  controller: _req,
                  decoration: const InputDecoration(labelText: 'Request id (hex)'),
                ),
              ),
              SizedBox(
                width: 150,
                child: TextField(
                  key: const Key('uds-response-id'),
                  controller: _resp,
                  decoration: const InputDecoration(labelText: 'Response id (hex)'),
                ),
              ),
              OutlinedButton(onPressed: () => _readCustom(s.protocol.is29Bit), child: const Text('Read module')),
            ],
          ),
          if (_formError != null) ...[const SizedBox(height: 8), _Error(_formError!)],
          for (final e in custom) _ModuleTile.fromJob(e.key, e.value),
        ],
      ),
    );
  }

  void _readCustom(bool is29) {
    final req = parseCanId(_req.text, is29Bit: is29);
    final resp = parseCanId(_resp.text, is29Bit: is29);
    if (req == null || resp == null || req == resp) {
      setState(
        () => _formError = is29
            ? 'Enter two different 8-digit hex ids.'
            : 'Enter two different hex ids up to 7FF (7DF is the broadcast address, not a module).',
      );
      return;
    }
    setState(() => _formError = null);
    ref
        .read(advancedProvider.notifier)
        .readModule(
          UdsTarget(
            name: 'Module ${UdsTarget(name: '', requestId: req, responseId: resp, is29Bit: is29).source}',
            requestId: req,
            responseId: resp,
            is29Bit: is29,
          ),
        );
  }
}

class _ModuleTile extends ConsumerWidget {
  const _ModuleTile(this.target, this.job, {this.extraDids = const {}}) : label = null;
  const _ModuleTile.fromJob(String this.label, this.job) : target = null, extraDids = const {};
  final UdsTarget? target;
  final String? label;
  final Job<ModuleReport>? job;
  final Map<int, String> extraDids;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final j = job;
    final r = j?.result;
    final t = target ?? r?.target;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(t?.toString() ?? label ?? '', style: const TextStyle(fontFamily: 'monospace')),
              ),
              if (target != null)
                _ReadButton(
                  running: j?.running ?? false,
                  label: r == null ? 'Read' : 'Read again',
                  onPressed: () => ref.read(advancedProvider.notifier).readModule(target!, extraDids: extraDids),
                )
              else if (j?.running ?? false)
                const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
          if (j?.error != null) _Error(j!.error!),
          if (r != null) _ModuleResult(r, extraDids: extraDids),
        ],
      ),
    );
  }
}

class _ModuleResult extends StatelessWidget {
  const _ModuleResult(this.r, {required this.extraDids});
  final ModuleReport r;
  final Map<int, String> extraDids;
  @override
  Widget build(BuildContext context) {
    String didName(int d) => standardDids[d] ?? extraDids[d] ?? 'DID ${d.toRadixString(16).toUpperCase()}';
    return Padding(
      padding: const EdgeInsets.only(left: 8, top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (r.dtcs == null)
            _Error(r.dtcError ?? 'Fault codes could not be read.')
          else if (r.dtcs!.isEmpty)
            const StatusPill('No fault codes in this module', StatusLevel.ok)
          else
            for (final d in r.dtcs!) _UdsDtcTile(d),
          const SizedBox(height: 4),
          if (r.dids.isEmpty)
            const _Muted('The module did not return any standard identification.')
          else
            KeyValueList([for (final e in r.dids.entries) (didName(e.key), formatDidValue(e.value))]),
        ],
      ),
    );
  }
}

class _UdsDtcTile extends ConsumerWidget {
  const _UdsDtcTile(this.d);
  final UdsDtc d;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final make = ref.watch(connectionProvider).identity?.manufacturer;
    final def = ref.watch(dtcDefinitionProvider((d.code.code, make))).value;
    final ftb = d.genericFailureType;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      onTap: def == null ? null : () => showDtcDetails(context, def),
      leading: Text(
        d.display,
        style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700),
      ),
      title: def == null
          ? const Text(
              'Unknown code: no installed fault-code database defines it',
              style: TextStyle(color: AppColors.textSecondary, fontStyle: FontStyle.italic),
            )
          : Text(def.description),
      subtitle: Text(
        ['Failure type ${d.failureTypeHex}${ftb == null ? ' (manufacturer-defined)' : ': $ftb'}', ...d.status.labels].join(' · '),
      ),
      trailing: def == null ? null : SeverityPill(def.severity),
    );
  }
}
