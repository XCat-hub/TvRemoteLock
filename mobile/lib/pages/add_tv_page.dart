import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../channel/lan_channel.dart';
import '../discovery/lan_discovery.dart';
import '../l10n/app_localizations.dart';
import '../models/tv_models.dart';
import '../state/app_controller.dart';
import 'account_page.dart';
import 'pin_login_page.dart';
import 'tv_status_page.dart';

/// Add TV page with three sections:
/// 1) Local network mDNS discovery
/// 2) Manual LAN IP + port connection
/// 3) Bind via 6-digit account bind code
/// See docs/implementation.md 6.4, 6.5.
class AddTvPage extends StatefulWidget {
  const AddTvPage({super.key});

  @override
  State<AddTvPage> createState() => _AddTvPageState();
}

class _AddTvPageState extends State<AddTvPage> {
  final _hostController = TextEditingController();
  final _portController = TextEditingController(text: '$kDefaultLanPort');
  final _bindCodeController = TextEditingController();

  StreamSubscription<List<DiscoveredTv>>? _scanSub;
  List<DiscoveredTv> _discovered = const [];
  bool _scanning = false;
  bool _manualConnecting = false;
  bool _binding = false;
  String? _manualError;
  String? _bindError;
  bool _startedScan = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_startedScan) {
      _startedScan = true;
      _startScan();
    }
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    _hostController.dispose();
    _portController.dispose();
    _bindCodeController.dispose();
    super.dispose();
  }

  void _startScan() {
    _scanSub?.cancel();
    setState(() {
      _scanning = true;
    });
    final controller = AppControllerScope.of(context);
    _scanSub = controller.discovery.scan().listen(
      (tvs) {
        if (!mounted) return;
        setState(() {
          _discovered = tvs;
        });
      },
      onError: (_) {
        if (!mounted) return;
        setState(() {
          _scanning = false;
        });
      },
      onDone: () {
        if (!mounted) return;
        setState(() {
          _scanning = false;
        });
      },
    );
  }

  Future<void> _connectManual() async {
    final l10n = AppLocalizations.of(context);
    final host = _hostController.text.trim();
    final port = int.tryParse(_portController.text.trim());
    if (host.isEmpty || port == null || port <= 0 || port > 65535) {
      setState(() => _manualError = l10n.invalidHostOrPort);
      return;
    }

    setState(() {
      _manualConnecting = true;
      _manualError = null;
    });

    try {
      final info = await LanChannel.probeInfo(
        host: host,
        port: port,
        timeout: const Duration(seconds: 4),
      );
      if (!mounted) return;
      if (info == null) {
        setState(() {
          _manualError = l10n.manualProbeFailed;
        });
        return;
      }
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => PinLoginPage(
            host: host,
            port: port,
            deviceId: info.deviceId,
            deviceName: info.deviceName,
            protocolVersion: info.protocolVersion,
            appVersion: info.appVersion,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _manualError = l10n.errorMessage(e);
      });
    } finally {
      if (mounted) {
        setState(() => _manualConnecting = false);
      }
    }
  }

  Future<void> _submitBindCode() async {
    final l10n = AppLocalizations.of(context);
    final controller = AppControllerScope.of(context);
    final code = _bindCodeController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _bindError = l10n.bindCodeInvalid);
      return;
    }

    setState(() {
      _binding = true;
      _bindError = null;
    });

    try {
      final summary = await controller.bindDevice(code);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.bindSuccess)),
      );
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => TvStatusPage(deviceId: summary.deviceId),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _bindError = l10n.errorMessage(e));
    } finally {
      if (mounted) {
        setState(() => _binding = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.addTvTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Section 1: mDNS LAN discovery
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.wifi_find, color: scheme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          l10n.sectionDiscovery,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (_scanning) ...[
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 8),
                      ],
                      TextButton(
                        onPressed: _startScan,
                        child: Text(l10n.rescan),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_discovered.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        l10n.noTvsDiscovered,
                        style: textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    Column(
                      children: _discovered.map((tv) {
                        final existing = controller.deviceById(tv.deviceId);
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            backgroundColor: scheme.primaryContainer,
                            child: Icon(
                              Icons.tv,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                          title: Text(tv.deviceName),
                          subtitle: Text('${tv.host}:${tv.port}'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (existing != null)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: Chip(
                                    label: Text(l10n.alreadyAdded),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ),
                              const Icon(Icons.chevron_right),
                            ],
                          ),
                          onTap: () {
                            Navigator.of(context).pushReplacement(
                              MaterialPageRoute<void>(
                                builder: (_) => PinLoginPage(
                                  host: tv.host,
                                  port: tv.port,
                                  deviceId: tv.deviceId,
                                  deviceName: tv.deviceName,
                                  protocolVersion: tv.protocolVersion,
                                ),
                              ),
                            );
                          },
                        );
                      }).toList(),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Section 2: Manual IP + port
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.lan_outlined, color: scheme.primary),
                      const SizedBox(width: 10),
                      Text(
                        l10n.sectionManual,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _hostController,
                          keyboardType: TextInputType.url,
                          textInputAction: TextInputAction.next,
                          decoration: InputDecoration(
                            labelText: l10n.hostLabel,
                            hintText: l10n.hostHint,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: _portController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: InputDecoration(
                            labelText: l10n.portLabel,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_manualError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _manualError!,
                      style: textTheme.bodySmall?.copyWith(color: scheme.error),
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: _manualConnecting ? null : _connectManual,
                      icon: _manualConnecting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.login),
                      label: Text(l10n.connect),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Section 3: 6-digit account bind code
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.cloud_outlined, color: scheme.primary),
                      const SizedBox(width: 10),
                      Text(
                        l10n.sectionBindCode,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (!controller.isSignedIn) ...[
                    Text(
                      l10n.bindSignInRequired,
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const AccountPage(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.person_outline),
                        label: Text(l10n.goToAccount),
                      ),
                    ),
                  ] else ...[
                    TextField(
                      controller: _bindCodeController,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      decoration: InputDecoration(
                        labelText: l10n.bindCodeLabel,
                        helperText: l10n.bindCodeHint,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    if (_bindError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _bindError!,
                        style:
                            textTheme.bodySmall?.copyWith(color: scheme.error),
                      ),
                    ],
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _binding ? null : _submitBindCode,
                        icon: _binding
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.link),
                        label: Text(l10n.bindTv),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
