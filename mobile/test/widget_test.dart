import 'package:flutter/material.dart' hide LockState;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvremotelock_mobile/account/account_service.dart';
import 'package:tvremotelock_mobile/api/tv_api.dart';
import 'package:tvremotelock_mobile/channel/channel_selector.dart';
import 'package:tvremotelock_mobile/discovery/lan_discovery.dart';
import 'package:tvremotelock_mobile/l10n/app_localizations.dart';
import 'package:tvremotelock_mobile/main.dart';
import 'package:tvremotelock_mobile/models/tv_models.dart';
import 'package:tvremotelock_mobile/pages/account_page.dart';
import 'package:tvremotelock_mobile/pages/rules_page.dart';
import 'package:tvremotelock_mobile/pages/tv_status_page.dart';
import 'package:tvremotelock_mobile/state/app_controller.dart';
import 'package:tvremotelock_mobile/storage/tv_list_store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'dart:convert';

class _FakeTransport implements TvTransport {
  _FakeTransport({
    required this.kind,
    required this.handler,
  });

  @override
  final TvChannelKind kind;

  final Future<dynamic> Function(
    String method,
    String path,
    Map<String, String>? query,
    Map<String, dynamic>? body,
  ) handler;

  @override
  Future<dynamic> send({
    required String method,
    required String path,
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) =>
      handler(method, path, query, body);
}

class _NoopLanDiscovery extends LanDiscovery {
  @override
  Stream<List<DiscoveredTv>> scan() => Stream.value(const []);

  @override
  Future<List<DiscoveredTv>> discoverOnce({
    Duration timeout = const Duration(milliseconds: 1200),
  }) async =>
      const [];
}

Widget _wrapWithApp(
  AppController controller,
  Widget child, {
  Locale locale = const Locale('en'),
}) {
  return AppControllerScope(
    controller: controller,
    child: MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: child,
    ),
  );
}

