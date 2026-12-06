import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:obd_decoders/obd_decoders.dart';
import 'package:obd_engine/obd_engine.dart';

import 'connection.dart';

const profileIndexAsset = 'assets/profiles/index.json';

/// Manufacturer profiles bundled with the app. Invalid profiles are left out
/// and reported, never half-loaded.
class ProfileLibrary {
  const ProfileLibrary(this.profiles, this.problems);
  final List<ManufacturerProfile> profiles;
  final List<String> problems;
}

final profileLibraryProvider = FutureProvider<ProfileLibrary>((ref) async {
  final index = jsonDecode(await rootBundle.loadString(profileIndexAsset)) as Map<String, dynamic>;
  final profiles = <ManufacturerProfile>[];
  final problems = <String>[];
  for (final name in (index['profiles'] as List? ?? const []).cast<String>()) {
    try {
      profiles.add(parseManufacturerProfile(await rootBundle.loadString('assets/profiles/$name')));
    } catch (e) {
      problems.add('$name: $e');
    }
  }
  return ProfileLibrary(profiles, problems);
});

/// One read on the Advanced Diagnostics screen.
class Job<T> {
  const Job({this.running = false, this.result, this.error, this.time});
  final bool running;
  final T? result;
  final String? error;
  final DateTime? time;
}

class AdvancedState {
  const AdvancedState({this.monitors = const Job(), this.o2 = const Job(), this.freeze = const Job(), this.modules = const {}});
  final Job<MonitorReport> monitors;
  final Job<List<O2SensorTest>> o2;
  final Job<(Dtc?, Map<int, List<PidValue>>)> freeze;

  /// Keyed by [UdsTarget.toString].
  final Map<String, Job<ModuleReport>> modules;

  AdvancedState copyWith({
    Job<MonitorReport>? monitors,
    Job<List<O2SensorTest>>? o2,
    Job<(Dtc?, Map<int, List<PidValue>>)>? freeze,
    Map<String, Job<ModuleReport>>? modules,
  }) => AdvancedState(
    monitors: monitors ?? this.monitors,
    o2: o2 ?? this.o2,
    freeze: freeze ?? this.freeze,
    modules: modules ?? this.modules,
  );
}

class AdvancedController extends Notifier<AdvancedState> {
  @override
  AdvancedState build() {
    ref.listen(connectionProvider.select((c) => c.session), (prev, next) {
      if (prev != next) state = const AdvancedState();
    });
    return const AdvancedState();
  }

  ObdSession? get _session {
    final c = ref.read(connectionProvider);
    return c.isReady ? c.session : null;
  }

  Future<Job<T>> _run<T>(Future<T> Function(ObdSession s) f) async {
    final s = _session;
    if (s == null) return const Job(error: 'No vehicle connected.');
    try {
      return Job(result: await f(s), time: DateTime.now());
    } catch (e) {
      return Job(error: '$e', time: DateTime.now());
    }
  }

  Future<void> readMonitors() async {
    if (state.monitors.running) return;
    state = state.copyWith(monitors: const Job(running: true));
    final r = await _run((s) => s.readMonitorTests());
    state = state.copyWith(monitors: r);
  }

  Future<void> readO2() async {
    if (state.o2.running) return;
    state = state.copyWith(o2: const Job(running: true));
    final r = await _run((s) => s.readO2SensorTests());
    state = state.copyWith(o2: r);
  }

  Future<void> readFreezeFrame() async {
    if (state.freeze.running) return;
    state = state.copyWith(freeze: const Job(running: true));
    final r = await _run((s) => s.readFreezeFrame());
    state = state.copyWith(freeze: r);
  }

  Future<void> readModule(UdsTarget t, {Map<int, String> extraDids = const {}}) async {
    final key = t.toString();
    if (state.modules[key]?.running ?? false) return;
    state = state.copyWith(modules: {...state.modules, key: const Job(running: true)});
    final r = await _run((s) => s.readModule(t, extraDids: extraDids));
    state = state.copyWith(modules: {...state.modules, key: r});
  }
}

final advancedProvider = NotifierProvider<AdvancedController, AdvancedState>(AdvancedController.new);

/// Parses a CAN id typed by the user. 11-bit ids are 1 to 3 hex digits
/// (at most 7FF); 29-bit ids are 8 hex digits.
int? parseCanId(String text, {required bool is29Bit}) {
  final t = text.trim().toUpperCase().replaceFirst('0X', '');
  if (t.isEmpty || !RegExp(r'^[0-9A-F]+$').hasMatch(t)) return null;
  final v = int.parse(t, radix: 16);
  if (is29Bit) return t.length == 8 ? v : null;
  return t.length <= 3 && v <= 0x7FF && v != 0x7DF ? v : null;
}
