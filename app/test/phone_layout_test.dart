import 'dart:io';

import 'package:diag_store/diag_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obd_diag_app/main.dart';
import 'package:obd_diag_app/shell/sections.dart';
import 'package:obd_diag_app/state/settings.dart';
import 'package:obd_diag_app/state/storage.dart';

Future<void> _loadFonts() async {
  final dir = Platform.environment['FLUTTER_ROOT'] ?? '/opt/sdk/flutter';
  final base = '$dir/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      final file = File('$base/$f');
      if (file.existsSync()) l.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    }
    await l.load();
  }

  await load('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']);
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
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
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/$name.png'));
}

void main() {
  setUpAll(_loadFonts);
  setUp(rootBundle.clear);

  // A small phone (360 x 740 dp) with the system text size turned up, which
  // is where layouts break first.
  for (final scale in [1.0, 1.3]) {
    testWidgets('every screen fits a small phone at text scale $scale', timeout: const Timeout(Duration(minutes: 3)), (t) async {
      t.view.physicalSize = const Size(720, 1480);
      t.view.devicePixelRatio = 2;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

      final problems = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (d) {
        final msg = d.exceptionAsString();
        if (msg.contains('overflowed')) {
          final where = RegExp(r'lib/[\w/]+\.dart:\d+').allMatches(d.toString()).map((m) => m[0]).toSet().join(', ');
          problems.add('${msg.split('\n').first} at $where');
        } else {
          previous?.call(d);
        }
      };
      addTearDown(() => FlutterError.onError = previous);

      await t.pumpWidget(ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_DevSettings.new),
          databaseProvider.overrideWith((ref) async {
            final db = DiagDatabase.memory();
            ref.onDispose(db.close);
            return db;
          }),
        ],
        child: const DiagnosticsApp(),
      ));
      await t.pump();

      void go(String path) => GoRouter.of(t.element(find.byType(Scaffold).first)).go(path);
      final where = <String, int>{};
      Future<void> visit(String path, {int ms = 600}) async {
        final before = problems.length;
        go(path);
        await _settle(t, ms);
        for (var i = 0; i < 4; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
          await _settle(t, 100);
        }
        where[path] = problems.length - before;
        await _shot(t, 'phone_${scale == 1.0 ? '' : 'large_'}${path.substring(1)}');
      }

      await visit('/dashboard');
      await visit('/connect');
      await t.ensureVisible(find.text('Start simulator', skipOffstage: false));
      await _settle(t, 300);
      await t.tap(find.text('Start simulator'));
      await _settle(t, 6000);
      await visit('/connect');
      await visit('/full-scan');
      await t.ensureVisible(find.text('Start scan', skipOffstage: false));
      await _settle(t, 300);
      await t.tap(find.text('Start scan'));
      await _settle(t, 8000);
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await _settle(t, 100);
      }
      await visit('/full-scan');
      for (final s in sections) {
        if (s.path == '/connect' || s.path == '/full-scan') continue;
        await visit(s.path);
      }
      await visit('/live');
      if (find.text('Start').evaluate().isNotEmpty) {
        await t.tap(find.text('Start').first, warnIfMissed: false);
        await _settle(t, 2000);
        await visit('/live', ms: 200);
        if (find.text('Pause').evaluate().isNotEmpty) {
          await t.tap(find.text('Pause').first);
          await t.pump();
        }
      }

      FlutterError.onError = previous;
      expect(problems, isEmpty, reason: '$where\n${problems.join('\n')}');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }
}
