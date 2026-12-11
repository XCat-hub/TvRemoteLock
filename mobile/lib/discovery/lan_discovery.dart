import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:multicast_dns/multicast_dns.dart';

/// A TV discovered on the local network via mDNS (`_tvremotelock._tcp`).
class DiscoveredTv {
  const DiscoveredTv({
    required this.deviceId,
    required this.deviceName,
    required this.host,
    required this.port,
    required this.protocolVersion,
  });

  final String deviceId;
  final String deviceName;
  final String host;
  final int port;
  final int protocolVersion;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiscoveredTv &&
          deviceId == other.deviceId &&
          deviceName == other.deviceName &&
          host == other.host &&
          port == other.port &&
          protocolVersion == other.protocolVersion;

  @override
  int get hashCode =>
      Object.hash(deviceId, deviceName, host, port, protocolVersion);
}

/// Discovers TVs advertising `_tvremotelock._tcp` on the local network.
///
/// On Android, prefers the native `NsdManager` event channel implemented in
/// `MainActivity.kt` (matching TV-side NSD registration), and falls back to
/// pure-Dart `multicast_dns` with `WifiManager.MulticastLock` on other
/// platforms or if NSD fails. Never throws unhandled errors to crash the UI.
class LanDiscovery {
  LanDiscovery({
    MethodChannel? multicastChannel,
    EventChannel? nsdChannel,
    this.useNativeAndroidNsd,
  })  : _multicastChannel =
            multicastChannel ?? const MethodChannel('com.tvremotelock.mobile/multicast'),
        _nsdChannel = nsdChannel ?? const EventChannel('com.tvremotelock.mobile/nsd');

  static const serviceType = '_tvremotelock._tcp';
  static const _mdnsQueryName = '_tvremotelock._tcp.local';

  final MethodChannel _multicastChannel;
  final EventChannel _nsdChannel;
  final bool? useNativeAndroidNsd;

