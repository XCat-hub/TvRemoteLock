import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tvremotelock_mobile/account/account_service.dart';
import 'package:tvremotelock_mobile/api/tv_api.dart';
import 'package:tvremotelock_mobile/channel/lan_channel.dart';
import 'package:tvremotelock_mobile/channel/remote_channel.dart';
import 'package:tvremotelock_mobile/models/tv_models.dart';
import 'package:tvremotelock_mobile/state/app_controller.dart';
import 'package:tvremotelock_mobile/storage/tv_list_store.dart';

Map<String, dynamic> _sampleStatusJson({
  String state = 'unlocked',
  String? lockReason,
  int bonusSeconds = 0,
}) =>
    {
      'date': '2026-12-08',
      'enabled': true,
      'limitMinutes': 120,
      'usedSeconds': 3600,
      'bonusSeconds': bonusSeconds,
      'remainingSeconds': 3600 + bonusSeconds,
      'state': state,
      'lockReason': lockReason,
      'protection': {'accessibility': true, 'selfHeal': false},
      'deviceName': 'Living Room TV',
      'deviceTimeMs': 1796700000000,
    };

void main() {
  group('TvApiClient over LanChannel', () {
    test('calls all 10 TV endpoints with expected paths, methods, and headers', () async {
      final calls = <String>[];
      final client = MockClient((request) async {
        calls.add('${request.method} ${request.url.path}${request.url.hasQuery ? '?${request.url.query}' : ''}');

        if (request.url.path == '/api/tv/info') {
          return http.Response(
            jsonEncode({
              'deviceId': 'dev-1',
              'deviceName': 'Living Room TV',
              'appVersion': '0.1.0',
              'protocolVersion': 1,
            }),
            200,
          );
        }
        if (request.url.path == '/api/tv/auth/login') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['pin'], '1234');
          return http.Response(jsonEncode({'token': 'lan-tok-1'}), 200);
        }

        // Authenticated endpoints must carry the Bearer token.
        expect(request.headers['authorization'], 'Bearer lan-tok-1');

        return switch ('${request.method} ${request.url.path}') {
          'POST /api/tv/auth/pin' => http.Response(jsonEncode({'ok': true}), 200),
          'GET /api/tv/status' => http.Response(jsonEncode(_sampleStatusJson()), 200),
          'GET /api/tv/rules' => http.Response(
              jsonEncode({
                'enabled': true,
                'dailyLimitMinutes': [60, 60, 60, 60, 60, 120, null],
              }),
              200,
            ),
          'PUT /api/tv/rules' => http.Response(jsonEncode(_sampleStatusJson()), 200),
          'POST /api/tv/bonus' => http.Response(
              jsonEncode(_sampleStatusJson(bonusSeconds: 600)),
              200,
            ),
          'POST /api/tv/lock' => http.Response(
              jsonEncode(_sampleStatusJson(state: 'locked', lockReason: 'manual')),
              200,
            ),
          'POST /api/tv/unlock' => http.Response(
              jsonEncode(_sampleStatusJson(state: 'unlocked')),
              200,
            ),
          'GET /api/tv/history' => http.Response(
              jsonEncode([
                {
                  'date': '2026-12-07',
                  'usedSeconds': 1800,
                  'limitMinutes': 60,
                  'bonusSeconds': 0,
                },
              ]),
              200,
            ),
          _ => http.Response('Not found', 404),
        };
      });

      final api = TvApiClient(
        LanChannel(
          host: '192.168.1.50',
          port: 8765,
          token: 'lan-tok-1',
          client: client,
        ),
      );

      final info = await api.getInfo();
      expect(info.deviceId, 'dev-1');
      expect(await api.loginWithPin('1234'), 'lan-tok-1');
      await api.changePin('1234', '5678');
      expect((await api.getStatus()).deviceName, 'Living Room TV');
      final rules = await api.getRules();
      expect(rules.dailyLimitMinutes[6], isNull);
      await api.putRules(rules);
      expect((await api.addBonus(10)).bonusSeconds, 600);
      expect((await api.lock()).lockReason, LockReason.manual);
      expect((await api.unlock()).state, LockState.unlocked);
      final history = await api.getHistory(days: 30);
      expect(history, hasLength(1));
      expect(history.first.usedSeconds, 1800);

      expect(calls, [
        'GET /api/tv/info',
        'POST /api/tv/auth/login',
        'POST /api/tv/auth/pin',
        'GET /api/tv/status',
        'GET /api/tv/rules',
        'PUT /api/tv/rules',
        'POST /api/tv/bonus',
        'POST /api/tv/lock',
        'POST /api/tv/unlock',
        'GET /api/tv/history?days=30',
      ]);
    });
  });

  group('TvApiClient over RemoteChannel', () {
    test('handles subscription_required, device_offline, timeout, and rejects PIN login', () async {
      var mode = 'subscription_required';
      final client = MockClient((request) async {
        expect(request.url.scheme, 'https');
        expect(request.url.path, '/api/devices/dev-1/tv/status');
        expect(request.headers['authorization'], 'Bearer session-tok');

        return switch (mode) {
          'subscription_required' => http.Response(
              jsonEncode({
                'error': 'subscription_required',
                'message': 'Subscription required',
              }),
              402,
            ),
          'device_offline' => http.Response(
              jsonEncode({
                'error': 'device_offline',
                'message': 'Offline',
                'lastSeenAt': 1796700000000,
                'lastStatus': _sampleStatusJson(),
              }),
              503,
            ),
          'timeout' => http.Response(
              jsonEncode({'error': 'timeout', 'message': 'Timed out'}),
              504,
            ),
          _ => http.Response(
              jsonEncode({'error': 'unauthorized', 'message': 'Expired'}),
              401,
            ),
        };
      });

      final api = TvApiClient(
        RemoteChannel(
          serverBaseUrl: 'https://tvremotelock.example.com',
          deviceId: 'dev-1',
          sessionToken: 'session-tok',
          client: client,
        ),
      );

      // PIN login is disallowed on Remote channel.
      await expectLater(
        () => api.loginWithPin('1234'),
        throwsA(
          isA<TvApiException>().having((e) => e.errorCode, 'errorCode', 'lan_only'),
        ),
      );

      await expectLater(
        api.getStatus,
        throwsA(
          isA<TvApiException>()
              .having((e) => e.statusCode, 'statusCode', 402)
              .having((e) => e.errorCode, 'errorCode', 'subscription_required'),
        ),
      );

      mode = 'device_offline';
      await expectLater(
        api.getStatus,
        throwsA(
          isA<TvApiException>()
              .having((e) => e.statusCode, 'statusCode', 503)
              .having((e) => e.errorCode, 'errorCode', 'device_offline')
              .having((e) => e.lastSeenAt, 'lastSeenAt', 1796700000000)
              .having((e) => e.lastStatus?.deviceName, 'lastStatus', 'Living Room TV'),
        ),
      );

      mode = 'timeout';
      await expectLater(
        api.getStatus,
        throwsA(
          isA<TvApiException>()
              .having((e) => e.statusCode, 'statusCode', 504)
              .having((e) => e.errorCode, 'errorCode', 'timeout'),
        ),
      );
    });
  });

  group('AccountService & subscription retry', () {
    test('supports full account lifecycle, web-ticket browser launch, and device bind/unbind', () async {
      Uri? launchedUri;
      var allowDelete = false;
      final store = TvListStore(
        kvStorage: MemoryKeyValueStorage(),
        secureStorage: MemorySecureKeyStorage(),
      );
      await store.load();

      final client = MockClient((request) async {
        return switch ('${request.method} ${request.url.path}') {
          'POST /api/account/register' => http.Response(
              jsonEncode({
                'token': 'sess-1',
                'user': {
                  'email': 'parent@example.com',
                  'subscriptionActive': false,
                  'currentPeriodEnd': null,
                  'cancelScheduled': false,
                },
              }),
              201,
            ),
          'GET /api/account/me' => http.Response(
              jsonEncode({
                'email': 'parent@example.com',
                'subscriptionActive': true,
                'currentPeriodEnd': 1799292000000,
                'cancelScheduled': false,
              }),
              200,
            ),
          'POST /api/account/web-ticket' => http.Response(
              jsonEncode({
                'url': 'https://tvremotelock.example.com/subscribe?ticket=abc123',
                'expiresAt': 1796700060000,
              }),
              200,
            ),
          'POST /api/devices/bind' => http.Response(
              jsonEncode({
                'device': {
                  'deviceId': 'dev-remote',
                  'deviceName': 'Family TV',
                  'online': true,
                  'lastSeenAt': 1796700000000,
                  'lastStatus': null,
                  'appVersion': '0.1.0',
                  'boundAt': 1796700000000,
                },
              }),
              200,
            ),
          'GET /api/devices' => http.Response(
              jsonEncode({
                'devices': [
                  {
                    'deviceId': 'dev-remote',
                    'deviceName': 'Family TV',
                    'online': true,
                  },
                ],
              }),
              200,
            ),
          'DELETE /api/devices/dev-remote' => http.Response(
              jsonEncode({'ok': true}),
              200,
            ),
          'DELETE /api/account' when !allowDelete => http.Response(
              jsonEncode({
                'error': 'active_subscription',
                'message': 'Cancel first',
              }),
              409,
            ),
          'DELETE /api/account' => http.Response(jsonEncode({'ok': true}), 200),
          'POST /api/account/logout' => http.Response(jsonEncode({'ok': true}), 200),
          _ => http.Response('Not found', 404),
        };
      });

      final service = AccountService(
        store: store,
        client: client,
        urlLauncher: (uri) async {
          launchedUri = uri;
          return true;
        },
      );

      final registered = await service.register('parent@example.com', 'password123');
      expect(registered.email, 'parent@example.com');
      expect(store.sessionToken, 'sess-1');

      final ticketUri = await service.openSubscribePage();
      expect(ticketUri.toString(),
          'https://tvremotelock.example.com/subscribe?ticket=abc123');
      expect(launchedUri, ticketUri);

      final me = await service.getMe();
      expect(me.subscriptionActive, true);

      final bound = await service.bindDevice('482910');
      expect(bound.deviceId, 'dev-remote');
      expect(store.findById('dev-remote')?.boundToAccount, true);

      final list = await service.listDevices();
      expect(list, hasLength(1));

      await service.unbindDevice('dev-remote');
      expect(store.findById('dev-remote'), isNull);

      await expectLater(
        service.deleteAccount,
        throwsA(
          isA<TvApiException>()
              .having((e) => e.errorCode, 'errorCode', 'active_subscription'),
        ),
      );

      allowDelete = true;
      await service.deleteAccount();
      expect(store.hasSessionToken, false);
    });

    test('AppController retries getMe() after returning from subscribe browser until active', () async {
      var meCalls = 0;
      final store = TvListStore(
        kvStorage: MemoryKeyValueStorage(),
        secureStorage: MemorySecureKeyStorage(),
      );
      await store.load();
      await store.saveSessionToken('sess-1');

      final client = MockClient((request) async {
        if (request.url.path == '/api/account/me') {
          meCalls++;
          return http.Response(
            jsonEncode({
              'email': 'parent@example.com',
              'subscriptionActive': meCalls >= 3,
              'currentPeriodEnd': meCalls >= 3 ? 1799292000000 : null,
              'cancelScheduled': false,
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'ok': true}), 200);
      });

      final controller = AppController(
        store: store,
        accountService: AccountService(store: store, client: client),
        subscriptionRetryDelays: const [
          Duration(milliseconds: 5),
          Duration(milliseconds: 5),
          Duration(milliseconds: 5),
        ],
      );

      await controller.refreshSubscriptionWithRetries();
      expect(meCalls, 3);
      expect(controller.account?.subscriptionActive, true);
    });
  });
}
