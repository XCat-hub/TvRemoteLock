import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/tv_api.dart';
import '../channel/lan_channel.dart';
import '../l10n/app_localizations.dart';
import '../models/tv_models.dart';
import '../state/app_controller.dart';
import 'tv_status_page.dart';

/// PIN login page: exchanges a 4–6 digit TV PIN for a 90-day LAN token.
/// Handles invalid PIN and `pin_locked` countdown. See docs/implementation.md 6.4, 6.5.
class PinLoginPage extends StatefulWidget {
  const PinLoginPage({
    super.key,
    required this.host,
    required this.port,
    this.deviceId,
    this.deviceName,
    this.protocolVersion,
    this.appVersion,
    this.noticeMessage,
  });

  final String host;
  final int port;
  final String? deviceId;
  final String? deviceName;
  final int? protocolVersion;
  final String? appVersion;
  final String? noticeMessage;

  @override
  State<PinLoginPage> createState() => _PinLoginPageState();
}

class _PinLoginPageState extends State<PinLoginPage> {
  final _pinController = TextEditingController();
  bool _obscure = true;
  bool _submitting = false;
  String? _errorText;
  int _lockoutRemainingSeconds = 0;
  Timer? _countdownTimer;

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _pinController.dispose();
    super.dispose();
  }

  void _startLockoutCountdown(int seconds) {
    _countdownTimer?.cancel();
    setState(() {
      _lockoutRemainingSeconds = seconds > 0 ? seconds : 300;
    });
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_lockoutRemainingSeconds <= 1) {
        timer.cancel();
        setState(() {
          _lockoutRemainingSeconds = 0;
          _errorText = null;
        });
      } else {
        setState(() {
          _lockoutRemainingSeconds -= 1;
        });
      }
    });
  }

  Future<void> _submit() async {
    if (_lockoutRemainingSeconds > 0 || _submitting) return;
    final l10n = AppLocalizations.of(context);
    final controller = AppControllerScope.of(context);
    final pin = _pinController.text.trim();

    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      setState(() => _errorText = l10n.pinValidationError);
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    final channel = LanChannel(host: widget.host, port: widget.port);
    try {
      final api = TvApiClient(channel);
      final token = await api.loginWithPin(pin);

      String? deviceId = widget.deviceId;
      String deviceName = widget.deviceName ?? '';
      int? protocolVersion = widget.protocolVersion;
      String? appVersion = widget.appVersion;

      if (deviceId == null || deviceId.isEmpty || deviceName.isEmpty) {
        try {
          final info = await api.getInfo();
          deviceId = info.deviceId;
          deviceName = info.deviceName;
          protocolVersion = info.protocolVersion;
          appVersion = info.appVersion;
        } catch (_) {
          // Proceed with provided metadata if /info fails after login.
        }
      }

      if (deviceId == null || deviceId.isEmpty) {
        throw const TvApiException(
          statusCode: 500,
          errorCode: 'invalid_response',
          message: 'Missing deviceId.',
        );
      }

      await controller.saveLanDevice(
        deviceId: deviceId,
        deviceName: deviceName.isNotEmpty ? deviceName : widget.host,
        host: widget.host,
        port: widget.port,
        token: token,
        protocolVersion: protocolVersion,
        appVersion: appVersion,
      );

      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => TvStatusPage(deviceId: deviceId!),
        ),
      );
    } on TvApiException catch (e) {
      if (!mounted) return;
      if (e.errorCode == 'pin_locked') {
        _startLockoutCountdown(e.retryAfterSeconds ?? 300);
      } else {
        setState(() => _errorText = l10n.errorMessage(e));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorText = l10n.errorMessage(e));
    } finally {
      channel.close();
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final displayName =
        (widget.deviceName != null && widget.deviceName!.isNotEmpty)
            ? widget.deviceName!
            : widget.host;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.pinLoginTitle)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (widget.noticeMessage != null) ...[
            Card(
              color: scheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      color: scheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.noticeMessage!,
                        style: textTheme.bodyMedium?.copyWith(
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: scheme.primaryContainer,
                        child: Icon(
                          Icons.tv,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayName,
                              style: textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${widget.host}:${widget.port}',
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.pinLoginSubtitle,
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _pinController,
                    autofocus: true,
                    obscureText: _obscure,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: l10n.pinLabel,
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        onPressed: () => setState(() => _obscure = !_obscure),
                        icon: Icon(
                          _obscure ? Icons.visibility : Icons.visibility_off,
                        ),
                      ),
                    ),
                  ),
                  if (_lockoutRemainingSeconds > 0) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.lock_clock,
                            color: scheme.onErrorContainer,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              l10n.pinLockedCountdown(_lockoutRemainingSeconds),
                              style: textTheme.bodyMedium?.copyWith(
                                color: scheme.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (_errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _errorText!,
                      style: textTheme.bodySmall?.copyWith(color: scheme.error),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: (_submitting || _lockoutRemainingSeconds > 0)
                          ? null
                          : _submit,
                      child: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(l10n.signInToTv),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
