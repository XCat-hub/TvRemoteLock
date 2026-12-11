import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/tv_models.dart';

/// Abstraction over lightweight key-value persistence (`SharedPreferences`).
abstract class KeyValueStorage {
  Future<String?> getString(String key);
  Future<void> setString(String key, String value);
  Future<void> remove(String key);
}

/// Abstraction over OS-backed secret persistence (`FlutterSecureStorage`).
abstract class SecureKeyStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SharedPrefsKeyValueStorage implements KeyValueStorage {
  SharedPrefsKeyValueStorage([Future<SharedPreferences>? prefsFuture])
      : _prefsFuture = prefsFuture ?? SharedPreferences.getInstance();

  final Future<SharedPreferences> _prefsFuture;

  @override
  Future<String?> getString(String key) async {
    final prefs = await _prefsFuture;
    return prefs.getString(key);
  }

  @override
  Future<void> setString(String key, String value) async {
    final prefs = await _prefsFuture;
    await prefs.setString(key, value);
  }

  @override
  Future<void> remove(String key) async {
    final prefs = await _prefsFuture;
    await prefs.remove(key);
  }
}

class FlutterSecureKeyStorage implements SecureKeyStorage {
  FlutterSecureKeyStorage([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(resetOnError: true),
            );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// In-memory implementation convenient for unit and widget tests.
class MemoryKeyValueStorage implements KeyValueStorage {
  final Map<String, String> _data = {};

  @override
  Future<String?> getString(String key) async => _data[key];

  @override
  Future<void> setString(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    _data.remove(key);
  }
}

/// In-memory secure storage convenient for unit and widget tests.
class MemorySecureKeyStorage implements SecureKeyStorage {
  final Map<String, String> _data = {};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _data.remove(key);
  }
}

/// Persists TV list, LAN tokens, account session token, server base URL, and locale.
/// See docs/implementation.md 6.2.
class TvListStore {
  TvListStore({
    KeyValueStorage? kvStorage,
    SecureKeyStorage? secureStorage,
  })  : _kv = kvStorage ?? SharedPrefsKeyValueStorage(),
        _secure = secureStorage ?? FlutterSecureKeyStorage();

  static const _devicesKey = 'tv_devices_v1';
  static const _serverBaseUrlKey = 'server_base_url_v1';
  static const _localeCodeKey = 'locale_code_v1';
  static const _sessionTokenKey = 'account_session_token';
  static const _lanTokenPrefix = 'lan_token_';

  final KeyValueStorage _kv;
  final SecureKeyStorage _secure;

  final List<TvDeviceEntry> _devices = [];
  String _serverBaseUrl = kDefaultServerBaseUrl;
  String? _sessionToken;
  String? _localeCode;

  List<TvDeviceEntry> get devices => List.unmodifiable(_devices);
  String get serverBaseUrl => _serverBaseUrl;
  String? get sessionToken => _sessionToken;
  String? get localeCode => _localeCode;
  bool get hasSessionToken =>
      _sessionToken != null && _sessionToken!.isNotEmpty;

  TvDeviceEntry? findById(String deviceId) {
    for (final device in _devices) {
      if (device.deviceId == deviceId) return device;
    }
    return null;
  }

