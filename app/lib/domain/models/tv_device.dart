import 'package:flutter/foundation.dart';

/// Saved Android TV profile persisting discovered endpoints and pairing state.
@immutable
final class TvDevice {
  const TvDevice({
    required this.id,
    required this.name,
    required this.host,
    this.atvPort = 6466,
    this.atvPairingPort = 6467,
    this.adbPort = 5555,
    this.atvPaired = false,
    this.adbAuthorized = false,
    this.model,
    this.lastConnectedAt,
  });

  final String id;
  final String name;
  final String host;
  final int atvPort;
  final int atvPairingPort;
  final int adbPort;
  final bool atvPaired;
  final bool adbAuthorized;
  final String? model;
  final DateTime? lastConnectedAt;

  TvDevice copyWith({
    String? name,
    String? host,
    int? atvPort,
    int? atvPairingPort,
    int? adbPort,
    bool? atvPaired,
    bool? adbAuthorized,
    String? model,
    DateTime? lastConnectedAt,
  }) {
    return TvDevice(
      id: id,
      name: name ?? this.name,
      host: host ?? this.host,
      atvPort: atvPort ?? this.atvPort,
      atvPairingPort: atvPairingPort ?? this.atvPairingPort,
      adbPort: adbPort ?? this.adbPort,
      atvPaired: atvPaired ?? this.atvPaired,
      adbAuthorized: adbAuthorized ?? this.adbAuthorized,
      model: model ?? this.model,
      lastConnectedAt: lastConnectedAt ?? this.lastConnectedAt,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'atvPort': atvPort,
        'atvPairingPort': atvPairingPort,
        'adbPort': adbPort,
        'atvPaired': atvPaired,
        'adbAuthorized': adbAuthorized,
        'model': model,
        'lastConnectedAt': lastConnectedAt?.toIso8601String(),
      };

  factory TvDevice.fromJson(Map<String, Object?> json) {
    final ts = json['lastConnectedAt'] as String?;
    return TvDevice(
      id: json['id'] as String,
      name: json['name'] as String,
      host: json['host'] as String,
      atvPort: (json['atvPort'] as num?)?.toInt() ?? 6466,
      atvPairingPort: (json['atvPairingPort'] as num?)?.toInt() ?? 6467,
      adbPort: (json['adbPort'] as num?)?.toInt() ?? 5555,
      atvPaired: json['atvPaired'] as bool? ?? false,
      adbAuthorized: json['adbAuthorized'] as bool? ?? false,
      model: json['model'] as String?,
      lastConnectedAt: ts == null ? null : DateTime.tryParse(ts),
    );
  }
}

/// Ephemeral TV candidate discovered via mDNS or subnet scan.
@immutable
final class DiscoveredTv {
  const DiscoveredTv({
    required this.name,
    required this.host,
    this.atvPort,
    this.adbPort,
  });

  final String name;
  final String host;
  final int? atvPort;
  final int? adbPort;

  bool get supportsAtv => atvPort != null;
  bool get supportsAdb => adbPort != null;
}
