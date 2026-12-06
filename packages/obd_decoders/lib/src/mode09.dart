/// Mode 09 (vehicle information) helpers: VIN, calibration IDs (CAL ID),
/// calibration verification numbers (CVN) and ECU names.
///
/// Replies arrive as `49 pid n data...`. On CAN, `n` is the number of
/// data items and one (ISO-TP reassembled) message carries all the data. On
/// the older protocols `n` is a message sequence number and each message
/// carries 4 data bytes. Either way the data starts after 3 bytes.
library;

/// Joins the data bytes of one ECU's Mode 09 replies for [pid].
List<int> mode09Data(int pid, List<List<int>> replies) {
  final valid = [
    for (final r in replies)
      if (r.length > 3 && r[0] == 0x49 && r[1] == pid) r,
  ];
  if (valid.length > 1) valid.sort((a, b) => a[2].compareTo(b[2]));
  return [for (final r in valid) ...r.sublist(3)];
}

String _printable(List<int> b) =>
    String.fromCharCodes(b.where((c) => c >= 0x20 && c < 0x7F)).trim();

/// Calibration IDs: 16-byte ASCII blocks, padded with NUL bytes.
List<String> decodeCalibrationIds(List<int> data) {
  final out = <String>[];
  for (var i = 0; i + 16 <= data.length; i += 16) {
    final s = _printable(data.sublist(i, i + 16));
    if (s.isNotEmpty) out.add(s);
  }
  return out;
}

/// Calibration verification numbers: 4 bytes each, shown as hex.
List<String> decodeCvns(List<int> data) => [
      for (var i = 0; i + 4 <= data.length; i += 4)
        data.sublist(i, i + 4).map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(),
    ];

/// ECU name (PID 0A): 20 ASCII bytes, usually an acronym, a dash and text,
/// for example "ECM-EngineControl".
String? decodeEcuName(List<int> data) {
  if (data.length < 4) return null;
  final s = _printable(data.length > 20 ? data.sublist(0, 20) : data);
  return s.isEmpty ? null : s;
}