  bool get _shouldUseNativeNsd {
    if (useNativeAndroidNsd != null) return useNativeAndroidNsd!;
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  /// Starts browsing `_tvremotelock._tcp` and emits deduplicated lists of
  /// discovered TVs in real time.
  Stream<List<DiscoveredTv>> scan() {
    late StreamController<List<DiscoveredTv>> controller;
    StreamSubscription<dynamic>? nsdSub;
    var cancelled = false;
    var fallbackStarted = false;
    MDnsClient? mdnsClient;
    Timer? periodicTimer;

    Future<void> stopMdnsFallback() async {
      periodicTimer?.cancel();
      periodicTimer = null;
      mdnsClient?.stop();
      mdnsClient = null;
      await _releaseMulticastLock();
    }

    Future<void> runMdnsFallback() async {
      if (cancelled || fallbackStarted) return;
      fallbackStarted = true;
      final found = <String, DiscoveredTv>{};

      Future<void> performLookup() async {
        if (cancelled) return;
        MDnsClient? client;
        try {
          await _acquireMulticastLock();
          client = MDnsClient();
          mdnsClient = client;
          await client.start();

          await for (final PtrResourceRecord ptr in client.lookup<PtrResourceRecord>(
            ResourceRecordQuery.serverPointer(_mdnsQueryName),
            timeout: const Duration(seconds: 3),
          )) {
            if (cancelled) break;
            SrvResourceRecord? srv;
            await for (final SrvResourceRecord record in client.lookup<SrvResourceRecord>(
              ResourceRecordQuery.service(ptr.domainName),
              timeout: const Duration(seconds: 2),
            )) {
              srv = record;
              break;
            }
            if (srv == null || srv.port <= 0) continue;

            final txtAttrs = <String, String>{};
            await for (final TxtResourceRecord txt in client.lookup<TxtResourceRecord>(
              ResourceRecordQuery.text(ptr.domainName),
              timeout: const Duration(seconds: 2),
            )) {
              for (final line in txt.text.split('\n')) {
                final sep = line.indexOf('=');
                if (sep > 0) {
                  txtAttrs[line.substring(0, sep).trim()] =
                      line.substring(sep + 1).trim();
                }
              }
            }

            String? host;
            await for (final IPAddressResourceRecord ip
                in client.lookup<IPAddressResourceRecord>(
              ResourceRecordQuery.addressIPv4(srv.target),
              timeout: const Duration(seconds: 2),
            )) {
              if (ip.address.type == InternetAddressType.IPv4 &&
                  !ip.address.isLoopback) {
                host = ip.address.address;
                break;
              }
            }
            if (host == null) continue;

            final fallbackName = ptr.domainName.split('.').first;
            final deviceId =
                (txtAttrs['deviceId']?.isNotEmpty ?? false)
                    ? txtAttrs['deviceId']!
                    : '$host:${srv.port}';
            final deviceName =
                (txtAttrs['deviceName']?.isNotEmpty ?? false)
                    ? txtAttrs['deviceName']!
                    : fallbackName;
            final protocolVersion =
                int.tryParse(txtAttrs['protocolVersion'] ?? '') ?? 1;

            found[deviceId] = DiscoveredTv(
              deviceId: deviceId,
              deviceName: deviceName,
              host: host,
              port: srv.port,
              protocolVersion: protocolVersion,
            );
            if (!controller.isClosed) {
              controller.add(_sortedDevices(found.values));
            }
          }
        } catch (_) {
          // Gracefully degrade on platforms or networks blocking multicast.
          if (!controller.isClosed && found.isEmpty) {
            controller.add(const []);
          }
        } finally {
          client?.stop();
          if (identical(mdnsClient, client)) {
            mdnsClient = null;
          }
        }
      }

      await performLookup();
      if (!cancelled) {
        periodicTimer = Timer.periodic(
          const Duration(seconds: 5),
          (_) => unawaited(performLookup()),
        );
      }
    }

    controller = StreamController<List<DiscoveredTv>>(
      onListen: () {
        if (_shouldUseNativeNsd) {
          try {
            nsdSub = _nsdChannel.receiveBroadcastStream().listen(
              (dynamic event) {
                if (cancelled || controller.isClosed) return;
                final parsed = _parseNativeEvents(event);
                controller.add(parsed);
              },
              onError: (_) {
                // Fall back to pure-Dart mDNS if NSD fails.
                unawaited(runMdnsFallback());
              },
            );
          } catch (_) {
            unawaited(runMdnsFallback());
          }
        } else {
          unawaited(runMdnsFallback());
        }
      },
      onCancel: () async {
        cancelled = true;
        await nsdSub?.cancel();
        await stopMdnsFallback();
      },
    );

    return controller.stream;
  }

  /// Performs a quick one-shot snapshot lookup (used during channel selection).
  Future<List<DiscoveredTv>> discoverOnce({
    Duration timeout = const Duration(milliseconds: 1200),
  }) async {
    var latest = const <DiscoveredTv>[];
    StreamSubscription<List<DiscoveredTv>>? sub;
    try {
      final completer = Completer<void>();
      sub = scan().listen(
        (list) {
          latest = list;
        },
        onError: (_) {},
      );
      Timer(timeout, () {
        if (!completer.isCompleted) completer.complete();
      });
      await completer.future;
    } catch (_) {
      // Ignore errors and return whatever was found.
    } finally {
      await sub?.cancel();
    }
    return latest;
  }

  List<DiscoveredTv> _parseNativeEvents(dynamic event) {
    if (event is! List) return const [];
    final byId = <String, DiscoveredTv>{};
    for (final raw in event) {
      if (raw is! Map) continue;
      final host = raw['host']?.toString() ?? '';
      final port = raw['port'] is num ? (raw['port'] as num).toInt() : 0;
      if (host.isEmpty || port <= 0) continue;

      final rawId = raw['deviceId']?.toString() ?? '';
      final deviceId = rawId.isNotEmpty ? rawId : '$host:$port';
      final rawName = raw['deviceName']?.toString() ?? '';
      final deviceName = rawName.isNotEmpty ? rawName : deviceId;
      final protocolVersion = raw['protocolVersion'] is num
          ? (raw['protocolVersion'] as num).toInt()
          : int.tryParse(raw['protocolVersion']?.toString() ?? '') ?? 1;

      byId[deviceId] = DiscoveredTv(
        deviceId: deviceId,
        deviceName: deviceName,
        host: host,
        port: port,
        protocolVersion: protocolVersion,
      );
    }
    return _sortedDevices(byId.values);
  }

  List<DiscoveredTv> _sortedDevices(Iterable<DiscoveredTv> devices) {
    final list = devices.toList()
      ..sort(
        (a, b) => a.deviceName.toLowerCase().compareTo(
              b.deviceName.toLowerCase(),
            ),
      );
    return list;
  }

  Future<void> _acquireMulticastLock() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _multicastChannel.invokeMethod<bool>('acquire');
    } catch (_) {
      // Best-effort lock acquisition.
    }
  }

  Future<void> _releaseMulticastLock() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _multicastChannel.invokeMethod<bool>('release');
    } catch (_) {
      // Best-effort lock release.
    }
  }
}