  Future<void> load() async {
    final storedUrl = await _kv.getString(_serverBaseUrlKey);
    if (storedUrl != null && storedUrl.trim().isNotEmpty) {
      _serverBaseUrl = _normalizeBaseUrl(storedUrl);
    } else {
      _serverBaseUrl = kDefaultServerBaseUrl;
    }

    _localeCode = await _kv.getString(_localeCodeKey);
    try {
      _sessionToken = await _secure.read(_sessionTokenKey);
    } catch (_) {
      _sessionToken = null;
    }

    _devices.clear();
    final rawDevices = await _kv.getString(_devicesKey);
    if (rawDevices != null && rawDevices.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawDevices);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final parsed = TvDeviceEntry.fromJson(item);
              if (parsed.deviceId.isEmpty) continue;
              final token = await getLanToken(parsed.deviceId);
              _devices.add(
                parsed.copyWith(hasLanToken: token != null && token.isNotEmpty),
              );
            }
          }
        }
      } catch (_) {
        // Ignore corrupted stored JSON and start clean.
      }
    }
  }

  Future<void> _saveDevices() async {
    final encoded = jsonEncode(_devices.map((d) => d.toJson()).toList());
    await _kv.setString(_devicesKey, encoded);
  }

  /// Upserts a TV device entry by `deviceId`.
  Future<void> upsert(TvDeviceEntry entry) async {
    final index = _devices.indexWhere((d) => d.deviceId == entry.deviceId);
    if (index >= 0) {
      _devices[index] = entry;
    } else {
      _devices.add(entry);
    }
    await _saveDevices();
  }

  /// Removes a TV from the local list and deletes its stored LAN token.
  Future<void> remove(String deviceId) async {
    _devices.removeWhere((d) => d.deviceId == deviceId);
    await deleteLanToken(deviceId);
    await _saveDevices();
  }

  Future<String?> getLanToken(String deviceId) async {
    try {
      return await _secure.read('$_lanTokenPrefix$deviceId');
    } catch (_) {
      return null;
    }
  }

  Future<void> saveLanToken(String deviceId, String token) async {
    await _secure.write('$_lanTokenPrefix$deviceId', token);
    final existing = findById(deviceId);
    if (existing != null) {
      await upsert(existing.copyWith(hasLanToken: true));
    }
  }

  Future<void> deleteLanToken(String deviceId) async {
    try {
      await _secure.delete('$_lanTokenPrefix$deviceId');
    } catch (_) {
      // Ignore secure storage deletion failures.
    }
    final existing = findById(deviceId);
    if (existing != null && existing.hasLanToken) {
      await upsert(existing.copyWith(hasLanToken: false));
    }
  }

  Future<void> saveSessionToken(String token) async {
    _sessionToken = token;
    await _secure.write(_sessionTokenKey, token);
  }

  Future<void> clearSessionToken() async {
    _sessionToken = null;
    try {
      await _secure.delete(_sessionTokenKey);
    } catch (_) {
      // Ignore secure storage deletion failures.
    }
  }

  Future<void> setServerBaseUrl(String url) async {
    final normalized = _normalizeBaseUrl(url);
    _serverBaseUrl = normalized;
    await _kv.setString(_serverBaseUrlKey, normalized);
  }

  Future<void> resetServerBaseUrl() async {
    _serverBaseUrl = kDefaultServerBaseUrl;
    await _kv.remove(_serverBaseUrlKey);
  }

  Future<void> setLocaleCode(String? code) async {
    _localeCode = code;
    if (code == null || code.isEmpty) {
      await _kv.remove(_localeCodeKey);
    } else {
      await _kv.setString(_localeCodeKey, code);
    }
  }

  /// Merges server-bound devices into the local TV list by `deviceId`,
  /// preserving existing LAN tokens and last known LAN host/port (docs 6.2).
  Future<void> mergeServerDevices(List<ServerDeviceSummary> serverDevices) async {
    final serverById = {
      for (final d in serverDevices)
        if (d.deviceId.isNotEmpty) d.deviceId: d,
    };

    final updated = <TvDeviceEntry>[];
    final seenIds = <String>{};

    for (final existing in _devices) {
      seenIds.add(existing.deviceId);
      final serverMatch = serverById[existing.deviceId];
      if (serverMatch != null) {
        updated.add(
          existing.copyWith(
            deviceName: serverMatch.deviceName.isNotEmpty
                ? serverMatch.deviceName
                : existing.deviceName,
            boundToAccount: true,
            appVersion: serverMatch.appVersion ?? existing.appVersion,
          ),
        );
      } else {
        // No longer bound to current account: keep only if it has LAN credentials/address.
        if (existing.hasLanToken || existing.lastLanHost != null) {
          updated.add(existing.copyWith(boundToAccount: false));
        }
      }
    }

    for (final serverDevice in serverDevices) {
      if (serverDevice.deviceId.isEmpty ||
          seenIds.contains(serverDevice.deviceId)) {
        continue;
      }
      updated.add(
        TvDeviceEntry(
          deviceId: serverDevice.deviceId,
          deviceName: serverDevice.deviceName.isNotEmpty
              ? serverDevice.deviceName
              : serverDevice.deviceId,
          hasLanToken: false,
          boundToAccount: true,
          appVersion: serverDevice.appVersion,
        ),
      );
    }

    _devices
      ..clear()
      ..addAll(updated);
    await _saveDevices();
  }

  /// Marks a single device as bound after `POST /api/devices/bind`.
  Future<void> mergeBoundDevice(ServerDeviceSummary serverDevice) async {
    final existing = findById(serverDevice.deviceId);
    if (existing != null) {
      await upsert(
        existing.copyWith(
          deviceName: serverDevice.deviceName.isNotEmpty
              ? serverDevice.deviceName
              : existing.deviceName,
          boundToAccount: true,
          appVersion: serverDevice.appVersion ?? existing.appVersion,
        ),
      );
    } else {
      await upsert(
        TvDeviceEntry(
          deviceId: serverDevice.deviceId,
          deviceName: serverDevice.deviceName.isNotEmpty
              ? serverDevice.deviceName
              : serverDevice.deviceId,
          hasLanToken: false,
          boundToAccount: true,
          appVersion: serverDevice.appVersion,
        ),
      );
    }
  }

  /// Updates local list after unbinding a device from the account.
  Future<void> markUnbound(String deviceId) async {
    final existing = findById(deviceId);
    if (existing == null) return;
    if (existing.hasLanToken || existing.lastLanHost != null) {
      await upsert(existing.copyWith(boundToAccount: false));
    } else {
      await remove(deviceId);
    }
  }

  /// Clears account bindings on sign-out or account deletion while keeping LAN TVs.
  Future<void> clearAccountBindings() async {
    await clearSessionToken();
    final remaining = <TvDeviceEntry>[];
    for (final device in _devices) {
      if (device.hasLanToken || device.lastLanHost != null) {
        remaining.add(device.copyWith(boundToAccount: false));
      }
    }
    _devices
      ..clear()
      ..addAll(remaining);
    await _saveDevices();
  }

  static String _normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }
}
