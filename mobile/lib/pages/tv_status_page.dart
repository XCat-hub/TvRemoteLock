import 'dart:async';

import 'package:flutter/material.dart' hide LockState;
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../models/tv_models.dart';
import '../state/app_controller.dart';
import '../widgets/channel_badge.dart';
import 'account_page.dart';
import 'history_page.dart';
import 'pin_login_page.dart';
import 'rules_page.dart';
import 'tv_settings_page.dart';

/// TV status & control page.
/// - Polls foreground status every 5s on LAN and every 10s on Remote.
/// - Stops polling when leaving page or app enters background.
/// - Handles protection warning, clock skew >5 min, offline lastStatus,
///   subscription_required, LAN token expiry -> PIN login, and protocol version notices.
/// See docs/implementation.md 6.5, 6.6, 6.7.
class TvStatusPage extends StatefulWidget {
  const TvStatusPage({
    super.key,
    required this.deviceId,
    this.enablePolling = true,
  });

  final String deviceId;
  final bool enablePolling;

  @override
  State<TvStatusPage> createState() => _TvStatusPageState();
}

class _TvStatusPageState extends State<TvStatusPage>
    with WidgetsBindingObserver {
  Timer? _pollTimer;
  TvStatus? _status;
  bool _loading = true;
  bool _mutating = false;
  bool _pageVisible = true;
  bool _inForeground = true;
  bool _remoteOffline = false;
  int? _lastSeenAt;
  bool _subscriptionRequired = false;
  String? _errorText;
  bool _initialized = false;
  bool _redirectingToPin = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final controller = AppControllerScope.of(context);
      _status = controller.cachedStatusFor(widget.deviceId);
      final summary = controller.serverSummaryFor(widget.deviceId);
      if (summary != null && !summary.online) {
        _lastSeenAt = summary.lastSeenAt;
      }
      unawaited(_initialLoad());
    }
  }

  @override
  void dispose() {
    _stopPolling();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _inForeground = true;
      if (_pageVisible) {
        unawaited(_reselectAndFetch());
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _inForeground = false;
      _stopPolling();
    }
  }

  Future<void> _initialLoad() async {
    final controller = AppControllerScope.of(context);
    final currentChannel = controller.channelFor(widget.deviceId);
    if (currentChannel.kind == TvChannelKind.unreachable) {
      await controller.resolveChannelForDevice(widget.deviceId);
    }
    await _fetchStatus(allowReselect: true);
    _schedulePolling();
  }

  Future<void> _reselectAndFetch() async {
    if (!mounted) return;
    final controller = AppControllerScope.of(context);
    await controller.resolveChannelForDevice(widget.deviceId);
    await _fetchStatus(allowReselect: false);
    _schedulePolling();
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  void _schedulePolling() {
    _stopPolling();
    if (!widget.enablePolling || !_pageVisible || !_inForeground || !mounted) {
      return;
    }
    final controller = AppControllerScope.of(context);
    final channel = controller.channelFor(widget.deviceId);
    if (channel.kind == TvChannelKind.unreachable) return;

    final interval = channel.kind == TvChannelKind.lan
        ? const Duration(seconds: 5)
        : const Duration(seconds: 10);

    _pollTimer = Timer.periodic(interval, (_) {
      if (!mounted || !_pageVisible || !_inForeground || _mutating) return;
      unawaited(_fetchStatus(allowReselect: true, silent: true));
    });
  }

  Future<void> _fetchStatus({
    required bool allowReselect,
    bool silent = false,
  }) async {
    if (!mounted) return;
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);

    if (!silent) {
      setState(() {
        _loading = true;
        _errorText = null;
      });
    }

    var resolution = controller.channelFor(widget.deviceId);
    if (resolution.kind == TvChannelKind.unreachable && allowReselect) {
      resolution = await controller.resolveChannelForDevice(widget.deviceId);
    }
    if (!mounted) return;

    if (resolution.kind == TvChannelKind.unreachable) {
      setState(() {
        _loading = false;
        _remoteOffline = false;
        _subscriptionRequired = false;
        _errorText = null;
      });
      _stopPolling();
      return;
    }

    final api = await controller.createApiForDevice(widget.deviceId);
    if (!mounted) return;
    if (api == null) {
      setState(() {
        _loading = false;
      });
      return;
    }

    try {
      final status = await api.getStatus();
      if (!mounted) return;
      controller.updateCachedStatus(
        widget.deviceId,
        status,
        remoteOffline: false,
      );
      setState(() {
        _status = status;
        _loading = false;
        _remoteOffline = false;
        _subscriptionRequired = false;
        _errorText = null;
      });
    } on TvApiException catch (e) {
      if (!mounted) return;
      await _handleApiError(e, resolution.kind, allowReselect: allowReselect);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorText = l10n.errorMessage(e);
      });
    }
  }

  Future<void> _handleApiError(
    TvApiException error,
    TvChannelKind channelKind, {
    required bool allowReselect,
  }) async {
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);

    // 6.7: LAN token expired -> automatically return to PIN login
    if (channelKind == TvChannelKind.lan && error.errorCode == 'unauthorized') {
      _stopPolling();
      if (_redirectingToPin) return;
      _redirectingToPin = true;
      final device = controller.deviceById(widget.deviceId);
      final host =
          controller.channelFor(widget.deviceId).lanHost ?? device?.lastLanHost;
      final port =
          controller.channelFor(widget.deviceId).lanPort ?? device?.lastLanPort;
      await controller.clearLanToken(widget.deviceId);
      if (!mounted) return;
      if (host != null && port != null) {
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => PinLoginPage(
              host: host,
              port: port,
              deviceId: widget.deviceId,
              deviceName: device?.deviceName,
              protocolVersion: device?.protocolVersion,
              appVersion: device?.appVersion,
              noticeMessage: l10n.lanTokenExpiredNotice,
            ),
          ),
        );
      } else {
        setState(() {
          _loading = false;
          _errorText = l10n.lanTokenExpiredNotice;
        });
      }
      return;
    }

    // 6.7: Remote device offline -> display lastStatus & lastSeenAt, disable actions
    if (error.errorCode == 'device_offline') {
      final fallbackStatus = error.lastStatus ?? _status;
      controller.updateCachedStatus(
        widget.deviceId,
        fallbackStatus,
        remoteOffline: true,
      );
      setState(() {
        _loading = false;
        _remoteOffline = true;
        _subscriptionRequired = false;
        _lastSeenAt = error.lastSeenAt ?? _lastSeenAt;
        if (error.lastStatus != null) {
          _status = error.lastStatus;
        }
        _errorText = null;
      });
      return;
    }

    // 6.7: Remote subscription invalid -> show subscribe entry, disable actions
    if (error.errorCode == 'subscription_required') {
      setState(() {
        _loading = false;
        _subscriptionRequired = true;
        _remoteOffline = false;
        _errorText = null;
      });
      return;
    }

    // 6.3: On LAN failure, re-evaluate channel (may fall back to Remote)
    if (channelKind == TvChannelKind.lan &&
        allowReselect &&
        (error.errorCode == 'network_error' || error.errorCode == 'timeout')) {
      final newRes = await controller.resolveChannelForDevice(widget.deviceId);
      if (!mounted) return;
      if (newRes.kind == TvChannelKind.remote) {
        _schedulePolling();
        await _fetchStatus(allowReselect: false);
        return;
      }
    }

    setState(() {
      _loading = false;
      _errorText = l10n.errorMessage(error);
    });
  }

  Future<void> _performMutation(
    Future<TvStatus> Function() action, {
    required String successMessage,
  }) async {
    if (_mutating) return;
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);
    final channelKind = controller.channelFor(widget.deviceId).kind;

    setState(() => _mutating = true);
    try {
      final updated = await action();
      if (!mounted) return;
      controller.updateCachedStatus(
        widget.deviceId,
        updated,
        remoteOffline: false,
      );
      setState(() {
        _status = updated;
        _remoteOffline = false;
        _subscriptionRequired = false;
        _errorText = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(successMessage)),
      );
    } on TvApiException catch (e) {
      if (!mounted) return;
      await _handleApiError(e, channelKind, allowReselect: true);
      if (mounted &&
          e.errorCode != 'device_offline' &&
          e.errorCode != 'subscription_required' &&
          !(channelKind == TvChannelKind.lan &&
              e.errorCode == 'unauthorized')) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorMessage(e))),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.errorMessage(e))),
      );
    } finally {
      if (mounted) {
        setState(() => _mutating = false);
      }
    }
  }

  Future<void> _addBonus(int minutes) async {
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);
    final api = await controller.createApiForDevice(widget.deviceId);
    if (api == null) return;
    await _performMutation(
      () => api.addBonus(minutes),
      successMessage: l10n.bonusAddedMessage(minutes),
    );
  }

  Future<void> _showCustomBonusDialog() async {
    final l10n = AppLocalizations.of(context);
    final textController = TextEditingController();
    String? dialogError;

    final chosen = await showDialog<int>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(l10n.customBonusTitle),
              content: TextField(
                controller: textController,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: l10n.customBonusLabel,
                  errorText: dialogError,
                  border: const OutlineInputBorder(),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.cancel),
                ),
                FilledButton(
                  onPressed: () {
                    final parsed = int.tryParse(textController.text.trim());
                    if (parsed == null || parsed < 1 || parsed > 180) {
                      setDialogState(
                        () => dialogError = l10n.customBonusInvalid,
                      );
                      return;
                    }
                    Navigator.of(context).pop(parsed);
                  },
                  child: Text(l10n.ok),
                ),
              ],
            );
          },
        );
      },
    );

    textController.dispose();
    if (chosen != null && mounted) {
      await _addBonus(chosen);
    }
  }

  Future<void> _lockTv() async {
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);
    final api = await controller.createApiForDevice(widget.deviceId);
    if (api == null) return;
    await _performMutation(
      api.lock,
      successMessage: l10n.tvLockedSuccess,
    );
  }

  Future<void> _unlockTv() async {
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);
    final api = await controller.createApiForDevice(widget.deviceId);
    if (api == null) return;
    await _performMutation(
      api.unlock,
      successMessage: l10n.tvUnlockedSuccess,
    );
  }

  Future<void> _openSubscribeBrowser() async {
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);
    try {
      await controller.openSubscribePage();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.errorMessage(e))),
      );
    }
  }

  Future<void> _pushPaused(Widget page) async {
    _pageVisible = false;
    _stopPolling();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => page),
    );
    if (!mounted) return;
    final controller = AppControllerScope.of(context);
    if (controller.deviceById(widget.deviceId) == null) {
      // Device was removed in settings.
      Navigator.of(context).maybePop();
      return;
    }
    _pageVisible = true;
    await _fetchStatus(allowReselect: true, silent: true);
    _schedulePolling();
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final device = controller.deviceById(widget.deviceId);
    final resolution = controller.channelFor(widget.deviceId);
    final tvName = _status?.deviceName.isNotEmpty == true
        ? _status!.deviceName
        : (device?.deviceName.isNotEmpty == true
            ? device!.deviceName
            : widget.deviceId);

    final controlsEnabled = !_mutating &&
        !_remoteOffline &&
        !_subscriptionRequired &&
        resolution.kind != TvChannelKind.unreachable &&
        _status != null;

    final int? clockSkewMinutes = _computeClockSkewMinutes(_status);
    final int? protocolVersion = device?.protocolVersion;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tvName, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Center(
              child: ChannelBadge(
                kind: resolution.kind,
                remoteOffline: _remoteOffline,
              ),
            ),
          ),
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: _reselectAndFetch,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _reselectAndFetch,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            // Protocol version notice (4.8 & 6.7)
            if (protocolVersion != null &&
                protocolVersion < kSupportedProtocolVersion) ...[
              _BannerCard(
                icon: Icons.system_update,
                color: scheme.secondaryContainer,
                onColor: scheme.onSecondaryContainer,
                title: l10n.tvUpgradeNotice,
              ),
              const SizedBox(height: 12),
            ] else if (protocolVersion != null &&
                protocolVersion > kSupportedProtocolVersion) ...[
              _BannerCard(
                icon: Icons.system_update_alt,
                color: scheme.secondaryContainer,
                onColor: scheme.onSecondaryContainer,
                title: l10n.appUpgradeNotice,
              ),
              const SizedBox(height: 12),
            ],

            // Protection inactive warning (6.5)
            if (_status != null && !_status!.protection.accessibility) ...[
              _BannerCard(
                icon: Icons.warning_amber_rounded,
                color: scheme.errorContainer,
                onColor: scheme.onErrorContainer,
                title: l10n.protectionInactiveTitle,
                body: l10n.protectionInactiveBody,
              ),
              const SizedBox(height: 12),
            ],

            // Clock skew warning (> 5 minutes)
            if (clockSkewMinutes != null) ...[
              _BannerCard(
                icon: Icons.schedule,
                color: scheme.tertiaryContainer,
                onColor: scheme.onTertiaryContainer,
                title: l10n.clockSkewTitle,
                body: l10n.clockSkewBody(clockSkewMinutes),
              ),
              const SizedBox(height: 12),
            ],

            // Remote offline banner (6.7)
            if (_remoteOffline) ...[
              _BannerCard(
                icon: Icons.cloud_off,
                color: scheme.surfaceContainerHighest,
                onColor: scheme.onSurface,
                title: l10n.remoteOfflineTitle,
                body: l10n.remoteOfflineBody(
                  _lastSeenAt != null ? l10n.formatTimestamp(_lastSeenAt!) : null,
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Subscription required banner (6.7) — NO price shown!
            if (_subscriptionRequired) ...[
              Card(
                color: scheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.workspace_premium_outlined,
                            color: scheme.onSecondaryContainer,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              l10n.subscriptionRequiredTitle,
                              style: textTheme.titleSmall?.copyWith(
                                color: scheme.onSecondaryContainer,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.subscriptionRequiredBody,
                        style: textTheme.bodyMedium?.copyWith(
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _openSubscribeBrowser,
                        icon: const Icon(Icons.open_in_browser),
                        label: Text(l10n.subscribe),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Unreachable card
            if (resolution.kind == TvChannelKind.unreachable) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.link_off, color: scheme.error),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              l10n.unreachableTitle,
                              style: textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        l10n.unreachableReasonText(
                          resolution.unreachableReason,
                        ),
                        style: textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: _reselectAndFetch,
                            icon: const Icon(Icons.refresh),
                            label: Text(l10n.retry),
                          ),
                          if (device != null &&
                              device.lastLanHost != null &&
                              device.lastLanPort != null &&
                              !device.hasLanToken)
                            OutlinedButton.icon(
                              onPressed: () {
                                Navigator.of(context).pushReplacement(
                                  MaterialPageRoute<void>(
                                    builder: (_) => PinLoginPage(
                                      host: device.lastLanHost!,
                                      port: device.lastLanPort!,
                                      deviceId: device.deviceId,
                                      deviceName: device.deviceName,
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.pin_outlined),
                              label: Text(l10n.pinLoginTitle),
                            ),
                          if (!controller.isSignedIn)
                            OutlinedButton.icon(
                              onPressed: () => _pushPaused(const AccountPage()),
                              icon: const Icon(Icons.person_outline),
                              label: Text(l10n.goToAccount),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ] else if (_loading && _status == null) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              ),
            ] else if (_errorText != null && _status == null) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Icon(Icons.error_outline, size: 40, color: scheme.error),
                      const SizedBox(height: 12),
                      Text(_errorText!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _reselectAndFetch,
                        icon: const Icon(Icons.refresh),
                        label: Text(l10n.retry),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Status visualization & controls (shown whenever we have a status, including offline lastStatus)
            if (_status != null) ...[
              if (!_status!.enabled) ...[
                _BannerCard(
                  icon: Icons.pause_circle_outline,
                  color: scheme.surfaceContainerHighest,
                  onColor: scheme.onSurface,
                  title: l10n.masterSwitchOffNotice,
                ),
                const SizedBox(height: 12),
              ],
              _UsageSummaryCard(status: _status!),
              const SizedBox(height: 16),

              // Quick Bonus section
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.quickBonusTitle,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          for (final mins in const [5, 10, 15]) ...[
                            Expanded(
                              child: FilledButton.tonal(
                                onPressed: controlsEnabled
                                    ? () => _addBonus(mins)
                                    : null,
                                child: Text('+$mins'),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: OutlinedButton(
                              onPressed: controlsEnabled
                                  ? _showCustomBonusDialog
                                  : null,
                              child: Text(
                                l10n.customBonus,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Lock / Unlock controls
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.error,
                        foregroundColor: scheme.onError,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: (controlsEnabled &&
                              !(_status!.state == LockState.locked &&
                                  _status!.lockReason == LockReason.manual))
                          ? _lockTv
                          : null,
                      icon: const Icon(Icons.lock_outline),
                      label: Text(l10n.lockNow),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: (controlsEnabled &&
                              _status!.state == LockState.locked &&
                              _status!.lockReason == LockReason.manual)
                          ? _unlockTv
                          : null,
                      icon: const Icon(Icons.lock_open_outlined),
                      label: Text(l10n.unlockNow),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],

            if (_errorText != null && _status != null) ...[
              Text(
                _errorText!,
                style: textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
              const SizedBox(height: 12),
            ],

            // Navigation tiles for Rules, History, TV Settings
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.tune),
                    title: Text(l10n.navRules),
                    trailing: const Icon(Icons.chevron_right),
                    enabled: !_remoteOffline &&
                        !_subscriptionRequired &&
                        resolution.kind != TvChannelKind.unreachable,
                    onTap: () =>
                        _pushPaused(RulesPage(deviceId: widget.deviceId)),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.bar_chart_rounded),
                    title: Text(l10n.navHistory),
                    trailing: const Icon(Icons.chevron_right),
                    enabled: !_remoteOffline &&
                        !_subscriptionRequired &&
                        resolution.kind != TvChannelKind.unreachable,
                    onTap: () =>
                        _pushPaused(HistoryPage(deviceId: widget.deviceId)),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.settings_outlined),
                    title: Text(l10n.navSettings),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () =>
                        _pushPaused(TvSettingsPage(deviceId: widget.deviceId)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  int? _computeClockSkewMinutes(TvStatus? status) {
    if (status == null || status.deviceTimeMs <= 0) return null;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final diffMs = (nowMs - status.deviceTimeMs).abs();
    if (diffMs > 5 * 60 * 1000) {
      return (diffMs / 60000).round();
    }
    return null;
  }
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({
    required this.icon,
    required this.color,
    required this.onColor,
    required this.title,
    this.body,
  });

  final IconData icon;
  final Color color;
  final Color onColor;
  final String title;
  final String? body;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      color: color,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: onColor),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: textTheme.titleSmall?.copyWith(
                      color: onColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (body != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      body!,
                      style: textTheme.bodySmall?.copyWith(color: onColor),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UsageSummaryCard extends StatelessWidget {
  const _UsageSummaryCard({required this.status});

  final TvStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final int? totalBudgetSeconds = status.limitMinutes != null
        ? (status.limitMinutes! * 60) + status.bonusSeconds
        : null;
    final double? progress = totalBudgetSeconds == null
        ? null
        : (totalBudgetSeconds <= 0
            ? 1.0
            : (status.usedSeconds / totalBudgetSeconds).clamp(0.0, 1.0));

    final remainingText = status.remainingSeconds == null
        ? l10n.unlimited
        : l10n.formatDurationSeconds(status.remainingSeconds!);

    final progressColor = switch (status.state) {
      LockState.locked => scheme.error,
      LockState.warning => scheme.tertiary,
      LockState.unlocked => scheme.primary,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  status.date.isNotEmpty ? status.date : l10n.todayUsage,
                  style: textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                LockStateBadge(status: status),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              l10n.remainingLabel,
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              remainingText,
              style: textTheme.displaySmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: status.state == LockState.locked
                    ? scheme.error
                    : scheme.onSurface,
              ),
            ),
            const SizedBox(height: 16),
            if (progress != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 10,
                  color: progressColor,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
              const SizedBox(height: 18),
            ],
            Row(
              children: [
                Expanded(
                  child: _MetricTile(
                    label: l10n.usedLabel,
                    value: l10n.formatDurationSeconds(status.usedSeconds),
                  ),
                ),
                Expanded(
                  child: _MetricTile(
                    label: l10n.limitLabel,
                    value: l10n.formatLimitMinutes(status.limitMinutes),
                  ),
                ),
                Expanded(
                  child: _MetricTile(
                    label: l10n.bonusLabel,
                    value: status.bonusSeconds > 0
                        ? '+${l10n.formatDurationSeconds(status.bonusSeconds)}'
                        : '0',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}
