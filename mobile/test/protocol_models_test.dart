import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tvremotelock_mobile/models/tv_models.dart';

File _exampleFile(String name) {
  final direct = File('../protocol/examples/tv/$name');
  if (direct.existsSync()) return direct;
  return File('protocol/examples/tv/$name');
}

Map<String, dynamic> _readExampleObject(String name) =>
    jsonDecode(_exampleFile(name).readAsStringSync()) as Map<String, dynamic>;

List<dynamic> _readExampleList(String name) =>
    jsonDecode(_exampleFile(name).readAsStringSync()) as List<dynamic>;

void main() {
  group('Protocol example JSON deserialization', () {
    test('parses info.response.json and ignores unknown fields', () {
      final json = _readExampleObject('info.response.json');
      final info = TvInfo.fromJson({
        ...json,
        'futureField': 'ignored',
        'nestedFuture': {'a': 1},
      });

      expect(info.deviceId, '3f2c9a1e-0000-4000-8000-000000000001');
      expect(info.deviceName, 'Living Room TV');
      expect(info.appVersion, '0.1.0');
      expect(info.protocolVersion, 1);
      expect(TvInfo.fromJson(info.toJson()), info);
    });

    test('parses status.response.json and ignores unknown fields', () {
      final json = _readExampleObject('status.response.json');
      final status = TvStatus.fromJson({
        ...json,
        'extraMetric': 999,
        'protection': {
          ...(json['protection'] as Map<String, dynamic>),
          'futureProtectionFlag': true,
        },
      });

      expect(status.date, '2026-12-08');
      expect(status.enabled, true);
      expect(status.limitMinutes, 120);
      expect(status.usedSeconds, 3600);
      expect(status.bonusSeconds, 0);
      expect(status.remainingSeconds, 3600);
      expect(status.state, LockState.unlocked);
      expect(status.lockReason, isNull);
      expect(status.protection.accessibility, true);
      expect(status.protection.selfHeal, false);
      expect(status.deviceName, 'Living Room TV');
      expect(status.deviceTimeMs, 1796700000000);

      final roundTrip = TvStatus.fromJson(status.toJson());
      expect(roundTrip.date, status.date);
      expect(roundTrip.usedSeconds, status.usedSeconds);
      expect(roundTrip.protection, status.protection);
    });

    test('parses rules.json and preserves null / zero / positive limits', () {
      final json = _readExampleObject('rules.json');
      final rules = TvRules.fromJson({
        ...json,
        'futureRuleOption': 'abc',
      });

      expect(rules.enabled, true);
      expect(rules.dailyLimitMinutes, [60, 60, 60, 60, 60, 120, null]);
      expect(TvRules.fromJson(rules.toJson()).dailyLimitMinutes,
          rules.dailyLimitMinutes);
    });

    test('parses history.response.json', () {
      final list = _readExampleList('history.response.json');
      final entries = list
          .map(
            (e) => HistoryEntry.fromJson({
              ...(e as Map<String, dynamic>),
              'extraField': true,
            }),
          )
          .toList();

      expect(entries, hasLength(2));
      expect(entries[0].date, '2026-12-07');
      expect(entries[0].usedSeconds, 5400);
      expect(entries[0].limitMinutes, 60);
      expect(entries[0].bonusSeconds, 1800);
      expect(entries[1].date, '2026-12-06');
      expect(entries[1].usedSeconds, 7200);
      expect(entries[1].limitMinutes, 120);
      expect(entries[1].bonusSeconds, 0);
    });

    test('parses error.json into TvApiException', () {
      final raw = _exampleFile('error.json').readAsStringSync();
      final ex = TvApiException.fromHttpResponse(401, raw);

      expect(ex.statusCode, 401);
      expect(ex.errorCode, 'unauthorized');
      expect(ex.message, 'Token is missing or expired');
    });

    test('validates request/response example payloads exist and decode cleanly', () {
      expect(_readExampleObject('auth-login.request.json')['pin'], '1234');
      expect(_readExampleObject('auth-login.response.json')['token'], '<token>');
      expect(_readExampleObject('auth-pin.request.json')['oldPin'], '1234');
      expect(_readExampleObject('auth-pin.request.json')['newPin'], '5678');
      expect(_readExampleObject('auth-pin.response.json')['ok'], true);
      expect(_readExampleObject('bonus.request.json')['minutes'], 10);
    });
  });

  group('Client & server models', () {
    test('AccountProfile parses epoch ms and ignores unknown fields', () {
      final profile = AccountProfile.fromJson({
        'email': 'parent@example.com',
        'subscriptionActive': true,
        'currentPeriodEnd': 1799292000000,
        'cancelScheduled': true,
        'unknownServerField': 42,
      });

      expect(profile.email, 'parent@example.com');
      expect(profile.subscriptionActive, true);
      expect(
        profile.currentPeriodEnd?.millisecondsSinceEpoch,
        1799292000000,
      );
      expect(profile.cancelScheduled, true);

      final roundTrip = AccountProfile.fromJson(profile.toJson());
      expect(roundTrip.email, profile.email);
      expect(roundTrip.subscriptionActive, profile.subscriptionActive);
      expect(roundTrip.currentPeriodEnd, profile.currentPeriodEnd);
      expect(roundTrip.cancelScheduled, profile.cancelScheduled);
    });

    test('ServerDeviceSummary parses nested lastStatus and ignores unknown fields', () {
      final statusJson = _readExampleObject('status.response.json');
      final summary = ServerDeviceSummary.fromJson({
        'deviceId': 'dev-1',
        'deviceName': 'Living Room TV',
        'online': false,
        'lastSeenAt': 1796700000000,
        'lastStatus': statusJson,
        'appVersion': '0.1.0',
        'boundAt': 1796600000000,
        'unknownField': 'skip',
      });

      expect(summary.deviceId, 'dev-1');
      expect(summary.online, false);
      expect(summary.lastSeenAt, 1796700000000);
      expect(summary.lastStatus?.deviceName, 'Living Room TV');
      expect(summary.appVersion, '0.1.0');
    });

    test('TvApiException parses device_offline and pin_locked metadata', () {
      final statusJson = _readExampleObject('status.response.json');
      final offlineEx = TvApiException.fromHttpResponse(
        503,
        jsonEncode({
          'error': 'device_offline',
          'message': 'TV offline',
          'lastSeenAt': 1796700000000,
          'lastStatus': statusJson,
          'extra': true,
        }),
      );
      expect(offlineEx.statusCode, 503);
      expect(offlineEx.errorCode, 'device_offline');
      expect(offlineEx.lastSeenAt, 1796700000000);
      expect(offlineEx.lastStatus?.usedSeconds, 3600);

      final lockedEx = TvApiException.fromHttpResponse(
        429,
        jsonEncode({
          'error': 'pin_locked',
          'message': 'Too many attempts',
          'retryAfterSeconds': 240,
        }),
      );
      expect(lockedEx.statusCode, 429);
      expect(lockedEx.errorCode, 'pin_locked');
      expect(lockedEx.retryAfterSeconds, 240);
    });
  });
}
