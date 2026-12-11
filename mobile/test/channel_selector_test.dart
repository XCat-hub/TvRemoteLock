import 'package:flutter_test/flutter_test.dart';
import 'package:tvremotelock_mobile/channel/channel_selector.dart';
import 'package:tvremotelock_mobile/discovery/lan_discovery.dart';
import 'package:tvremotelock_mobile/models/tv_models.dart';
import 'package:tvremotelock_mobile/storage/tv_list_store.dart';

void main() {
  group('ChannelSelector', () {
    const dualDevice = TvDeviceEntry(
      deviceId: 'dev-1',
      deviceName: 'Living Room TV',
      hasLanToken: true,
      lastLanHost: '192.168.1.50',
      lastLanPort: 8765,
      boundToAccount: true,
    );

    test('select() prefers LAN over Remote and returns unreachable otherwise', () {
      final selector = ChannelSelector();
      expect(
        selector.select(
          device: dualDevice,
          lanReachable: true,
          accountSignedIn: true,
        ),
        TvChannelKind.lan,
      );
      expect(
        selector.select(
          device: dualDevice,
          lanReachable: false,
          accountSignedIn: true,
        ),
        TvChannelKind.remote,
      );
      expect(
        selector.select(
          device: dualDevice,
          lanReachable: false,
          accountSignedIn: false,
        ),
        TvChannelKind.unreachable,
      );
    });

    test('resolve() prefers discovered mDNS host when reachable with matching deviceId', () async {
      final probedHosts = <String>[];
      final selector = ChannelSelector(
        probe: ({
          required String host,
          required int port,
          required String expectedDeviceId,
          Duration timeout = const Duration(milliseconds: 1500),
        }) async {
          probedHosts.add('$host:$port');
          if (host == '192.168.1.99') {
            return const TvInfo(
              deviceId: 'dev-1',
              deviceName: 'Living Room TV',
              appVersion: '0.2.0',
              protocolVersion: 1,
            );
          }
          return null;
        },
      );

      final result = await selector.resolve(
        device: dualDevice,
        accountSignedIn: true,
        discoveredTvs: const [
          DiscoveredTv(
            deviceId: 'dev-1',
            deviceName: 'Living Room TV',
            host: '192.168.1.99',
            port: 8766,
            protocolVersion: 1,
          ),
        ],
      );

      expect(result.kind, TvChannelKind.lan);
      expect(result.lanHost, '192.168.1.99');
      expect(result.lanPort, 8766);
      expect(probedHosts, ['192.168.1.99:8766']);
    });

    test('resolve() falls back to lastLanHost when not in discovery list', () async {
      final selector = ChannelSelector(
        probe: ({
          required String host,
          required int port,
          required String expectedDeviceId,
          Duration timeout = const Duration(milliseconds: 1500),
        }) async {
          if (host == '192.168.1.50' && port == 8765) {
            return const TvInfo(
              deviceId: 'dev-1',
              deviceName: 'Living Room TV',
              appVersion: '0.1.0',
              protocolVersion: 1,
            );
          }
          return null;
        },
      );

      final result = await selector.resolve(
        device: dualDevice,
        accountSignedIn: false,
      );

      expect(result.kind, TvChannelKind.lan);
      expect(result.lanHost, '192.168.1.50');
      expect(result.lanPort, 8765);
    });

    test('resolve() rejects mismatched deviceId and falls back to Remote', () async {
      final selector = ChannelSelector(
        probe: ({
          required String host,
          required int port,
          required String expectedDeviceId,
          Duration timeout = const Duration(milliseconds: 1500),
        }) async {
          return const TvInfo(
            deviceId: 'different-tv-id',
            deviceName: 'Bedroom TV',
            appVersion: '0.1.0',
            protocolVersion: 1,
          );
        },
      );

      final result = await selector.resolve(
        device: dualDevice,
        accountSignedIn: true,
      );

      expect(result.kind, TvChannelKind.remote);
    });

    test('resolve() returns unreachable with reason when LAN fails and not signed in', () async {
      final selector = ChannelSelector(
        probe: ({
          required String host,
          required int port,
          required String expectedDeviceId,
          Duration timeout = const Duration(milliseconds: 1500),
        }) async =>
            null,
      );

      final result = await selector.resolve(
        device: dualDevice,
        accountSignedIn: false,
      );

      expect(result.kind, TvChannelKind.unreachable);
      expect(result.unreachableReason, UnreachableReason.notSignedIn);
    });

    test('resolve() returns unreachable when only LAN token exists and probe fails', () async {
      const lanOnlyDevice = TvDeviceEntry(
        deviceId: 'dev-lan',
        deviceName: 'Kids TV',
        hasLanToken: true,
        lastLanHost: '192.168.1.20',
        lastLanPort: 8765,
        boundToAccount: false,
      );
      final selector = ChannelSelector(
        probe: ({
          required String host,
          required int port,
          required String expectedDeviceId,
          Duration timeout = const Duration(milliseconds: 1500),
        }) async =>
            null,
      );

      final result = await selector.resolve(
        device: lanOnlyDevice,
        accountSignedIn: true,
      );

      expect(result.kind, TvChannelKind.unreachable);
      expect(result.unreachableReason, UnreachableReason.lanNotReachable);
    });
  });

  group('TvListStore', () {
    test('persists devices, secure LAN tokens, session token, and merges server devices', () async {
      final kv = MemoryKeyValueStorage();
      final secure = MemorySecureKeyStorage();

      final store = TvListStore(kvStorage: kv, secureStorage: secure);
      await store.load();
      expect(store.serverBaseUrl, kDefaultServerBaseUrl);

      await store.upsert(
        const TvDeviceEntry(
          deviceId: 'dev-1',
          deviceName: 'Living Room TV',
          hasLanToken: true,
          lastLanHost: '192.168.1.10',
          lastLanPort: 8765,
        ),
      );
      await store.saveLanToken('dev-1', 'secret-lan-token');
      await store.saveSessionToken('session-abc');
      await store.setServerBaseUrl('https://custom.example.com/');

      // Merge server devices: updates dev-1 keeping LAN info, adds dev-2.
      await store.mergeServerDevices(const [
        ServerDeviceSummary(
          deviceId: 'dev-1',
          deviceName: 'Living Room TV Renamed',
          online: true,
          appVersion: '0.3.0',
        ),
        ServerDeviceSummary(
          deviceId: 'dev-2',
          deviceName: 'Playroom TV',
          online: false,
          appVersion: '0.3.0',
        ),
      ]);

      // Reload into a fresh store instance to verify persistence.
      final reloaded = TvListStore(kvStorage: kv, secureStorage: secure);
      await reloaded.load();

      expect(reloaded.serverBaseUrl, 'https://custom.example.com');
      expect(reloaded.sessionToken, 'session-abc');
      expect(reloaded.devices, hasLength(2));

      final dev1 = reloaded.findById('dev-1')!;
      expect(dev1.deviceName, 'Living Room TV Renamed');
      expect(dev1.hasLanToken, true);
      expect(dev1.lastLanHost, '192.168.1.10');
      expect(dev1.lastLanPort, 8765);
      expect(dev1.boundToAccount, true);
      expect(await reloaded.getLanToken('dev-1'), 'secret-lan-token');

      final dev2 = reloaded.findById('dev-2')!;
      expect(dev2.hasLanToken, false);
      expect(dev2.boundToAccount, true);

      // Clearing account bindings keeps LAN-paired dev-1 and removes remote-only dev-2.
      await reloaded.clearAccountBindings();
      expect(reloaded.hasSessionToken, false);
      expect(reloaded.devices, hasLength(1));
      expect(reloaded.findById('dev-1')!.boundToAccount, false);
      expect(reloaded.findById('dev-1')!.hasLanToken, true);
      expect(reloaded.findById('dev-2'), isNull);
    });
  });
}
