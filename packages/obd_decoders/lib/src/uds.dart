/// Read-only UDS (ISO 14229-1) decoding: ReadDTCInformation (0x19) and
/// ReadDataByIdentifier (0x22) for the standard identifiers.
///
/// Module-specific identifiers and fault meanings belong to the vehicle
/// manufacturer. They are only shown when a verified manufacturer profile
/// provides them; otherwise the raw code and bytes are shown.
library;

import 'dart:convert';

import 'dtc.dart';

/// Status byte of a UDS DTC (ISO 14229-1, DTCStatusMask).
class UdsDtcStatus {
  const UdsDtcStatus(this.bits);
  final int bits;
  bool get testFailed => bits & 0x01 != 0;
  bool get failedThisCycle => bits & 0x02 != 0;
  bool get pending => bits & 0x04 != 0;
  bool get confirmed => bits & 0x08 != 0;
  bool get notCompletedSinceClear => bits & 0x10 != 0;
  bool get failedSinceClear => bits & 0x20 != 0;
  bool get notCompletedThisCycle => bits & 0x40 != 0;
  bool get warningLampRequested => bits & 0x80 != 0;

  /// Plain-language flags that are set.
  List<String> get labels => [
        if (testFailed) 'Failing now',
        if (failedThisCycle) 'Failed this drive cycle',
        if (pending) 'Pending',
        if (confirmed) 'Confirmed',
        if (warningLampRequested) 'Warning lamp requested',
        if (failedSinceClear) 'Failed since last clear',
        if (notCompletedSinceClear) 'Test not completed since last clear',
        if (notCompletedThisCycle) 'Test not completed this drive cycle',
      ];
}

/// Generic failure-type bytes (the third byte of a UDS DTC) whose meaning
/// does not depend on the manufacturer. Others are shown in hex.
const genericFailureTypes = {
  0x00: 'No sub-type information',
  0x01: 'General electrical failure',
  0x11: 'Circuit short to ground',
  0x12: 'Circuit short to battery',
  0x13: 'Circuit open',
  0x14: 'Circuit short to ground or open',
  0x15: 'Circuit short to battery or open',
  0x16: 'Circuit voltage below threshold',
  0x17: 'Circuit voltage above threshold',
};

class UdsDtc implements Comparable<UdsDtc> {
  UdsDtc(this.code, this.failureType, this.status);

  /// The SAE-style code from the first two bytes (e.g. C0035).
  final Dtc code;
  final int failureType;
  final UdsDtcStatus status;

  String get failureTypeHex => failureType.toRadixString(16).padLeft(2, '0').toUpperCase();

  /// Code with failure type, as most service tools print it (C0035-13).
  String get display => '$code-$failureTypeHex';

  String? get genericFailureType => genericFailureTypes[failureType];

  @override
  int compareTo(UdsDtc other) => display.compareTo(other.display);
  @override
  bool operator ==(Object other) => other is UdsDtc && other.display == display;
  @override
  int get hashCode => display.hashCode;
}

/// Parses the payload of a positive 0x59 reply to sub-functions 0x02 or
/// 0x0A (bytes after 0x59): sub-function, availability mask, then 4-byte
/// records. Records with an all-zero code are skipped.
List<UdsDtc> decodeUdsDtcs(List<int> payload) {
  if (payload.length < 2) return const [];
  final out = <UdsDtc>{};
  for (var i = 2; i + 4 <= payload.length; i += 4) {
    final r = payload.sublist(i, i + 4);
    if (r[0] == 0 && r[1] == 0 && r[2] == 0) continue;
    out.add(UdsDtc(Dtc.fromBytes(r[0], r[1]), r[2], UdsDtcStatus(r[3])));
  }
  return out.toList()..sort();
}

/// Standard identification DIDs (ISO 14229-1 Annex C).
const standardDids = <int, String>{
  0xF187: 'Spare part number',
  0xF18A: 'System supplier',
  0xF18C: 'ECU serial number',
  0xF189: 'Software version',
  0xF190: 'VIN',
  0xF191: 'Hardware number',
  0xF192: 'Supplier hardware number',
  0xF193: 'Supplier hardware version',
  0xF194: 'Supplier software number',
  0xF195: 'Supplier software version',
  0xF197: 'System name',
};

/// Shows a DID value as text when every byte is printable ASCII (ignoring
/// padding), otherwise as hex.
String formatDidValue(List<int> data) {
  final trimmed = [...data];
  while (trimmed.isNotEmpty && (trimmed.last == 0x00 || trimmed.last == 0x20 || trimmed.last == 0xFF)) {
    trimmed.removeLast();
  }
  if (trimmed.isNotEmpty && trimmed.every((b) => b >= 0x20 && b < 0x7F)) {
    return ascii.decode(trimmed).trim();
  }
  return data.map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(' ');
}
