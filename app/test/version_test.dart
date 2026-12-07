import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obd_diag_app/version.dart';

void main() {
  test('the version shown in the app matches pubspec.yaml', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    expect(line.trim(), 'version: $appVersion+$appBuildNumber');
  });
}
