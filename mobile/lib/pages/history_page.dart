import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/tv_models.dart';
import '../state/app_controller.dart';

/// 30-day usage history page with summary stats, bar chart visualization,
/// and per-day breakdown of used time, daily limit, and bonus time.
/// See docs/implementation.md 6.5.
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.deviceId});

  final String deviceId;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  bool _loading = true;
  List<HistoryEntry> _entries = const [];
  String? _errorText;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      unawaited(_loadHistory());
    }
  }

  Future<void> _loadHistory() async {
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
      final entries = await api.getHistory(days: 30);
      if (!mounted) return;
      setState(() {
        _entries = entries;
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final maxUsedSeconds = _entries.fold<int>(
      1,
      (prev, e) => math.max(prev, e.usedSeconds),
    );
    final avgUsedSeconds = _entries.isEmpty
        ? 0
        : (_entries.fold<int>(0, (sum, e) => sum + e.usedSeconds) ~/
            _entries.length);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.historyTitle)),
      body: RefreshIndicator(
        onRefresh: _loadHistory,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _errorText != null
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(24),
                    children: [
                      const SizedBox(height: 60),
                      Icon(Icons.error_outline, size: 42, color: scheme.error),
                      const SizedBox(height: 12),
                      Text(_errorText!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      Center(
                        child: FilledButton.icon(
                          onPressed: _loadHistory,
                          icon: const Icon(Icons.refresh),
                          label: Text(l10n.retry),
                        ),
                      ),
                    ],
                  )
                : _entries.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(32),
                        children: [
                          const SizedBox(height: 60),
                          Icon(
                            Icons.bar_chart_outlined,
                            size: 56,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            l10n.historyEmpty,
                            textAlign: TextAlign.center,
                            style: textTheme.bodyLarge?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      )
                    : ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                        children: [
                          // Summary cards
                          Row(
                            children: [
                              Expanded(
                                child: Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          l10n.historySummaryDays,
                                          style: textTheme.labelMedium
                                              ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${_entries.length}',
                                          style: textTheme.headlineSmall
                                              ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          l10n.historySummaryAvg,
                                          style: textTheme.labelMedium
                                              ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          l10n.formatDurationSeconds(
                                            avgUsedSeconds,
                                          ),
                                          style: textTheme.headlineSmall
                                              ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),

                          // Bar chart card (last 14 days chronological)
                          _UsageBarChartCard(
                            entries: _entries.take(14).toList().reversed.toList(),
                            maxUsedSeconds: maxUsedSeconds,
                          ),
                          const SizedBox(height: 12),

                          // Detailed daily list
                          Card(
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                for (var i = 0; i < _entries.length; i++) ...[
                                  if (i > 0) const Divider(height: 1),
                                  _HistoryRow(
                                    entry: _entries[i],
                                    maxUsedSeconds: maxUsedSeconds,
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

class _UsageBarChartCard extends StatelessWidget {
  const _UsageBarChartCard({
    required this.entries,
    required this.maxUsedSeconds,
  });

  final List<HistoryEntry> entries;
  final int maxUsedSeconds;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.historyChartTitle,
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 120,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: entries.map((entry) {
                  final ratio =
                      (entry.usedSeconds / maxUsedSeconds).clamp(0.04, 1.0);
                  final shortLabel = entry.date.length >= 10
                      ? entry.date.substring(8, 10)
                      : entry.date;
                  final exceeded = entry.limitMinutes != null &&
                      entry.usedSeconds >
                          (entry.limitMinutes! * 60) + entry.bonusSeconds;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: FractionallySizedBox(
                                heightFactor: ratio,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: exceeded
                                        ? scheme.error
                                        : scheme.primary,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            shortLabel,
                            style: textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.entry,
    required this.maxUsedSeconds,
  });

  final HistoryEntry entry;
  final int maxUsedSeconds;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final double barFactor = entry.limitMinutes != null &&
            (entry.limitMinutes! * 60 + entry.bonusSeconds) > 0
        ? (entry.usedSeconds / (entry.limitMinutes! * 60 + entry.bonusSeconds))
            .clamp(0.0, 1.0)
        : (entry.usedSeconds / maxUsedSeconds).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                entry.date,
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                l10n.formatDurationSeconds(entry.usedSeconds),
                style: textTheme.titleSmall?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: barFactor,
              minHeight: 6,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                '${l10n.limitLabel}: ${l10n.formatLimitMinutes(entry.limitMinutes)}',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (entry.bonusSeconds > 0) ...[
                const SizedBox(width: 12),
                Text(
                  '${l10n.bonusLabel}: +${l10n.formatDurationSeconds(entry.bonusSeconds)}',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.tertiary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
