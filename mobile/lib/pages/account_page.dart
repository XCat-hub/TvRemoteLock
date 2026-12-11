import 'dart:async';

import 'package:flutter/material.dart';

import '../channel/http_helper.dart';
import '../l10n/app_localizations.dart';
import '../models/tv_models.dart';
import '../state/app_controller.dart';

enum _AuthMode { signIn, register }

/// Parent account & subscription status page.
///
/// IMPORTANT (docs/implementation.md 6.1):
/// Contains NO payment code and displays NO prices.
/// Clicking "Subscribe" or "Manage Subscription" calls `POST /api/account/web-ticket`
/// and opens the returned URL in the system browser.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  late final TextEditingController _serverUrlController;

  _AuthMode _mode = _AuthMode.signIn;
  bool _obscurePassword = true;
  bool _submittingAuth = false;
  bool _openingBrowser = false;
  bool _refreshingProfile = false;
  bool _deleting = false;
  String? _authError;
  String? _serverUrlError;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _serverUrlController = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final controller = AppControllerScope.of(context);
      _serverUrlController.text = controller.serverBaseUrl;
      if (controller.isSignedIn && controller.account == null) {
        unawaited(_refreshProfile());
      }
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _serverUrlController.dispose();
    super.dispose();
  }

  Future<void> _submitAuth() async {
    if (_submittingAuth) return;
    final l10n = AppLocalizations.of(context);
    final controller = AppControllerScope.of(context);

    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirmPassword = _confirmPasswordController.text;

    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _authError = l10n.emailInvalid);
      return;
    }
    if (password.length < 8) {
      setState(() => _authError = l10n.passwordTooShort);
      return;
    }
    if (_mode == _AuthMode.register && password != confirmPassword) {
      setState(() => _authError = l10n.passwordMismatch);
      return;
    }

    setState(() {
      _submittingAuth = true;
      _authError = null;
    });

    try {
      if (_mode == _AuthMode.signIn) {
        await controller.login(email, password);
      } else {
        await controller.register(email, password);
      }
      if (!mounted) return;
      _passwordController.clear();
      _confirmPasswordController.clear();
    } catch (e) {
      if (!mounted) return;
      setState(() => _authError = l10n.errorMessage(e));
    } finally {
      if (mounted) {
        setState(() => _submittingAuth = false);
      }
    }
  }

  Future<void> _refreshProfile() async {
    if (_refreshingProfile) return;
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);
    setState(() => _refreshingProfile = true);
    try {
      await controller.refreshAccountAndServerDevices(silent: false);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.errorMessage(e))),
      );
    } finally {
      if (mounted) {
        setState(() => _refreshingProfile = false);
      }
    }
  }

  Future<void> _openSubscribeBrowser() async {
    if (_openingBrowser) return;
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);
    setState(() => _openingBrowser = true);
    try {
      await controller.openSubscribePage();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.errorMessage(e))),
      );
    } finally {
      if (mounted) {
        setState(() => _openingBrowser = false);
      }
    }
  }

  Future<void> _confirmSignOut() async {
    final l10n = AppLocalizations.of(context);
    final controller = AppControllerScope.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.signOut),
        content: Text(l10n.signOutConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.signOut),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await controller.logout();
  }

  Future<void> _confirmDeleteAccount() async {
    if (_deleting) return;
    final l10n = AppLocalizations.of(context);
    final controller = AppControllerScope.of(context);
    final scheme = Theme.of(context).colorScheme;

    // First confirmation
    final firstOk = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteAccountConfirmTitle),
        content: Text(l10n.deleteAccountConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (firstOk != true || !mounted) return;

    // Second confirmation
    final secondOk = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteAccountConfirmTitle),
        content: Text(l10n.deleteAccountSecondConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.confirm),
          ),
        ],
      ),
    );
    if (secondOk != true || !mounted) return;

    setState(() => _deleting = true);
    try {
      await controller.deleteAccount();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.deleteAccountSuccess)),
      );
    } on TvApiException catch (e) {
      if (!mounted) return;
      if (e.errorCode == 'active_subscription') {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(l10n.deleteAccount),
            content: Text(l10n.activeSubscriptionDeleteHint),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.close),
              ),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  unawaited(_openSubscribeBrowser());
                },
                icon: const Icon(Icons.open_in_browser),
                label: Text(l10n.manageSubscription),
              ),
            ],
          ),
        );
      } else {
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
        setState(() => _deleting = false);
      }
    }
  }

  Future<void> _saveServerUrl() async {
    final l10n = AppLocalizations.of(context);
    final controller = AppControllerScope.of(context);
    final raw = _serverUrlController.text.trim();
    try {
      parseAndValidateServerBaseUri(raw);
    } catch (_) {
      setState(() => _serverUrlError = l10n.serverUrlInvalid);
      return;
    }

    setState(() => _serverUrlError = null);
    await controller.setServerBaseUrl(raw);
    if (!mounted) return;
    _serverUrlController.text = controller.serverBaseUrl;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.serverUrlSaved)),
    );
  }

  Future<void> _resetServerUrl() async {
    final l10n = AppLocalizations.of(context);
    final controller = AppControllerScope.of(context);
    await controller.resetServerBaseUrl();
    if (!mounted) return;
    setState(() {
      _serverUrlError = null;
      _serverUrlController.text = controller.serverBaseUrl;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.serverUrlSaved)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppControllerScope.of(context);
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.accountTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!controller.isSignedIn)
            _buildAuthForm(context, l10n)
          else
            _buildSignedInSection(context, controller, l10n),
          const SizedBox(height: 16),
          _buildLanguageCard(context, controller, l10n),
          const SizedBox(height: 16),
          _buildAdvancedSettingsCard(context, controller, l10n),
        ],
      ),
    );
  }

  Widget _buildAuthForm(BuildContext context, AppLocalizations l10n) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<_AuthMode>(
              segments: [
                ButtonSegment(
                  value: _AuthMode.signIn,
                  label: Text(l10n.signIn),
                  icon: const Icon(Icons.login),
                ),
                ButtonSegment(
                  value: _AuthMode.register,
                  label: Text(l10n.register),
                  icon: const Icon(Icons.person_add_outlined),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (selection) {
                setState(() {
                  _mode = selection.first;
                  _authError = null;
                });
              },
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: l10n.emailLabel,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              textInputAction: _mode == _AuthMode.register
                  ? TextInputAction.next
                  : TextInputAction.done,
              onSubmitted:
                  _mode == _AuthMode.signIn ? (_) => _submitAuth() : null,
              decoration: InputDecoration(
                labelText: l10n.passwordLabel,
                helperText:
                    _mode == _AuthMode.register ? l10n.passwordTooShort : null,
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                  icon: Icon(
                    _obscurePassword ? Icons.visibility : Icons.visibility_off,
                  ),
                ),
              ),
            ),
            if (_mode == _AuthMode.register) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _confirmPasswordController,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submitAuth(),
                decoration: InputDecoration(
                  labelText: l10n.confirmPasswordLabel,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
            if (_authError != null) ...[
              const SizedBox(height: 10),
              Text(
                _authError!,
                style: textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _submittingAuth ? null : _submitAuth,
              child: _submittingAuth
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      _mode == _AuthMode.signIn ? l10n.signIn : l10n.register,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSignedInSection(
    BuildContext context,
    AppController controller,
    AppLocalizations l10n,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final profile = controller.account;
    final isActive = profile?.subscriptionActive ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Email profile card
        Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: scheme.primaryContainer,
              child: Icon(Icons.person, color: scheme.onPrimaryContainer),
            ),
            title: Text(l10n.accountSignedInAs),
            subtitle: Text(
              profile?.email ?? l10n.loading,
              style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            trailing: IconButton(
              tooltip: l10n.refresh,
              onPressed: _refreshingProfile ? null : _refreshProfile,
              icon: _refreshingProfile
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh),
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Subscription status card (NO prices, NO payment code!)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.workspace_premium_outlined,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        l10n.subscriptionTitle,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isActive
                            ? scheme.primaryContainer
                            : scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        isActive
                            ? l10n.subscriptionActive
                            : l10n.subscriptionInactive,
                        style: textTheme.labelSmall?.copyWith(
                          color: isActive
                              ? scheme.onPrimaryContainer
                              : scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                if (controller.pollingSubscription) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        l10n.checkingSubscription,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.primary,
                        ),
                      ),
                    ],
                  ),
                ],
                if (profile?.currentPeriodEnd != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    '${l10n.subscriptionPeriodEnd}: ${l10n.formatDate(profile!.currentPeriodEnd!)}',
                    style: textTheme.bodyMedium,
                  ),
                ],
                if (profile?.cancelScheduled == true) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 16,
                        color: scheme.tertiary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          l10n.subscriptionCancelScheduled,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.tertiary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  l10n.subscriptionBrowserNote,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _openingBrowser ? null : _openSubscribeBrowser,
                    icon: _openingBrowser
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.open_in_browser),
                    label: Text(
                      isActive ? l10n.manageSubscription : l10n.subscribe,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Sign out & Delete account
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.logout),
                title: Text(l10n.signOut),
                onTap: _confirmSignOut,
              ),
              const Divider(height: 1),
              ListTile(
                leading: Icon(Icons.delete_forever_outlined, color: scheme.error),
                title: Text(
                  l10n.deleteAccount,
                  style: TextStyle(color: scheme.error),
                ),
                enabled: !_deleting,
                onTap: _confirmDeleteAccount,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLanguageCard(
    BuildContext context,
    AppController controller,
    AppLocalizations l10n,
  ) {
    final currentCode = controller.store.localeCode ?? '';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.language,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Text(
                  l10n.language,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: '', label: Text(l10n.languageSystem)),
                ButtonSegment(value: 'en', label: Text(l10n.languageEnglish)),
                ButtonSegment(value: 'zh', label: Text(l10n.languageChinese)),
              ],
              selected: {currentCode},
              onSelectionChanged: (selection) {
                final chosen = selection.first;
                unawaited(
                  controller.setLocaleCode(chosen.isEmpty ? null : chosen),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdvancedSettingsCard(
    BuildContext context,
    AppController controller,
    AppLocalizations l10n,
  ) {
    final editable = !controller.isSignedIn;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: const Icon(Icons.dns_outlined),
        title: Text(l10n.advancedSettings),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          TextField(
            controller: _serverUrlController,
            enabled: editable,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: l10n.serverUrlLabel,
              hintText: l10n.serverUrlHint,
              errorText: _serverUrlError,
              helperText: editable ? null : l10n.serverUrlSignOutNote,
              border: const OutlineInputBorder(),
            ),
          ),
          if (editable) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _resetServerUrl,
                    child: Text(l10n.serverUrlReset),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: _saveServerUrl,
                    child: Text(l10n.save),
                  ),
                ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                controller.serverBaseUrl,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
