/// Manufacturer profiles: verified module addresses and identifiers that
/// let the app read modules beyond the emissions ECUs (for example ABS,
/// airbag or body modules).
///
/// A profile only lists where a module is and which identifiers it has. It
/// can never add a service: the app reads with UDS 0x19 and 0x22 only,
/// whatever a profile says. Each profile must name where its data was
/// verified; a profile without that is rejected, because unverified
/// addresses would be guesses.
library;

import 'dart:convert';

import 'uds_target.dart';

class ProfileFormatException implements Exception {
  ProfileFormatException(this.message);
  final String message;
  @override
  String toString() => 'Invalid manufacturer profile: $message';
}

class ProfileModule {
  ProfileModule({required this.target, this.dids = const {}});
  final UdsTarget target;

  /// Module-specific identifiers with their names.
  final Map<int, String> dids;
}

class ManufacturerProfile {
  ManufacturerProfile({
    required this.id,
    required this.name,
    required this.wmis,
    required this.verifiedSource,
    required this.verifiedDate,
    required this.modules,
  });

  final String id;
  final String name;

  /// VIN world manufacturer identifiers (first three VIN characters) this
  /// profile applies to.
  final List<String> wmis;

  /// Where the addresses were verified (a vehicle and tool, or a document).
  final String verifiedSource;
  final String verifiedDate;
  final List<ProfileModule> modules;

  bool appliesTo(String? vin) => vin != null && vin.length >= 3 && wmis.contains(vin.substring(0, 3).toUpperCase());
}

const profileFormatVersion = 1;

/// Parses and validates one profile. Throws [ProfileFormatException].
ManufacturerProfile parseManufacturerProfile(String json) {
  final Object? root;
  try {
    root = jsonDecode(json);
  } on FormatException catch (e) {
    throw ProfileFormatException('not JSON (${e.message})');
  }
  if (root is! Map<String, dynamic>) throw ProfileFormatException('top level must be an object');
  if (root['format'] != profileFormatVersion) {
    throw ProfileFormatException('format must be $profileFormatVersion');
  }
  String str(Map<String, dynamic> m, String k) {
    final v = m[k];
    if (v is! String || v.trim().isEmpty) throw ProfileFormatException('"$k" is required');
    return v.trim();
  }

  if (root.containsKey('services')) {
    throw ProfileFormatException('profiles cannot list services; the app only reads (UDS 0x19 and 0x22)');
  }
  final verified = root['verified'];
  if (verified is! Map<String, dynamic>) {
    throw ProfileFormatException('"verified" (source and date) is required');
  }
  final wmis = root['wmis'];
  if (wmis is! List || wmis.isEmpty || wmis.any((w) => w is! String || w.length != 3)) {
    throw ProfileFormatException('"wmis" must list 3-character VIN prefixes');
  }
  final mods = root['modules'];
  if (mods is! List || mods.isEmpty) throw ProfileFormatException('"modules" must list at least one module');

  int hexId(Map<String, dynamic> m, String k, int maxLen) {
    final s = str(m, k);
    final v = int.tryParse(s, radix: 16);
    if (v == null || s.length > maxLen) throw ProfileFormatException('"$k" must be a hex CAN id');
    return v;
  }

  final modules = <ProfileModule>[];
  for (final m in mods) {
    if (m is! Map<String, dynamic>) throw ProfileFormatException('each module must be an object');
    final bus = str(m, 'bus');
    if (bus != 'can11' && bus != 'can29') throw ProfileFormatException('"bus" must be can11 or can29');
    final is29 = bus == 'can29';
    final target = UdsTarget(
      name: str(m, 'name'),
      requestId: hexId(m, 'requestId', is29 ? 8 : 3),
      responseId: hexId(m, 'responseId', is29 ? 8 : 3),
      is29Bit: is29,
    );
    if (!is29 && (target.requestId > 0x7FF || target.responseId > 0x7FF)) {
      throw ProfileFormatException('${target.name}: 11-bit ids must be at most 7FF');
    }
    if (!is29 && (target.requestId == 0x7DF)) {
      throw ProfileFormatException('${target.name}: 7DF is the functional address, not a module');
    }
    final dids = <int, String>{};
    final rawDids = m['dids'] ?? const <String, dynamic>{};
    if (rawDids is! Map<String, dynamic>) throw ProfileFormatException('${target.name}: "dids" must be an object');
    for (final e in rawDids.entries) {
      final id = int.tryParse(e.key, radix: 16);
      if (id == null || e.key.length != 4 || e.value is! String) {
        throw ProfileFormatException('${target.name}: DID keys are 4 hex digits with a name');
      }
      dids[id] = e.value as String;
    }
    modules.add(ProfileModule(target: target, dids: dids));
  }
  return ManufacturerProfile(
    id: str(root, 'id'),
    name: str(root, 'name'),
    wmis: [for (final w in wmis) (w as String).toUpperCase()],
    verifiedSource: str(verified, 'source'),
    verifiedDate: str(verified, 'date'),
    modules: modules,
  );
}
