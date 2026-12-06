/// Addressing for one control module on CAN (physical addressing).
library;

class UdsTarget {
  const UdsTarget({required this.name, required this.requestId, required this.responseId, this.is29Bit = false});

  final String name;

  /// CAN id the tester sends to. 11-bit: e.g. 0x7E0. 29-bit: the full id,
  /// e.g. 0x18DA10F1.
  final int requestId;

  /// CAN id the module answers from, e.g. 0x7E8 or 0x18DAF110.
  final int responseId;
  final bool is29Bit;

  /// Source string the response parser reports for this module's frames.
  String get source => is29Bit ? _hex(responseId, 8) : _hex(responseId, 3);
  String get requestHex => is29Bit ? _hex(requestId, 8) : _hex(requestId, 3);

  /// Standard OBD modules answer 8 ids above the request id (11-bit) or
  /// swap source and target (29-bit). Anything else needs the adapter's
  /// flow-control header set by hand.
  bool get standardPair => is29Bit
      ? (requestId & 0xFFFF0000) == 0x18DA0000 &&
          (responseId & 0xFFFF0000) == 0x18DA0000 &&
          ((requestId >> 8) & 0xFF) == (responseId & 0xFF) &&
          (requestId & 0xFF) == ((responseId >> 8) & 0xFF)
      : responseId - requestId == 8;

  /// The emissions module that answered an OBD request from [source]
  /// (e.g. 7E8 or 18DAF110), or null when [source] is not a standard OBD
  /// response address.
  static UdsTarget? fromObdSource(String source, {String? name}) {
    final id = int.tryParse(source, radix: 16);
    if (id == null) return null;
    if (source.length == 3 && id >= 0x7E8 && id <= 0x7EF) {
      return UdsTarget(name: name ?? 'Module $source', requestId: id - 8, responseId: id);
    }
    if (source.length == 8 && (id & 0xFFFFFF00) == 0x18DAF100) {
      final ecu = id & 0xFF;
      return UdsTarget(name: name ?? 'Module $source', requestId: 0x18DA00F1 | (ecu << 8), responseId: id, is29Bit: true);
    }
    return null;
  }

  /// Adapter commands that address this module.
  List<String> setupCommands({required bool receiveFilter, required bool flowControl}) {
    final cmds = <String>[];
    if (is29Bit) {
      cmds
        ..add('ATCP${_hex(requestId >> 24, 2)}')
        ..add('ATSH${_hex(requestId & 0xFFFFFF, 6)}');
    } else {
      cmds.add('ATSH$requestHex');
    }
    if (receiveFilter) cmds.add('ATCRA$source');
    if (!standardPair) {
      if (!flowControl) {
        throw UnsupportedError('$name uses a non-standard address pair, which needs flow-control settings this adapter does not support.');
      }
      cmds
        ..add('ATFCSH$requestHex')
        ..add('ATFCSD300000')
        ..add('ATFCSM1');
    }
    return cmds;
  }

  /// Commands that return the adapter to OBD functional addressing.
  static List<String> restoreCommands(bool is29Bit, {required bool receiveFilter, required bool flowControl}) => [
        if (is29Bit) ...['ATCP18', 'ATSHDB33F1'] else 'ATSH7DF',
        if (receiveFilter) 'ATCRA',
        if (flowControl) 'ATFCSM0',
      ];

  static String _hex(int v, int width) => v.toRadixString(16).toUpperCase().padLeft(width, '0');

  @override
  String toString() => '$name ($requestHex → $source)';
}
