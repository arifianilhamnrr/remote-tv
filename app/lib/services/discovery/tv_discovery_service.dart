import 'dart:async';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/models/tv_device.dart';

/// Discovers Android TVs on the local Wi-Fi via mDNS (`_androidtvremote2._tcp`,
/// `_adb._tcp`, `_adb-tls-connect._tcp`) and falls back to parallel subnet TCP
/// port probing when routers drop multicast packets.
final class TvDiscoveryService {
  static const _multicastChannel = MethodChannel('dev.remotetv/multicast');
  static const _atvServiceType = '_androidtvremote2._tcp';
  static const _adbServiceType = '_adb._tcp';
  static const _adbTlsServiceType = '_adb-tls-connect._tcp';

  final Map<String, _DiscoveredBuilder> _found = <String, _DiscoveredBuilder>{};
  final StreamController<List<DiscoveredTv>> _controller =
      StreamController<List<DiscoveredTv>>.broadcast();

  BonsoirDiscovery? _atvDiscovery;
  BonsoirDiscovery? _adbDiscovery;
  BonsoirDiscovery? _adbTlsDiscovery;
  bool _scanning = false;

  Stream<List<DiscoveredTv>> get results => _controller.stream;
  bool get isScanning => _scanning;
  List<DiscoveredTv> get currentResults =>
      _found.values.map((b) => b.build()).toList()
        ..sort((a, b) => a.name.compareTo(b.name));

  Future<void> startMdnsScan({
    Duration duration = const Duration(seconds: 10),
  }) async {
    await stopScan();
    _found.clear();
    _scanning = true;
    _emit();

    await _acquireMulticastLock();

    await Future.wait([
      _startType(_atvServiceType, isAtv: true),
      _startType(_adbServiceType, isAtv: false),
      _startType(_adbTlsServiceType, isAtv: false),
    ]);

    unawaited(
      Future<void>.delayed(duration, () async {
        if (_scanning) {
          await stopScan();
        }
      }),
    );
  }

  Future<void> _startType(String type, {required bool isAtv}) async {
    try {
      final discovery = BonsoirDiscovery(type: type);
      if (isAtv) {
        _atvDiscovery = discovery;
      } else if (type == _adbServiceType) {
        _adbDiscovery = discovery;
      } else {
        _adbTlsDiscovery = discovery;
      }
      await discovery.initialize();
      discovery.eventStream?.listen((event) {
        if (event is BonsoirDiscoveryServiceFoundEvent) {
          unawaited(event.service.resolve(discovery.serviceResolver));
        } else if (event is BonsoirDiscoveryServiceResolvedEvent) {
          final service = event.service;
          final host = _pickBestHost(service);
          if (host == null || host.isEmpty) return;
          final builder = _found.putIfAbsent(
            host,
            () => _DiscoveredBuilder(host: host, name: service.name),
          );
          if (service.name.isNotEmpty) {
            builder.name = service.name;
          }
          if (isAtv) {
            builder.atvPort = service.port;
          } else {
            builder.adbPort = service.port;
          }
          _emit();
        }
      });
      await discovery.start();
    } catch (_) {
      // mDNS may be unavailable on restricted/headless environments.
    }
  }

  /// Probes local IPv4 `/24` subnet for open ATV (`6466`) and ADB (`5555`) ports.
  Future<void> runSubnetFallbackScan({
    Duration connectTimeout = const Duration(milliseconds: 300),
  }) async {
    _scanning = true;
    _emit();
    try {
      final localIp = await _findLocalIpv4();
      if (localIp == null) return;
      final parts = localIp.split('.');
      if (parts.length != 4) return;
      final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
      final selfOctet = int.tryParse(parts[3]);

      const batchSize = 32;
      for (var start = 1; start <= 254; start += batchSize) {
        if (!_scanning) break;
        final futures = <Future<void>>[];
        final end = (start + batchSize - 1).clamp(1, 254);
        for (var i = start; i <= end; i++) {
          if (i == selfOctet) continue;
          final ip = '$prefix.$i';
          futures.add(_probeHost(ip, connectTimeout));
        }
        await Future.wait(futures);
      }
    } finally {
      _scanning = false;
      _emit();
    }
  }

  Future<void> _probeHost(String ip, Duration timeout) async {
    final atvOpen = await _canTcpConnect(ip, 6466, timeout);
    final adbOpen = await _canTcpConnect(ip, 5555, timeout);
    if (!atvOpen && !adbOpen) return;

    final builder = _found.putIfAbsent(
      ip,
      () => _DiscoveredBuilder(host: ip, name: 'Android TV ($ip)'),
    );
    if (atvOpen) builder.atvPort ??= 6466;
    if (adbOpen) builder.adbPort ??= 5555;
    _emit();
  }

  Future<bool> _canTcpConnect(String host, int port, Duration timeout) async {
    try {
      final s = await Socket.connect(host, port, timeout: timeout);
      await s.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _findLocalIpv4() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        if (!addr.isLoopback && !addr.address.startsWith('169.254.')) {
          return addr.address;
        }
      }
    }
    return null;
  }

  Future<void> stopScan() async {
    _scanning = false;
    try {
      await _atvDiscovery?.stop();
    } catch (_) {}
    try {
      await _adbDiscovery?.stop();
    } catch (_) {}
    try {
      await _adbTlsDiscovery?.stop();
    } catch (_) {}
    _atvDiscovery = null;
    _adbDiscovery = null;
    _adbTlsDiscovery = null;
    await _releaseMulticastLock();
  }

  Future<void> _acquireMulticastLock() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _multicastChannel.invokeMethod<void>('acquire');
    } catch (_) {}
  }

  Future<void> _releaseMulticastLock() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _multicastChannel.invokeMethod<void>('release');
    } catch (_) {}
  }

  static String? _pickBestHost(BonsoirService service) {
    for (final addr in service.hostAddresses) {
      if (addr.isEmpty) continue;
      final parsed = InternetAddress.tryParse(addr);
      if (parsed?.type == InternetAddressType.IPv4) return addr;
    }
    for (final addr in service.hostAddresses) {
      if (addr.isNotEmpty) return addr;
    }
    final hostname = service.hostname;
    if (hostname != null && hostname.isNotEmpty) return hostname;
    return null;
  }

  void _emit() {
    if (!_controller.isClosed) {
      _controller.add(currentResults);
    }
  }

  Future<void> dispose() async {
    await stopScan();
    await _controller.close();
  }
}

final class _DiscoveredBuilder {
  _DiscoveredBuilder({required this.host, required this.name});

  final String host;
  String name;
  int? atvPort;
  int? adbPort;

  DiscoveredTv build() => DiscoveredTv(
        name: name,
        host: host,
        atvPort: atvPort,
        adbPort: adbPort,
      );
}
