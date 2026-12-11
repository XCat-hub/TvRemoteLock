import 'package:flutter/material.dart' hide LockState;

import '../l10n/app_localizations.dart';
import '../models/tv_models.dart';
import '../state/app_controller.dart';
import '../widgets/channel_badge.dart';
import 'account_page.dart';
import 'add_tv_page.dart';
import 'tv_status_page.dart';

/// TV list home page: displays added TVs, active channel badge, lock summary,
/// pull-to-refresh, and entry points to Add TV and Account.
/// See docs/implementation.md 6.5.
class TvListPage extends StatelessWidget {
  const TvListPage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);
    final devices = controller.devices;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appTitle),
        actions: [
          if (controller.refreshing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else
            IconButton(
              tooltip: l10n.refresh,
              icon: const Icon(Icons.refresh),
              onPressed: () => controller.refreshAllChannels(
                fetchStatuses: true,
                syncServerDevices: true,
              ),
            ),
          IconButton(
            tooltip: l10n.account,
            icon: Badge(
              isLabelVisible: controller.isSignedIn,
              backgroundColor: Theme.of(context).colorScheme.primary,
              smallSize: 8,
              child: const Icon(Icons.person_outline),
            ),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AccountPage()),
              );
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => controller.refreshAllChannels(
          fetchStatuses: true,
          syncServerDevices: true,
        ),
        child: !controller.initialized
            ? const Center(child: CircularProgressIndicator())
            : devices.isEmpty
                ? _EmptyTvList(l10n: l10n)
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                    itemCount: devices.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final device = devices[index];
                      return _TvDeviceCard(device: device);
                    },
                  ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const AddTvPage()),
          );
        },
        icon: const Icon(Icons.add),
        label: Text(l10n.addTv),
      ),
    );
  }
}

class _EmptyTvList extends StatelessWidget {
  const _EmptyTvList({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 64),
      children: [
        Center(
          child: Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.6),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.tv_rounded,
              size: 44,
              color: scheme.onPrimaryContainer,
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          l10n.tvListEmptyTitle,
          textAlign: TextAlign.center,
          style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        Text(
          l10n.tvListEmptySubtitle,
          textAlign: TextAlign.center,
          style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 28),
        FilledButton.icon(
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AddTvPage()),
            );
          },
          icon: const Icon(Icons.add),
          label: Text(l10n.addTv),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AccountPage()),
            );
          },
          icon: const Icon(Icons.person_outline),
          label: Text(l10n.account),
        ),
      ],
    );
  }
}

class _TvDeviceCard extends StatelessWidget {
  const _TvDeviceCard({required this.device});

  final TvDeviceEntry device;

  @override
  Widget build(BuildContext context) {
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final resolution = controller.channelFor(device.deviceId);
    final status = controller.cachedStatusFor(device.deviceId);
    final remoteOffline = controller.isRemoteOffline(device.deviceId);
    final protectionOff = status != null && !status.protection.accessibility;

    final Color avatarBg;
    final Color avatarFg;
    final IconData avatarIcon;
    if (protectionOff) {
      avatarBg = scheme.errorContainer;
      avatarFg = scheme.onErrorContainer;
      avatarIcon = Icons.warning_amber_rounded;
    } else if (status?.state == LockState.locked) {
      avatarBg = scheme.errorContainer;
      avatarFg = scheme.onErrorContainer;
      avatarIcon = Icons.tv_off_rounded;
    } else {
      avatarBg = scheme.primaryContainer;
      avatarFg = scheme.onPrimaryContainer;
      avatarIcon = Icons.tv_rounded;
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => TvStatusPage(deviceId: device.deviceId),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: avatarBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(avatarIcon, color: avatarFg),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            device.deviceName.isNotEmpty
                                ? device.deviceName
                                : device.deviceId,
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        ChannelBadge(
                          kind: resolution.kind,
                          remoteOffline: remoteOffline,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (status != null) LockStateBadge(status: status),
                        if (status != null && status.remainingSeconds != null)
                          Text(
                            '${l10n.remainingLabel}: ${l10n.formatDurationSeconds(status.remainingSeconds!)}',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          )
                        else if (status != null && status.limitMinutes == null)
                          Text(
                            '${l10n.usedLabel}: ${l10n.formatDurationSeconds(status.usedSeconds)}',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          )
                        else
                          Text(
                            l10n.tapToInspect,
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    if (protectionOff) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Icons.shield_outlined,
                            size: 15,
                            color: scheme.error,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              l10n.protectionWarningShort,
                              style: textTheme.labelSmall?.copyWith(
                                color: scheme.error,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
