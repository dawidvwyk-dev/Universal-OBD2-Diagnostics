import 'dart:convert';
import 'dart:io';

import 'package:diag_store/diag_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obd_diag_app/main.dart';
import 'package:obd_diag_app/reports/output.dart';
import 'package:obd_diag_app/state/settings.dart';
import 'package:obd_diag_app/state/storage.dart';
import 'package:obd_diag_app/version.dart';
import 'package:obd_diag_app/widgets/gauges.dart';

/// Loads real fonts so optional screenshots are readable.
Future<void> _loadFonts() async {
  final dir = Platform.environment['FLUTTER_ROOT'] ?? '/opt/sdk/flutter';
  final base = '$dir/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      final file = File('$base/$f');
      if (file.existsSync()) {
        l.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
      }
    }
    await l.load();
  }

  await load('Roboto', [
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
  ]);
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
}

class _FakeOutput implements ReportOutput {
  final exported = <(String, String, Uint8List)>[];
  final printed = <String>[];
  @override
  Future<String?> export(Uint8List bytes, {required String fileName, required String mimeType}) async {
    exported.add((fileName, mimeType, bytes));
    return 'Saved $fileName';
  }

  @override
  Future<void> print(Uint8List pdf, {required String name}) async => printed.add(name);
}

class _DevSettings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(developerMode: true);
}