void main() {
  testWidgets('TvListPage renders empty state and device cards with badges', (tester) async {
    final store = TvListStore(
      kvStorage: MemoryKeyValueStorage(),
      secureStorage: MemorySecureKeyStorage(),
    );
    final controller = AppController(
      store: store,
      discovery: _NoopLanDiscovery(),
    );
    await controller.initialize();

    await tester.pumpWidget(
      TvRemoteLockApp(controller: controller, autoInitialize: false),
    );
    await tester.pumpAndSettle();

    expect(find.text('TvRemoteLock'), findsOneWidget);
    expect(find.text('No TVs added yet'), findsOneWidget);

    await controller.saveLanDevice(
      deviceId: 'dev-1',
      deviceName: 'Living Room TV',
      host: '192.168.1.50',
      port: 8765,
      token: 'tok',
    );
    controller.updateCachedStatus(
      'dev-1',
      TvStatus(
        date: '2026-12-08',
        enabled: true,
        limitMinutes: 60,
        usedSeconds: 1800,
        bonusSeconds: 0,
        remainingSeconds: 1800,
        state: LockState.unlocked,
        lockReason: null,
        protection: const ProtectionStatus(accessibility: false, selfHeal: false),
        deviceName: 'Living Room TV',
        deviceTimeMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Living Room TV'), findsOneWidget);
    expect(find.text('LAN'), findsOneWidget);
    expect(find.text('Protection inactive'), findsOneWidget);
  });

  testWidgets('TvStatusPage displays protection warning, clock skew, bonus & lock controls', (tester) async {
    final store = TvListStore(
      kvStorage: MemoryKeyValueStorage(),
      secureStorage: MemorySecureKeyStorage(),
    );
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    var bonusCount = 0;

    final transport = _FakeTransport(
      kind: TvChannelKind.lan,
      handler: (method, path, query, body) async {
        if (method == 'GET' && path == '/status') {
          return {
            'date': '2026-12-08',
            'enabled': true,
            'limitMinutes': 60,
            'usedSeconds': 1800,
            'bonusSeconds': bonusCount * 60,
            'remainingSeconds': 1800 + bonusCount * 60,
            'state': 'unlocked',
            'lockReason': null,
            'protection': {'accessibility': false, 'selfHeal': false},
            'deviceName': 'Living Room TV',
            // 15 minutes ahead to trigger clock skew banner.
            'deviceTimeMs': nowMs + 15 * 60 * 1000,
          };
        }
        if (method == 'POST' && path == '/bonus') {
          bonusCount += (body!['minutes'] as int);
          return {
            'date': '2026-12-08',
            'enabled': true,
            'limitMinutes': 60,
            'usedSeconds': 1800,
            'bonusSeconds': bonusCount * 60,
            'remainingSeconds': 1800 + bonusCount * 60,
            'state': 'unlocked',
            'lockReason': null,
            'protection': {'accessibility': false, 'selfHeal': false},
            'deviceName': 'Living Room TV',
            'deviceTimeMs': nowMs + 15 * 60 * 1000,
          };
        }
        return <String, dynamic>{};
      },
    );

    final controller = AppController(
      store: store,
      discovery: _NoopLanDiscovery(),
      apiFactory: (_, _) async => TvApiClient(transport),
    );
    await controller.saveLanDevice(
      deviceId: 'dev-1',
      deviceName: 'Living Room TV',
      host: '192.168.1.50',
      port: 8765,
      token: 'tok',
    );

    await tester.pumpWidget(
      _wrapWithApp(
        controller,
        const TvStatusPage(deviceId: 'dev-1', enablePolling: false),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Lock protection is NOT active'), findsOneWidget);
    expect(find.text('TV clock appears inaccurate'), findsOneWidget);
    expect(find.text('+5'), findsOneWidget);

    await tester.ensureVisible(find.text('+5'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+5'));
    await tester.pumpAndSettle();

    expect(bonusCount, 5);
    expect(find.text('+5m'), findsOneWidget);
  });

  testWidgets('TvStatusPage displays offline lastStatus and disables controls on device_offline', (tester) async {
    final store = TvListStore(
      kvStorage: MemoryKeyValueStorage(),
      secureStorage: MemorySecureKeyStorage(),
    );
    await store.load();
    await store.saveSessionToken('sess-1');
    await store.upsert(
      const TvDeviceEntry(
        deviceId: 'dev-off',
        deviceName: 'Bedroom TV',
        boundToAccount: true,
      ),
    );

    final lastStatus = TvStatus(
      date: '2026-12-08',
      enabled: true,
      limitMinutes: 90,
      usedSeconds: 1800,
      bonusSeconds: 0,
      remainingSeconds: 3600,
      state: LockState.unlocked,
      lockReason: null,
      protection: const ProtectionStatus(accessibility: true, selfHeal: false),
      deviceName: 'Bedroom TV',
      deviceTimeMs: DateTime.now().millisecondsSinceEpoch,
    );

    final transport = _FakeTransport(
      kind: TvChannelKind.remote,
      handler: (method, path, query, body) async {
        throw TvApiException(
          statusCode: 503,
          errorCode: 'device_offline',
          message: 'Device offline',
          lastStatus: lastStatus,
          lastSeenAt: 1796700000000,
        );
      },
    );

    final controller = AppController(
      store: store,
      discovery: _NoopLanDiscovery(),
      channelSelector: ChannelSelector(
        probe: ({
          required host,
          required port,
          required expectedDeviceId,
          timeout = const Duration(milliseconds: 1500),
        }) async =>
            null,
      ),
      apiFactory: (_, _) async => TvApiClient(transport),
    );
    await controller.resolveChannelForDevice('dev-off');

    await tester.pumpWidget(
      _wrapWithApp(
        controller,
        const TvStatusPage(deviceId: 'dev-off', enablePolling: false),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('TV is currently offline'), findsOneWidget);
    expect(find.text('1h 0m'), findsOneWidget);

    final plus5Button = tester.widget<FilledButton>(
      find.ancestor(of: find.text('+5'), matching: find.byType(FilledButton)),
    );
    expect(plus5Button.onPressed, isNull);
  });

  testWidgets('TvStatusPage shows subscription_required banner with Subscribe button and no prices', (tester) async {
    final store = TvListStore(
      kvStorage: MemoryKeyValueStorage(),
      secureStorage: MemorySecureKeyStorage(),
    );
    await store.load();
    await store.saveSessionToken('sess-1');
    await store.upsert(
      const TvDeviceEntry(
        deviceId: 'dev-r',
        deviceName: 'Remote TV',
        boundToAccount: true,
      ),
    );

    final transport = _FakeTransport(
      kind: TvChannelKind.remote,
      handler: (method, path, query, body) async {
        throw const TvApiException(
          statusCode: 402,
          errorCode: 'subscription_required',
          message: 'Payment required',
        );
      },
    );

    final controller = AppController(
      store: store,
      discovery: _NoopLanDiscovery(),
      channelSelector: ChannelSelector(
        probe: ({
          required host,
          required port,
          required expectedDeviceId,
          timeout = const Duration(milliseconds: 1500),
        }) async =>
            null,
      ),
      apiFactory: (_, _) async => TvApiClient(transport),
    );
    await controller.resolveChannelForDevice('dev-r');

    await tester.pumpWidget(
      _wrapWithApp(
        controller,
        const TvStatusPage(deviceId: 'dev-r', enablePolling: false),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Subscription required for remote control'), findsOneWidget);
    expect(find.text('Subscribe'), findsOneWidget);
    // Ensure raw backend message is never shown and no price strings appear.
    expect(find.textContaining('Payment required'), findsNothing);
    expect(find.textContaining(r'$'), findsNothing);
  });

  testWidgets('RulesPage loads rules, toggles master switch, and saves via PUT /rules', (tester) async {
    final store = TvListStore(
      kvStorage: MemoryKeyValueStorage(),
      secureStorage: MemorySecureKeyStorage(),
    );
    Map<String, dynamic>? savedPayload;

    final transport = _FakeTransport(
      kind: TvChannelKind.lan,
      handler: (method, path, query, body) async {
        if (method == 'GET' && path == '/rules') {
          return {
            'enabled': true,
            'dailyLimitMinutes': [60, 60, 60, 60, 60, 120, null],
          };
        }
        if (method == 'PUT' && path == '/rules') {
          savedPayload = body;
          return {
            'date': '2026-12-08',
            'enabled': body!['enabled'],
            'limitMinutes': 60,
            'usedSeconds': 0,
            'bonusSeconds': 0,
            'remainingSeconds': 3600,
            'state': 'unlocked',
            'lockReason': null,
            'protection': {'accessibility': true, 'selfHeal': false},
            'deviceName': 'Living Room TV',
            'deviceTimeMs': DateTime.now().millisecondsSinceEpoch,
          };
        }
        return <String, dynamic>{};
      },
    );

    final controller = AppController(
      store: store,
      discovery: _NoopLanDiscovery(),
      apiFactory: (_, _) async => TvApiClient(transport),
    );
    await controller.saveLanDevice(
      deviceId: 'dev-1',
      deviceName: 'Living Room TV',
      host: '192.168.1.50',
      port: 8765,
      token: 'tok',
    );

    await tester.pumpWidget(
      _wrapWithApp(controller, const RulesPage(deviceId: 'dev-1')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Enable screen time lock'), findsOneWidget);
    expect(find.text('Set Weekdays (Mon–Fri)'), findsOneWidget);
    expect(find.text('Set Weekend (Sat–Sun)'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save').first);
    await tester.pumpAndSettle();

    expect(savedPayload, isNotNull);
    expect(savedPayload!['enabled'], false);
    expect(savedPayload!['dailyLimitMinutes'], [60, 60, 60, 60, 60, 120, null]);
  });

  testWidgets('AccountPage displays signed-in subscription status and launches external browser', (tester) async {
    Uri? openedUri;
    final store = TvListStore(
      kvStorage: MemoryKeyValueStorage(),
      secureStorage: MemorySecureKeyStorage(),
    );
    await store.load();
    await store.saveSessionToken('sess-1');

    final mockClient = MockClient((request) async {
      if (request.url.path == '/api/account/me') {
        return http.Response(
          jsonEncode({
            'email': 'parent@example.com',
            'subscriptionActive': true,
            'currentPeriodEnd': 1799292000000,
            'cancelScheduled': true,
          }),
          200,
        );
      }
      if (request.url.path == '/api/devices') {
        return http.Response(jsonEncode({'devices': []}), 200);
      }
      if (request.url.path == '/api/account/web-ticket') {
        return http.Response(
          jsonEncode({
            'url': 'https://tvremotelock.example.com/subscribe?ticket=xyz',
            'expiresAt': 1796700060000,
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'ok': true}), 200);
    });

    final controller = AppController(
      store: store,
      discovery: _NoopLanDiscovery(),
      accountService: AccountService(
        store: store,
        client: mockClient,
        urlLauncher: (uri) async {
          openedUri = uri;
          return true;
        },
      ),
    );
    await controller.refreshAccountAndServerDevices();

    await tester.pumpWidget(_wrapWithApp(controller, const AccountPage()));
    await tester.pumpAndSettle();

    expect(find.text('parent@example.com'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Cancellation scheduled at period end'), findsOneWidget);
    expect(find.text('Manage Subscription'), findsOneWidget);
    // Verify no price symbols exist on account page.
    expect(find.textContaining(r'$'), findsNothing);
    expect(find.textContaining('¥'), findsNothing);

    await tester.tap(find.text('Manage Subscription'));
    await tester.pumpAndSettle();

    expect(
      openedUri?.toString(),
      'https://tvremotelock.example.com/subscribe?ticket=xyz',
    );
  });

  test('AppLocalizations maps error codes in EN and ZH without leaking raw backend message', () {
    final en = AppLocalizations(const Locale('en'));
    final zh = AppLocalizations(const Locale('zh'));

    const codes = [
      'unauthorized',
      'pin_locked',
      'invalid_argument',
      'not_found',
      'subscription_required',
      'device_offline',
      'timeout',
      'rate_limited',
      'email_exists',
      'active_subscription',
      'invalid_bind_code',
      'already_bound',
    ];

    for (final code in codes) {
      final ex = TvApiException(
        statusCode: 400,
        errorCode: code,
        message: 'RAW_INTERNAL_BACKEND_SECRET_MESSAGE',
      );
      final enText = en.errorMessage(ex);
      final zhText = zh.errorMessage(ex);
      expect(enText, isNotEmpty);
      expect(zhText, isNotEmpty);
      expect(enText, isNot(contains('RAW_INTERNAL_BACKEND_SECRET_MESSAGE')));
      expect(zhText, isNot(contains('RAW_INTERNAL_BACKEND_SECRET_MESSAGE')));
      expect(enText, isNot(equals(zhText)));
    }
  });
}
