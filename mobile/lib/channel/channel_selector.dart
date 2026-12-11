import 'package:http/http.dart' as http;

import '../discovery/lan_discovery.dart';
import '../models/tv_models.dart';
import 'lan_channel.dart';

/// Probe function signature used by [ChannelSelector] to test LAN reachability.
typedef LanInfoProbe = Future<TvInfo?> Function({
  required String host,
  required int port,
  required String expectedDeviceId,
  Duration timeout,
});

/// Reason why a TV is currently unreachable.
enum UnreachableReason {
  missingCredentials,
  lanNotReachable,
  notSignedIn,
  notBoundToAccount,
}

/// Detailed result of channel selection for a TV (docs/implementation.md 6.3).
class ChannelResolution {
  const ChannelResolution({
    required this.kind,
    this.lanHost,
    this.lanPort,
    this.probedInfo,
    this.unreachableReason,
  });

  final TvChannelKind kind;
  final String? lanHost;
  final int? lanPort;
  final TvInfo? probedInfo;
  final UnreachableReason? unreachableReason;
}

/// Selects the active channel for each TV according to docs/implementation.md 6.3:
/// 1) Has LAN token AND `/info` is reachable within 1.5s with matching `deviceId` -> `lan`
/// 2) Account signed in AND TV bound to current account -> `remote`
/// 3) Otherwise -> `unreachable`
class ChannelSelector {
  ChannelSelector({
    this.probe,
    this.httpClient,
    this.probeTimeout = const Duration(milliseconds: 1500),
  });

  final LanInfoProbe? probe;
  final http.Client? httpClient;
  final Duration probeTimeout;

  /// Pure synchronous priority check when reachability is already known.
  TvChannelKind select({
    required TvDeviceEntry device,
    required bool lanReachable,
    required bool accountSignedIn,
  }) {
    if (device.hasLanToken && lanReachable) return TvChannelKind.lan;
    if (accountSignedIn && device.boundToAccount) return TvChannelKind.remote;
    return TvChannelKind.unreachable;
  }

  /// Evaluates LAN reachability (checking discovered mDNS entry first, then
  /// last known LAN address) and selects the best channel per section 6.3.
  Future<ChannelResolution> resolve({
    required TvDeviceEntry device,
    required bool accountSignedIn,
    List<DiscoveredTv> discoveredTvs = const [],
  }) async {
    if (device.hasLanToken) {
      final candidates = <(String, int)>[];

      // 1. Prefer currently discovered mDNS address matching deviceId.
      for (final discovered in discoveredTvs) {
        if (discovered.deviceId == device.deviceId) {
          candidates.add((discovered.host, discovered.port));
        }
      }

      // 2. Fallback to last known LAN address if distinct.
      if (device.lastLanHost != null &&
          device.lastLanHost!.isNotEmpty &&
          device.lastLanPort != null &&
          device.lastLanPort! > 0) {
        final pair = (device.lastLanHost!, device.lastLanPort!);
        if (!candidates.contains(pair)) {
          candidates.add(pair);
        }
      }

      for (final (host, port) in candidates) {
        final info = await _runProbe(
          host: host,
          port: port,
          expectedDeviceId: device.deviceId,
        );
        if (info != null && info.deviceId == device.deviceId) {
          return ChannelResolution(
            kind: TvChannelKind.lan,
            lanHost: host,
            lanPort: port,
            probedInfo: info,
          );
        }
      }
    }

    if (accountSignedIn && device.boundToAccount) {
      return const ChannelResolution(kind: TvChannelKind.remote);
    }

    UnreachableReason reason;
    if (device.boundToAccount && !accountSignedIn) {
      reason = UnreachableReason.notSignedIn;
    } else if (device.hasLanToken) {
      reason = UnreachableReason.lanNotReachable;
    } else if (accountSignedIn && !device.boundToAccount) {
      reason = UnreachableReason.notBoundToAccount;
    } else {
      reason = UnreachableReason.missingCredentials;
    }

    return ChannelResolution(
      kind: TvChannelKind.unreachable,
      unreachableReason: reason,
    );
  }

  Future<TvInfo?> _runProbe({
    required String host,
    required int port,
    required String expectedDeviceId,
  }) {
    if (probe != null) {
      return probe!(
        host: host,
        port: port,
        expectedDeviceId: expectedDeviceId,
        timeout: probeTimeout,
      );
    }
    return LanChannel.probeInfo(
      host: host,
      port: port,
      expectedDeviceId: expectedDeviceId,
      timeout: probeTimeout,
      client: httpClient,
    );
  }
}
