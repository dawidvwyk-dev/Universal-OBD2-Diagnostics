import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart' as fs;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

/// Where finished reports go: saved to a file the user picks (Windows),
/// shared through the system share sheet (Android, which includes saving to
/// Files or Drive), or printed.
abstract class ReportOutput {
  /// Returns a short message for the user, or null when they cancelled.
  Future<String?> export(Uint8List bytes, {required String fileName, required String mimeType});
  Future<void> print(Uint8List pdf, {required String name});
}

class PlatformReportOutput implements ReportOutput {
  @override
  Future<String?> export(Uint8List bytes, {required String fileName, required String mimeType}) async {
    if (Platform.isAndroid) {
      final r = await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(bytes, mimeType: mimeType, name: fileName)],
        fileNameOverrides: [fileName],
        title: fileName,
      ));
      return r.status == ShareResultStatus.dismissed ? null : 'Shared $fileName.';
    }
    final ext = fileName.split('.').last;
    final loc = await fs.FileSelectorPlatform.instance.getSaveLocation(
      options: fs.SaveDialogOptions(suggestedName: fileName),
      acceptedTypeGroups: [fs.XTypeGroup(label: ext.toUpperCase(), extensions: [ext])],
    );
    if (loc == null) return null;
    final path = loc.path.toLowerCase().endsWith('.$ext') ? loc.path : '${loc.path}.$ext';
    await File(path).writeAsBytes(bytes, flush: true);
    return 'Saved to $path';
  }

  @override
  Future<void> print(Uint8List pdf, {required String name}) => Printing.layoutPdf(onLayout: (_) async => pdf, name: name);
}

final reportOutputProvider = Provider<ReportOutput>((ref) => PlatformReportOutput());
