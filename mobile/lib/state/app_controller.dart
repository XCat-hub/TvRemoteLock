import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../account/account_service.dart';
import '../api/tv_api.dart';
import '../channel/channel_selector.dart';
import '../channel/lan_channel.dart';
import '../channel/remote_channel.dart';
import '../discovery/lan_discovery.dart';
import '../models/tv_models.dart';
import '../storage/tv_list_store.dart';

/// Factory signature for constructing a [TvApiClient] for a resolved channel.
typedef TvApiFactory = Future<TvApiClient?> Function(
  TvDeviceEntry device,
  ChannelResolution resolution,
);

/// Application-wide state coordinator managing TV list, channel selection,
/// account session, subscription refresh on browser return, and locale.
class AppController extends ChangeNotifier with WidgetsBindingObserver {
  AppController({
    TvListStore? store,
    AccountService? accountService,
    LanDiscovery? discovery,
    ChannelSelector? channelSelector,
    http.Client? httpClient,
    TvApiFactory? apiFactory,
    this.subscriptionRetryDelays = const [
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 6),
    ],
  })  : _httpClient = httpClient,
        store = store ?? TvListStore(),
        discovery = discovery ?? LanDiscovery(),
        channelSelector =
            channelSelector ?? ChannelSelector(httpClient: httpClient),
        _customApiFactory = apiFactory {
    this.accountService = accountService ??
        AccountService(store: this.store, client: _httpClient);
  }

  final http.Client? _httpClient;
  final TvListStore store;
  late final AccountService accountService;
  final LanDiscovery discovery;
  final ChannelSelector channelSelector;
  final TvApiFactory? _customApiFactory;
  final List<Duration> subscriptionRetryDelays;

  final Map<String, ChannelResolution> _channels = {};
  final Map<String, TvStatus?> _cachedStatuses = {};
  final Map<String, ServerDeviceSummary> _serverSummaries = {};
  final Map<String, bool> _remoteOfflineFlags = {};

  AccountProfile? _account;
  bool _initialized = false;
  bool _refreshing = false;
  bool _awaitingSubscriptionReturn = false;
  bool _pollingSubscription = false;
  bool _disposed = false;
  bool _observerAttached = false;

  bool get initialized => _initialized;
  bool get refreshing => _refreshing;
  bool get pollingSubscription => _pollingSubscription;
  AccountProfile? get account => _account;
  bool get isSignedIn => store.hasSessionToken;
  List<TvDeviceEntry> get devices => store.devices;
  String get serverBaseUrl => store.serverBaseUrl;

  Locale? get locale {
    final code = store.localeCode;
    if (code == null || code.isEmpty) return null;
    return Locale(code);
  }

  TvDeviceEntry? deviceById(String deviceId) => store.findById(deviceId);

  ChannelResolution channelFor(String deviceId) =>
      _channels[deviceId] ??
      const ChannelResolution(kind: TvChannelKind.unreachable);

  TvStatus? cachedStatusFor(String deviceId) => _cachedStatuses[deviceId];

  ServerDeviceSummary? serverSummaryFor(String deviceId) =>
      _serverSummaries[deviceId];

  bool isRemoteOffline(String deviceId) =>
      _remoteOfflineFlags[deviceId] ?? false;

  void attachLifecycleObserver() {
    if (_observerAttached) return;
    WidgetsBinding.instance.addObserver(this);
    _observerAttached = true;
  }

  @override
  void dispose() {
    _disposed = true;
    if (_observerAttached) {
      WidgetsBinding.instance.removeObserver(this);
      _observerAttached = false;
    }
    super.dispose();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(refreshAllChannels(fetchStatuses: false));
      if (_awaitingSubscriptionReturn) {
        _awaitingSubscriptionReturn = false;
        unawaited(refreshSubscriptionWithRetries());
      }
    }
  }

  /// Loads persisted storage and performs initial account sync + channel resolution.
  Future<void> initialize() async {
    await store.load();
    _initialized = true;
    _safeNotify();

    if (store.hasSessionToken) {
      await refreshAccountAndServerDevices(silent: true);
    }
    await refreshAllChannels(fetchStatuses: true);
  }

  /// Sets app locale (`null` for system default, `'en'`, or `'zh'`).
  Future<void> setLocaleCode(String? code) async {
    await store.setLocaleCode(code);
    _safeNotify();
  }

  Future<void> setServerBaseUrl(String url) async {
    await store.setServerBaseUrl(url);
    _safeNotify();
  }

  Future<void> resetServerBaseUrl() async {
    await store.resetServerBaseUrl();
    _safeNotify();
  }

  /// Saves LAN credentials and device metadata after PIN login.
  Future<void> saveLanDevice({
    required String deviceId,
    required String deviceName,
    required String host,
    required int port,
    required String token,
    int? protocolVersion,
    String? appVersion,
  }) async {
    final existing = store.findById(deviceId);
    final updated = TvDeviceEntry(
      deviceId: deviceId,
      deviceName: deviceName.isNotEmpty
          ? deviceName
          : (existing?.deviceName ?? deviceId),
      hasLanToken: true,
      lastLanHost: host,
      lastLanPort: port,
      boundToAccount: existing?.boundToAccount ?? false,
      protocolVersion: protocolVersion ?? existing?.protocolVersion,
      appVersion: appVersion ?? existing?.appVersion,
    );
    await store.upsert(updated);
    await store.saveLanToken(deviceId, token);
    _channels[deviceId] = ChannelResolution(
      kind: TvChannelKind.lan,
      lanHost: host,
      lanPort: port,
    );
    _remoteOfflineFlags[deviceId] = false;
    _safeNotify();
  }

  /// Clears an expired LAN token for [deviceId] and re-evaluates its channel.
  Future<void> clearLanToken(String deviceId) async {
    await store.deleteLanToken(deviceId);
    await resolveChannelForDevice(deviceId);
  }

  /// Updates cached status for a device (e.g. after status poll or mutation).
  void updateCachedStatus(
    String deviceId,
    TvStatus? status, {
    bool remoteOffline = false,
  }) {
    _cachedStatuses[deviceId] = status;
    _remoteOfflineFlags[deviceId] = remoteOffline;
    if (status != null && status.deviceName.isNotEmpty) {
      final existing = store.findById(deviceId);
      if (existing != null && existing.deviceName != status.deviceName) {
        unawaited(store.upsert(existing.copyWith(deviceName: status.deviceName)));
      }
    }
    _safeNotify();
  }

  /// Resolves the best channel for a single TV according to docs 6.3.
  Future<ChannelResolution> resolveChannelForDevice(
    String deviceId, {
    List<DiscoveredTv> discoveredTvs = const [],
  }) async {
    final device = store.findById(deviceId);
    if (device == null) {
      return const ChannelResolution(kind: TvChannelKind.unreachable);
    }

    final resolution = await channelSelector.resolve(
      device: device,
      accountSignedIn: isSignedIn,
      discoveredTvs: discoveredTvs,
    );
    _channels[deviceId] = resolution;

    // Update persisted LAN host/port & protocol info if probed on LAN.
    if (resolution.kind == TvChannelKind.lan &&
        resolution.lanHost != null &&
        resolution.lanPort != null) {
      final probed = resolution.probedInfo;
      final updated = device.copyWith(
        deviceName: (probed != null && probed.deviceName.isNotEmpty)
            ? probed.deviceName
            : device.deviceName,
        lastLanHost: resolution.lanHost,
        lastLanPort: resolution.lanPort,
        protocolVersion: probed?.protocolVersion ?? device.protocolVersion,
        appVersion: probed?.appVersion ?? device.appVersion,
      );
      await store.upsert(updated);
      _remoteOfflineFlags[deviceId] = false;
    }

    _safeNotify();
    return resolution;
  }

  /// Re-evaluates channels for all TVs and optionally refreshes their summary statuses.
  Future<void> refreshAllChannels({
    bool fetchStatuses = true,
    bool syncServerDevices = false,
  }) async {
    if (_refreshing) return;
    _refreshing = true;
    _safeNotify();

    try {
      if (syncServerDevices && isSignedIn) {
        await refreshAccountAndServerDevices(silent: true);
      }

      final currentDevices = List<TvDeviceEntry>.from(store.devices);
      List<DiscoveredTv> discovered = const [];
      if (currentDevices.any((d) => d.hasLanToken)) {
        discovered = await discovery.discoverOnce(
          timeout: const Duration(milliseconds: 900),
        );
      }

      await Future.wait(
        currentDevices.map(
          (d) => resolveChannelForDevice(
            d.deviceId,
            discoveredTvs: discovered,
          ),
        ),
      );

      if (fetchStatuses) {
        await Future.wait(
          currentDevices.map((d) => _refreshSummaryStatus(d.deviceId)),
        );
      }
    } finally {
      _refreshing = false;
      _safeNotify();
    }
  }

  Future<void> _refreshSummaryStatus(String deviceId) async {
    final resolution = channelFor(deviceId);
    if (resolution.kind == TvChannelKind.unreachable) {
      return;
    }
    try {
      final api = await createApiForDevice(deviceId);
      if (api == null) return;
      final status = await api.getStatus();
      _cachedStatuses[deviceId] = status;
      _remoteOfflineFlags[deviceId] = false;
    } on TvApiException catch (e) {
      if (e.errorCode == 'device_offline') {
        _remoteOfflineFlags[deviceId] = true;
        if (e.lastStatus != null) {
          _cachedStatuses[deviceId] = e.lastStatus;
        }
      }
    } catch (_) {
      // Non-fatal for list summary.
    }
  }

  /// Builds a [TvApiClient] for the device's currently selected channel.
  Future<TvApiClient?> createApiForDevice(String deviceId) async {
    final device = store.findById(deviceId);
    if (device == null) return null;
    final resolution = channelFor(deviceId);

    if (_customApiFactory != null) {
      return _customApiFactory(device, resolution);
    }

    if (resolution.kind == TvChannelKind.lan) {
      final host = resolution.lanHost ?? device.lastLanHost;
      final port = resolution.lanPort ?? device.lastLanPort;
      final token = await store.getLanToken(deviceId);
      if (host == null || port == null || token == null || token.isEmpty) {
        return null;
      }
      return TvApiClient(
        LanChannel(
          host: host,
          port: port,
          token: token,
          client: _httpClient,
        ),
      );
    }

    if (resolution.kind == TvChannelKind.remote) {
      final session = store.sessionToken;
      if (session == null || session.isEmpty) return null;
      return TvApiClient(
        RemoteChannel(
          serverBaseUrl: store.serverBaseUrl,
          deviceId: deviceId,
          sessionToken: session,
          client: _httpClient,
        ),
      );
    }

    return null;
  }

  // Account operations

  Future<AccountProfile> register(String email, String password) async {
    final profile = await accountService.register(email, password);
    _account = profile;
    _safeNotify();
    await _syncServerDevicesAfterAuth();
    return profile;
  }

  Future<AccountProfile> login(String email, String password) async {
    final profile = await accountService.login(email, password);
    _account = profile;
    _safeNotify();
    await _syncServerDevicesAfterAuth();
    return profile;
  }

  Future<void> _syncServerDevicesAfterAuth() async {
    try {
      final serverDevices = await accountService.listDevices();
      _applyServerSummaries(serverDevices);
      await store.mergeServerDevices(serverDevices);
    } catch (_) {
      // Non-fatal: user is already signed in.
    }
    await refreshAllChannels(fetchStatuses: true);
  }

  Future<void> logout() async {
    await accountService.logout();
    _account = null;
    _serverSummaries.clear();
    _remoteOfflineFlags.clear();
    _awaitingSubscriptionReturn = false;
    _safeNotify();
    await refreshAllChannels(fetchStatuses: false);
  }

  Future<void> deleteAccount() async {
    await accountService.deleteAccount();
    _account = null;
    _serverSummaries.clear();
    _remoteOfflineFlags.clear();
    _awaitingSubscriptionReturn = false;
    _safeNotify();
    await refreshAllChannels(fetchStatuses: false);
  }

  Future<AccountProfile?> refreshAccountAndServerDevices({
    bool silent = false,
  }) async {
    if (!store.hasSessionToken) {
      _account = null;
      _safeNotify();
      return null;
    }
    try {
      final profile = await accountService.getMe();
      _account = profile;
      try {
        final serverDevices = await accountService.listDevices();
        _applyServerSummaries(serverDevices);
        await store.mergeServerDevices(serverDevices);
      } catch (_) {
        // Ignore transient device list errors when profile succeeded.
      }
      _safeNotify();
      return profile;
    } on TvApiException catch (e) {
      if (e.errorCode == 'unauthorized') {
        await store.clearAccountBindings();
        _account = null;
        _serverSummaries.clear();
        _safeNotify();
      }
      if (!silent) rethrow;
      return null;
    } catch (_) {
      if (!silent) rethrow;
      return null;
    }
  }

  void _applyServerSummaries(List<ServerDeviceSummary> summaries) {
    _serverSummaries.clear();
    for (final s in summaries) {
      _serverSummaries[s.deviceId] = s;
      if (s.lastStatus != null && _cachedStatuses[s.deviceId] == null) {
        _cachedStatuses[s.deviceId] = s.lastStatus;
      }
      if (!s.online) {
        _remoteOfflineFlags[s.deviceId] = true;
      } else {
        _remoteOfflineFlags[s.deviceId] = false;
      }
    }
  }

  /// Opens one-time subscription URL in system browser and flags return retry.
  Future<Uri> openSubscribePage() async {
    final uri = await accountService.openSubscribePage();
    _awaitingSubscriptionReturn = true;
    return uri;
  }

  /// Automatically retries `getMe()` after returning from browser checkout to
  /// tolerate webhook propagation delay (docs/implementation.md 6.4).
  Future<void> refreshSubscriptionWithRetries() async {
    if (_pollingSubscription || !store.hasSessionToken) return;
    _pollingSubscription = true;
    _safeNotify();

    try {
      // Attempt 1 immediately, followed by configured retry delays (2s, 4s, 6s -> 4 total).
      for (var attempt = 0; attempt <= subscriptionRetryDelays.length; attempt++) {
        if (_disposed || !store.hasSessionToken) break;
        if (attempt > 0) {
          await Future<void>.delayed(subscriptionRetryDelays[attempt - 1]);
          if (_disposed || !store.hasSessionToken) break;
        }
        try {
          final profile = await accountService.getMe();
          _account = profile;
          _safeNotify();
          if (profile.subscriptionActive) {
            break;
          }
        } catch (_) {
          // Continue retrying on transient errors.
        }
      }
    } finally {
      _pollingSubscription = false;
      _safeNotify();
    }
  }

  Future<ServerDeviceSummary> bindDevice(String code) async {
    final summary = await accountService.bindDevice(code);
    _serverSummaries[summary.deviceId] = summary;
    if (summary.lastStatus != null) {
      _cachedStatuses[summary.deviceId] = summary.lastStatus;
    }
    await resolveChannelForDevice(summary.deviceId);
    return summary;
  }

  Future<void> unbindDevice(String deviceId) async {
    await accountService.unbindDevice(deviceId);
    _serverSummaries.remove(deviceId);
    _remoteOfflineFlags.remove(deviceId);
    if (store.findById(deviceId) != null) {
      await resolveChannelForDevice(deviceId);
    } else {
      _channels.remove(deviceId);
      _cachedStatuses.remove(deviceId);
      _safeNotify();
    }
  }

  Future<void> removeDeviceLocally(String deviceId) async {
    await store.remove(deviceId);
    _channels.remove(deviceId);
    _cachedStatuses.remove(deviceId);
    _remoteOfflineFlags.remove(deviceId);
    _safeNotify();
  }
}

/// InheritedNotifier providing [AppController] to the widget tree.
class AppControllerScope extends InheritedNotifier<AppController> {
  const AppControllerScope({
    super.key,
    required AppController controller,
    required super.child,
  }) : super(notifier: controller);

  static AppController of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<AppControllerScope>();
    assert(scope != null, 'AppControllerScope not found in widget tree');
    return scope!.notifier!;
  }
}
