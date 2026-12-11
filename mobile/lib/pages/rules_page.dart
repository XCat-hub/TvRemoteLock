import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../models/tv_models.dart';
import '../state/app_controller.dart';

enum _LimitMode { limited, blocked, unlimited }

/// Rules editor page: master switch, Mon–Sun daily limits (minutes / 0 blocked / null unlimited),
/// plus quick batch actions for Weekdays (Mon–Fri) and Weekend (Sat–Sun).
/// See docs/implementation.md 6.5.
class RulesPage extends StatefulWidget {
  const RulesPage({super.key, required this.deviceId});

  final String deviceId;

  @override
  State<RulesPage> createState() => _RulesPageState();
}

class _RulesPageState extends State<RulesPage> {
  bool _loading = true;
  bool _saving = false;
  bool _enabled = true;
  List<int?> _dailyLimits = List<int?>.filled(7, 60);
  String? _errorText;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      unawaited(_loadRules());
    }
  }

  Future<void> _loadRules() async {
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);
    setState(() {
      _loading = true;
      _errorText = null;
    });

    try {
      final api = await controller.createApiForDevice(widget.deviceId);
      if (api == null) {
        throw const TvApiException(
          statusCode: 0,
          errorCode: 'unreachable',
          message: 'Device unreachable',
        );
      }
      final rules = await api.getRules();
      if (!mounted) return;
      setState(() {
        _enabled = rules.enabled;
        _dailyLimits = List<int?>.from(rules.dailyLimitMinutes);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorText = l10n.errorMessage(e);
      });
    }
  }

  Future<void> _saveRules() async {
    if (_saving) return;
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);

    setState(() => _saving = true);
    try {
      final api = await controller.createApiForDevice(widget.deviceId);
      if (api == null) {
        throw const TvApiException(
          statusCode: 0,
          errorCode: 'unreachable',
          message: 'Device unreachable',
        );
      }
      final updatedStatus = await api.putRules(
        TvRules(
          enabled: _enabled,
          dailyLimitMinutes: List<int?>.from(_dailyLimits),
        ),
      );
      controller.updateCachedStatus(
        widget.deviceId,
        updatedStatus,
        remoteOffline: false,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.rulesSaved)),
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.errorMessage(e))),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _editLimit({
    required String title,
    required int? initialValue,
    required ValueChanged<int?> onApply,
  }) async {
    final l10n = AppLocalizations.of(context);
    _LimitMode mode = initialValue == null
        ? _LimitMode.unlimited
        : (initialValue <= 0 ? _LimitMode.blocked : _LimitMode.limited);
    final minutesController = TextEditingController(
      text: (initialValue != null && initialValue > 0) ? '$initialValue' : '60',
    );
    String? validationError;

    final result = await showDialog<(bool, int?)>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(title),
              content: SingleChildScrollView(
                child: RadioGroup<_LimitMode>(
                  groupValue: mode,
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() {
                        mode = value;
                        validationError = null;
                      });
                    }
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      RadioListTile<_LimitMode>(
                        value: _LimitMode.limited,
                        title: Text(l10n.ruleModeLimit),
                        contentPadding: EdgeInsets.zero,
                      ),
                      if (mode == _LimitMode.limited) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: TextField(
                            controller: minutesController,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: InputDecoration(
                              labelText: l10n.minutesLabel,
                              errorText: validationError,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [30, 60, 90, 120, 180].map((preset) {
                            return ActionChip(
                              label: Text(l10n.formatDurationMinutes(preset)),
                              onPressed: () {
                                setDialogState(() {
                                  minutesController.text = '$preset';
                                  validationError = null;
                                });
                              },
                            );
                          }).toList(),
                        ),
                      ],
                      RadioListTile<_LimitMode>(
                        value: _LimitMode.blocked,
                        title: Text(l10n.ruleModeBlocked),
                        contentPadding: EdgeInsets.zero,
                      ),
                      RadioListTile<_LimitMode>(
                        value: _LimitMode.unlimited,
                        title: Text(l10n.ruleModeUnlimited),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.cancel),
                ),
                FilledButton(
                  onPressed: () {
                    if (mode == _LimitMode.unlimited) {
                      Navigator.of(context).pop((true, null));
                      return;
                    }
                    if (mode == _LimitMode.blocked) {
                      Navigator.of(context).pop((true, 0));
                      return;
                    }
                    final parsed = int.tryParse(minutesController.text.trim());
                    if (parsed == null || parsed < 1 || parsed > 1440) {
                      setDialogState(
                        () => validationError = l10n.ruleMinutesInvalid,
                      );
                      return;
                    }
                    Navigator.of(context).pop((true, parsed));
                  },
                  child: Text(l10n.ok),
                ),
              ],
            );
          },
        );
      },
    );

    minutesController.dispose();
    if (result != null && result.$1 && mounted) {
      setState(() => onApply(result.$2));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.rulesTitle),
        actions: [
          if (!_loading && _errorText == null)
            TextButton(
              onPressed: _saving ? null : _saveRules,
              child: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.save),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _errorText != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.error_outline,
                          size: 42,
                          color: scheme.error,
                        ),
                        const SizedBox(height: 12),
                        Text(_errorText!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _loadRules,
                          icon: const Icon(Icons.refresh),
                          label: Text(l10n.retry),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: [
                    // Master switch
                    Card(
                      child: SwitchListTile(
                        value: _enabled,
                        onChanged: (v) => setState(() => _enabled = v),
                        title: Text(
                          l10n.masterSwitchTitle,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(l10n.masterSwitchSubtitle),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Quick presets for Weekdays & Weekend
                    Text(
                      l10n.quickPresetsTitle,
                      style: textTheme.titleSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _editLimit(
                              title: l10n.setWeekdays,
                              initialValue: _dailyLimits[0],
                              onApply: (value) {
                                for (var i = 0; i < 5; i++) {
                                  _dailyLimits[i] = value;
                                }
                              },
                            ),
                            icon: const Icon(Icons.work_outline, size: 18),
                            label: Text(
                              l10n.setWeekdays,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _editLimit(
                              title: l10n.setWeekend,
                              initialValue: _dailyLimits[5],
                              onApply: (value) {
                                _dailyLimits[5] = value;
                                _dailyLimits[6] = value;
                              },
                            ),
                            icon: const Icon(Icons.weekend_outlined, size: 18),
                            label: Text(
                              l10n.setWeekend,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Mon-Sun daily limits
                    Text(
                      l10n.dailyLimitsTitle,
                      style: textTheme.titleSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (var day = 0; day < 7; day++) ...[
                            if (day > 0) const Divider(height: 1),
                            ListTile(
                              title: Text(l10n.weekdayName(day)),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    l10n.formatLimitMinutes(_dailyLimits[day]),
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: _dailyLimits[day] == 0
                                          ? scheme.error
                                          : scheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(Icons.chevron_right),
                                ],
                              ),
                              onTap: () => _editLimit(
                                title: l10n.editDayTitle(day),
                                initialValue: _dailyLimits[day],
                                onApply: (value) => _dailyLimits[day] = value,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _saveRules,
                        icon: _saving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.check),
                        label: Text(l10n.save),
                      ),
                    ),
                  ],
                ),
    );
  }
}