Future<void> _settle(WidgetTester t, [int ms = 3000]) async {
  for (var i = 0; i < ms ~/ 50; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _shot(WidgetTester t, String name) async {
  if (Platform.environment['SCREENSHOTS'] != '1') return;
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('screenshots/$name.png'),
  );
}

void main() {
  setUpAll(_loadFonts);
  // The asset bundle caches loads across tests. A load started under one
  // test's fake clock and abandoned when that test ended never completes,
  // so each test starts with an empty cache.
  setUp(rootBundle.clear);

  Future<void> pumpApp(WidgetTester t, Size size, {ReportOutput? output}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_DevSettings.new),
          databaseProvider.overrideWith((ref) async {
            final db = DiagDatabase.memory();
            ref.onDispose(db.close);
            return db;
          }),
          if (output != null) reportOutputProvider.overrideWithValue(output),
        ],
        child: const DiagnosticsApp(),
      ),
    );
    await t.pump();
  }

  testWidgets('desktop: connect simulator, quick scan, codes, live data', (
    t,
  ) async {
    await pumpApp(t, const Size(1400, 900));
    expect(find.text('No vehicle connected'), findsOneWidget);
    await _shot(t, 'desktop_dashboard_disconnected');

    await t.tap(find.text('Connect Vehicle').first);
    await t.pump();
    // Choose the lean scenario.
    await t.tap(find.byType(DropdownButtonFormField<String>));
    await t.pump();
    await t.tap(find.text('Lean bank 1 (P0171), CAN 11-bit').last);
    await t.pump();
    await t.tap(find.text('Start simulator'));
    await _settle(t, 6000);
    expect(find.textContaining('SIMULATED DATA'), findsOneWidget);
    expect(find.text('Simulator connected'), findsOneWidget);
    await _shot(t, 'desktop_connect');

    await t.tap(find.text('Full Diagnostic Scan').first);
    await t.pump();
    await t.tap(find.text('Start scan'));
    await _settle(t, 8000);
    expect(find.text('P0171'), findsWidgets);
    expect(find.text('Check engine light ON'), findsOneWidget);
    expect(find.textContaining('Reported by ECM-EngineControl (7E8)'), findsWidgets);
    // The built-in description pack loads from the app's assets.
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await _settle(t, 200);
    expect(find.textContaining('Fuel mixture too lean (bank 1)'), findsWidgets);
    await _shot(t, 'desktop_full_scan');
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await _settle(t, 200);
    await t.scrollUntilVisible(
      find.text('Saved to history as a simulated scan.'),
      400,
      scrollable: find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Saved to history as a simulated scan.'), findsOneWidget);

    await t.tap(find.text('Vehicle History').first);
    await _settle(t, 200);
    await t.tap(find.text('Simulated scans'));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await _settle(t, 200);
    expect(find.textContaining('Full scan · SIMULATED'), findsOneWidget);
    await _shot(t, 'desktop_history');

    await t.tap(find.text('Live Data').first);
    await t.pump();
    await t.tap(find.text('Start'));
    await _settle(t, 3000);
    expect(find.text('Engine speed'), findsWidgets);
    expect(find.text('Engine'), findsWidgets); // sensor groups
    await _shot(t, 'desktop_live');
    await t.tap(find.text('Graphs'));
    await _settle(t, 1500);
    expect(find.byType(TraceChart), findsWidgets);
    await _shot(t, 'desktop_live_graphs');
    await t.tap(find.text('Pause'));
    await t.pump();

    await t.tap(find.text('Vehicle Information').first);
    await _settle(t, 200);
    expect(find.text('Calibration checksum (CVN)'), findsWidgets);
    expect(find.text('1234ABCD'), findsOneWidget);
    await _shot(t, 'desktop_vehicle');

    await t.tap(find.text('Adapter Manager').first);
    await _settle(t, 200);
    expect(find.text('ELM327 v2.3'), findsWidgets);
    await _shot(t, 'desktop_adapter');

    await t.tap(find.text('Fault Codes').first);
    await t.pump();
    await t.tap(find.text('Clear codes...'));
    await t.pump();
    expect(find.text('Clear diagnostic trouble codes?'), findsOneWidget);
    // Button disabled until the user ticks the acknowledgement.
    final btn = t.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Clear codes'),
    );
    expect(btn.onPressed, isNull);
    await _shot(t, 'desktop_clear_confirm');
    await t.tap(find.text('Cancel'));
    await _settle(t, 200);

    // Code library search and detail view.
    await t.scrollUntilVisible(
      find.byKey(const Key('dtc-search')),
      400,
      scrollable: find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.enterText(find.byKey(const Key('dtc-search')), 'P0302');
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await _settle(t, 200);
    expect(find.text('Misfire detected in cylinder 2'), findsOneWidget);
    await t.tap(find.text('Misfire detected in cylinder 2'));
    await _settle(t, 300);
    expect(find.text('Possible causes (most common first)'), findsOneWidget);
    expect(find.textContaining('Generic interpretation'), findsOneWidget);
    await _shot(t, 'desktop_code_details');
    await t.tap(find.text('Close'));
    await _settle(t, 200);
    await t.enterText(find.byKey(const Key('dtc-search')), 'P1234');
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await _settle(t, 200);
    expect(find.textContaining('P1234 is not in the library'), findsOneWidget);
    // Dispose the app so database stream timers are cancelled.
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('advanced diagnostics: test results and module reads', (t) async {
    await pumpApp(t, const Size(1400, 1000));
    await t.tap(find.text('Advanced Diagnostics').first);
    await _settle(t, 200);
    expect(find.text('No vehicle connected'), findsOneWidget);

    await t.tap(find.text('Connect Vehicle').first);
    await t.pump();
    await t.tap(find.byType(DropdownButtonFormField<String>));
    await t.pump();
    await t.tap(find.text('Extra UDS module (simulated ABS), CAN 11-bit').last);
    await t.pump();
    await t.tap(find.text('Start simulator'));
    await _settle(t, 6000);

    await t.tap(find.text('Advanced Diagnostics').first);
    await _settle(t, 200);
    expect(find.textContaining('SIMULATED DATA'), findsOneWidget);
    expect(find.textContaining('No verified manufacturer profile'), findsOneWidget);

    // Mode 06: the first Read button belongs to the freeze frame, the second
    // to the test results.
    await t.tap(find.widgetWithText(OutlinedButton, 'Read').at(1));
    await _settle(t, 3000);
    expect(find.text('13 results'), findsOneWidget);
    expect(find.text('None outside limits'), findsOneWidget);
    expect(find.text('Oxygen sensor monitor, bank 1 sensor 1'), findsOneWidget);

    // Module at an address typed by the user.
    final list = find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first;
    await t.scrollUntilVisible(find.byKey(const Key('uds-request-id')), 400, scrollable: list);
    await t.enterText(find.byKey(const Key('uds-request-id')), '7DF');
    await t.enterText(find.byKey(const Key('uds-response-id')), '768');
    await t.tap(find.text('Read module'));
    await _settle(t, 200);
    expect(find.textContaining('7DF is the broadcast address'), findsOneWidget);
    await t.enterText(find.byKey(const Key('uds-request-id')), '760');
    await t.tap(find.text('Read module'));
    await _settle(t, 4000);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await _settle(t, 200);
    await t.scrollUntilVisible(find.text('C0035-13'), 200, scrollable: list);
    expect(find.text('C0035-13'), findsOneWidget);
    expect(find.textContaining('Failure type 13: Circuit open'), findsOneWidget);
    expect(find.text('SIM-ABS-0001'), findsOneWidget);
    await _shot(t, 'desktop_advanced');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('vehicle health: scan, findings with evidence, drive advice', (t) async {
    await pumpApp(t, const Size(1400, 1000));
    await t.tap(find.text('Connect Vehicle').first);
    await t.pump();
    await t.tap(find.byType(DropdownButtonFormField<String>));
    await t.pump();
    await t.tap(find.text('Lean bank 1 (P0171), CAN 11-bit').last);
    await t.pump();
    await t.tap(find.text('Start simulator'));
    await _settle(t, 6000);

    await t.tap(find.text('Vehicle Health').first);
    await _settle(t, 200);
    expect(find.text('Scan the vehicle first'), findsOneWidget);
    await t.tap(find.text('Run full scan'));
    await _settle(t, 8000);
    // The analysis waits for the fault-code library, which loads from assets
    // in real async time.
    for (var i = 0; i < 20 && find.text('Overall assessment').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await _settle(t, 200);
    }
    expect(find.textContaining('SIMULATED DATA'), findsOneWidget);
    expect(find.text('Overall assessment'), findsOneWidget);
    expect(find.textContaining('Suggested assessment'), findsOneWidget);
    expect(find.text('Book a check soon'), findsOneWidget);
    expect(find.text('Engine running lean on bank 1'), findsOneWidget);
    expect(find.text('Long-term fuel trim bank 1'), findsWidgets);
    expect(find.textContaining('agrees with the stored code P0171'), findsOneWidget);
    await _shot(t, 'desktop_health');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('reports: export PDF, CSV and JSON, print, compare', (t) async {
    final out = _FakeOutput();
    await pumpApp(t, const Size(1400, 1000), output: out);
    await t.tap(find.text('Connect Vehicle').first);
    await t.pump();
    await t.tap(find.byType(DropdownButtonFormField<String>));
    await t.pump();
    await t.tap(find.text('Lean bank 1 (P0171), CAN 11-bit').last);
    await t.pump();
    await t.tap(find.text('Start simulator'));
    await _settle(t, 6000);
    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await _settle(t, 100);
      }
    }

    for (final scan in ['Full Diagnostic Scan', 'Quick Scan']) {
      await t.tap(find.text(scan).first);
      await t.pump();
      await t.tap(find.text('Start scan').evaluate().isEmpty ? find.text('Scan again') : find.text('Start scan'));
      await _settle(t, 8000);
      await waitFor(find.textContaining('Saved to history'));
    }

    await t.tap(find.text('Diagnostic Reports').first);
    await _settle(t, 200);
    await waitFor(find.textContaining('Full scan ·'));
    expect(find.textContaining('Full scan ·'), findsOneWidget);
    expect(find.textContaining('Quick scan ·'), findsOneWidget);
    expect(find.text('SIMULATED'), findsNWidgets(2));

    await t.tap(find.text('PDF').first);
    await waitFor(find.textContaining('Saved rogue-obd2-report-SIMULATED'));
    expect(out.exported.single.$1, matches(RegExp(r'^rogue-obd2-report-SIMULATED-.*\.pdf$')));
    expect(String.fromCharCodes(out.exported.single.$3.sublist(0, 5)), '%PDF-');

    await t.tap(find.byTooltip('More formats').first);
    await _settle(t, 300);
    await t.tap(find.text('Export JSON'));
    await waitFor(find.textContaining('.json'));
    final json = utf8.decode(out.exported.last.$3);
    expect(json, contains('"simulated": true'));
    expect(json, contains('P0171'));

    await t.tap(find.byTooltip('More formats').first);
    await _settle(t, 300);
    await t.tap(find.text('Export CSV'));
    await waitFor(find.textContaining('.csv'));
    expect(utf8.decode(out.exported.last.$3), contains('fault_code,P0171'));

    await t.tap(find.byTooltip('Print').first);
    for (var i = 0; i < 20 && out.printed.isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await _settle(t, 100);
    }
    expect(out.printed, hasLength(1));

    await t.tap(find.byType(Checkbox).at(0));
    await t.tap(find.byType(Checkbox).at(1));
    await _settle(t, 200);
    await waitFor(find.textContaining('Comparison:'));
    expect(find.text('Codes still present'), findsOneWidget);
    expect(find.textContaining('sensor-based findings are not compared'), findsOneWidget);
    await _shot(t, 'desktop_reports');
    await t.tap(find.text('Comparison PDF'));
    await waitFor(find.textContaining('Saved rogue-obd2-comparison'));
    expect(out.exported.last.$1, startsWith('rogue-obd2-comparison-SIMULATED'));

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('phone layout: bottom bar, drawer and back button', (t) async {
    await pumpApp(t, const Size(400, 860));
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byTooltip('Open navigation menu'), findsOneWidget);
    await _shot(t, 'phone_dashboard');
    await t.tap(find.byTooltip('Open navigation menu'));
    await _settle(t, 500);
    expect(find.text('Adapter Manager'), findsOneWidget);
    await _shot(t, 'phone_drawer');
    await t.tap(find.text('Vehicle Health'));
    await _settle(t, 500);
    expect(find.widgetWithText(AppBar, 'Vehicle Health'), findsOneWidget);

    // Bottom bar: the everyday sections, with More opening the drawer.
    expect(find.byType(NavigationBar), findsOneWidget);
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Codes')));
    await _settle(t, 300);
    expect(find.widgetWithText(AppBar, 'Fault Codes'), findsOneWidget);
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('More')));
    await _settle(t, 500);
    expect(find.text('Adapter Manager'), findsOneWidget);
    await t.binding.handlePopRoute(); // Android back closes the drawer first
    await _settle(t, 500);
    expect(find.text('Adapter Manager'), findsNothing);
    expect(find.widgetWithText(AppBar, 'Fault Codes'), findsOneWidget);

    // Android back goes to the dashboard before it leaves the app.
    await t.binding.handlePopRoute();
    await _settle(t, 300);
    expect(find.widgetWithText(AppBar, 'Dashboard'), findsOneWidget);

    // About: version, safety and the honest test status.
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('More')));
    await _settle(t, 500);
    await t.ensureVisible(find.text('About', skipOffstage: false));
    await _settle(t, 300);
    await t.tap(find.text('About'));
    await _settle(t, 500);
    expect(find.textContaining('Version $appVersion'), findsOneWidget);
    expect(find.textContaining('tested against the built-in simulator only'), findsOneWidget);
    await _shot(t, 'phone_about');
  });
}
