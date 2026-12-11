import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../models/tv_models.dart';
import '../state/app_controller.dart';
import '../widgets/channel_badge.dart';
import 'pin_login_page.dart';

/// TV settings page: change PIN (LAN only), unbind from account, remove from local list.
/// See docs/implementation.md 6.5.
class TvSettingsPage extends StatefulWidget {
  const TvSettingsPage({super.key, required this.deviceId});

  final String deviceId;

  @override
  State<TvSettingsPage> createState() => _TvSettingsPageState();
}

class _TvSettingsPageState extends State<TvSettingsPage> {
  final _oldPinController = TextEditingController();
  final _newPinController = TextEditingController();
  final _confirmPinController = TextEditingController();

  bool _changingPin = false;
  bool _unbinding = false;
  bool _removing = false;
  String? _pinError;

  @override
  void dispose() {
    _oldPinController.dispose();
    _newPinController.dispose();
    _confirmPinController.dispose();
    super.dispose();
  }

  Future<void> _submitChangePin() async {
    if (_changingPin) return;
    final l10n = AppLocalizations.of(context);
    final controller = AppControllerScope.of(context);

    final oldPin = _oldPinController.text.trim();
    final newPin = _newPinController.text.trim();
    final confirmPin = _confirmPinController.text.trim();

    if (!RegExp(r'^\d{4,6}$').hasMatch(oldPin) ||
        !RegExp(r'^\d{4,6}$').hasMatch(newPin)) {
      setState(() => _pinError = l10n.pinValidationError);
      return;
    }
    if (newPin != confirmPin) {
      setState(() => _pinError = l10n.pinMismatch);
      return;
    }

    setState(() {
      _changingPin = true;
      _pinError = null;
    });

    try {
      final api = await controller.createApiForDevice(widget.deviceId);
      if (api == null || api.channelKind != TvChannelKind.lan) {
        throw const TvApiException(
          statusCode: 400,
          errorCode: 'lan_only',
          message: 'LAN only',
        );
      }

      final device = controller.deviceById(widget.deviceId);
      final resolution = controller.channelFor(widget.deviceId);
      final host = resolution.lanHost ?? device?.lastLanHost;
      final port = resolution.lanPort ?? device?.lastLanPort;

      await api.changePin(oldPin, newPin);
      await controller.clearLanToken(widget.deviceId);
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.changePinSuccess)),
      );

      if (host != null && port != null) {
        // Pop back to root and open PIN login so user signs in with the new PIN.
        Navigator.of(context).popUntil((route) => route.isFirst);
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PinLoginPage(
              host: host,
              port: port,
              deviceId: widget.deviceId,
              deviceName: device?.deviceName,
              protocolVersion: device?.protocolVersion,
              appVersion: device?.appVersion,
              noticeMessage: l10n.changePinSuccess,
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _pinError = l10n.errorMessage(e));
    } finally {
      if (mounted) {
        setState(() => _changingPin = false);
      }
    }
  }

  Future<void> _confirmAndUnbind() async {
    if (_unbinding) return;
    final l10n = AppLocalizations.of(context);
    final controller = AppControllerScope.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.unbindTitle),
        content: Text(l10n.unbindConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.confirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _unbinding = true);
    try {
      await controller.unbindDevice(widget.deviceId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.unbindSuccess)),
      );
      if (controller.deviceById(widget.deviceId) == null) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.errorMessage(e))),
      );
    } finally {
      if (mounted) {
        setState(() => _unbinding = false);
      }
    }
  }

  Future<void> _confirmAndRemoveLocal() async {
    if (_removing) return;
    final l10n = AppLocalizations.of(context);
    final controller = AppControllerScope.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.removeLocalTitle),
        content: Text(l10n.removeLocalConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.remove),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _removing = true);
    await controller.removeDeviceLocally(widget.deviceId);
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final device = controller.deviceById(widget.deviceId);
    final resolution = controller.channelFor(widget.deviceId);
    final isLan = resolution.kind == TvChannelKind.lan;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.tvSettingsTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Device Info card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.deviceInfoTitle,
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _InfoRow(
                    label: l10n.currentChannelLabel,
                    trailing: ChannelBadge(
                      kind: resolution.kind,
                      remoteOffline: controller.isRemoteOffline(widget.deviceId),
                    ),
                  ),
                  const Divider(),
                  _InfoRow(
                    label: l10n.deviceIdLabel,
                    value: widget.deviceId,
                  ),
                  if (device?.lastLanHost != null) ...[
                    const Divider(),
                    _InfoRow(
                      label: l10n.lanAddressLabel,
                      value: '${device!.lastLanHost}:${device.lastLanPort ?? kDefaultLanPort}',
                    ),
                  ],
                  const Divider(),
                  _InfoRow(
                    label: l10n.accountBindingLabel,
                    value: (device?.boundToAccount ?? false)
                        ? l10n.boundStatus
                        : l10n.notBoundStatus,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Change PIN card (LAN only)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.password_outlined, color: scheme.primary),
                      const SizedBox(width: 10),
                      Text(
                        l10n.changePinTitle,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (!isLan)
                    Text(
                      l10n.changePinLanOnly,
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    )
                  else ...[
                    Text(
                      l10n.changePinWarning,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _oldPinController,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: l10n.oldPinLabel,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _newPinController,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: l10n.newPinLabel,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _confirmPinController,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: l10n.confirmNewPinLabel,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    if (_pinError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _pinError!,
                        style:
                            textTheme.bodySmall?.copyWith(color: scheme.error),
                      ),
                    ],
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _changingPin ? null : _submitChangePin,
                        child: _changingPin
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(l10n.changePinButton),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Account unbind & local removal
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                if ((device?.boundToAccount ?? false) && controller.isSignedIn) ...[
                  ListTile(
                    leading: Icon(Icons.link_off, color: scheme.error),
                    title: Text(l10n.unbindTitle),
                    subtitle: Text(l10n.unbindSubtitle),
                    enabled: !_unbinding,
                    onTap: _confirmAndUnbind,
                  ),
                  const Divider(height: 1),
                ],
                ListTile(
                  leading: Icon(Icons.delete_outline, color: scheme.error),
                  title: Text(
                    l10n.removeLocalTitle,
                    style: TextStyle(color: scheme.error),
                  ),
                  subtitle: Text(l10n.removeLocalSubtitle),
                  enabled: !_removing,
                  onTap: _confirmAndRemoveLocal,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    this.value,
    this.trailing,
  });

  final String label;
  final String? value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(
            label,
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: trailing ??
                  SelectableText(
                    value ?? '',
                    textAlign: TextAlign.end,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
