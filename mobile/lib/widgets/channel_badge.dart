import 'package:flutter/material.dart' hide LockState;

import '../l10n/app_localizations.dart';
import '../models/tv_models.dart';

/// Compact pill indicator displaying the current channel (LAN / Remote / Offline / Unreachable).
class ChannelBadge extends StatelessWidget {
  const ChannelBadge({
    super.key,
    required this.kind,
    this.remoteOffline = false,
  });

  final TvChannelKind kind;
  final bool remoteOffline;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;

    final (IconData icon, Color bg, Color fg, String label) = switch (kind) {
      TvChannelKind.lan => (
          Icons.wifi,
          scheme.primaryContainer,
          scheme.onPrimaryContainer,
          l10n.channelLan,
        ),
      TvChannelKind.remote when remoteOffline => (
          Icons.cloud_off,
          scheme.surfaceContainerHighest,
          scheme.onSurfaceVariant,
          l10n.channelOffline,
        ),
      TvChannelKind.remote => (
          Icons.cloud_done_outlined,
          scheme.tertiaryContainer,
          scheme.onTertiaryContainer,
          l10n.channelRemote,
        ),
      TvChannelKind.unreachable => (
          Icons.link_off,
          scheme.errorContainer,
          scheme.onErrorContainer,
          l10n.channelUnreachable,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
    );
  }
}

/// Compact pill showing the TV's current lock state.
class LockStateBadge extends StatelessWidget {
  const LockStateBadge({
    super.key,
    required this.status,
  });

  final TvStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;

    final (IconData icon, Color bg, Color fg, String label) = !status.enabled
        ? (
            Icons.pause_circle_outline,
            scheme.surfaceContainerHighest,
            scheme.onSurfaceVariant,
            l10n.statusMasterOff,
          )
        : switch (status.state) {
            LockState.locked => (
                Icons.lock,
                scheme.errorContainer,
                scheme.onErrorContainer,
                status.lockReason == LockReason.manual
                    ? l10n.statusLockedManual
                    : l10n.statusLockedQuota,
              ),
            LockState.warning => (
                Icons.timer_outlined,
                scheme.secondaryContainer,
                scheme.onSecondaryContainer,
                l10n.statusWarning,
              ),
            LockState.unlocked => (
                Icons.lock_open_outlined,
                scheme.primaryContainer,
                scheme.onPrimaryContainer,
                l10n.statusUnlocked,
              ),
          };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
    );
  }
}
