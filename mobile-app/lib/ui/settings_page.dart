import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../services/llm/llm_mode.dart';
import '../services/permissions.dart';
import '../services/privacy_policy.dart';
import '../services/xiaomi_setup.dart';
import '../state/auth_providers.dart';
import '../state/finance_providers.dart';
import '../state/providers.dart';
import 'app_update_flow.dart';
import 'backup_restore_page.dart';
import 'banks_page.dart';
import 'bulk_import_flow.dart';
import 'privacy/sms_access_flow.dart';
import 'security/change_pin_screen.dart';
import 'settings/blocked_templates_page.dart';
import 'settings/byok_section.dart';
import 'settings/expense_categories_page.dart';
import 'settings/llm_opt_out_tile.dart';
import 'widgets/finance/finance_badge.dart';
import 'xiaomi_setup_flow.dart';

/// Settings tab: bank management, background-delivery help, security, and
/// privacy. The privacy copy and the key input both follow the resolved
/// [LlmMode].
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  String? _version;

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(
        () => _version = 'Version ${info.version} (build ${info.buildNumber})',
      );
    } catch (_) {
      // Version is informational; ignore if unavailable.
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openPrivacyPolicy() async {
    final opened = await PrivacyPolicy.open();
    if (!mounted || opened) return;
    _toast('Could not open your browser');
  }

  Future<void> _requestBattery() async {
    final granted = await AppPermissions.requestBatteryExemption();
    if (!mounted) return;
    _toast(
      granted
          ? 'Battery optimization disabled for Pawlet'
          : 'Permission not granted',
    );
  }

  Future<void> _importInbox() async {
    if (!await ensureSmsAccess(context)) {
      if (!mounted) return;
      _toast('SMS permission is required to read your inbox');
      return;
    }
    if (!mounted) return;
    final last = ref.read(settingsRepositoryProvider).lastInboxScanAt;
    final choice = await confirmBulkImport(context, lastScanAt: last);
    if (choice == BulkImportChoice.cancel || !mounted) return;
    await runBulkImport(
      context,
      ref,
      since: choice == BulkImportChoice.newOnly ? last : null,
    );
  }

  Future<void> _setBiometric(bool value) async {
    final ok = await ref
        .read(authControllerProvider.notifier)
        .setBiometricEnabled(value);
    if (!mounted) return;
    if (!ok && value) _toast('Biometric verification failed');
  }

  Future<void> _setAutoCategorize(bool value) async {
    await ref.read(settingsRepositoryProvider).setAutoCategorizeEnabled(value);
    if (mounted) setState(() {});
  }

  static String _privacyCopy(LlmMode mode) {
    // The modes differ in where a message can go, so one paragraph would be
    // wrong for the others. Opted-out and no-LLM installs share one: in both,
    // no message leaves the phone.
    return switch (mode) {
      LlmMode.proxy =>
        "Messages the on-device model can't categorize may be sent to "
            "Pawlet's service, which never stores or logs them, and are marked "
            '"LLM". By design, Pawlet cannot identify users.',
      LlmMode.byok =>
        'Messages the on-device model cannot categorize are sent to OpenRouter '
            "with your own API key; Pawlet's service never sees them. The app "
            "tells Pawlet's server only which days it was opened or ran and its "
            'app version. By design, Pawlet cannot identify users.',
      LlmMode.optedOut || LlmMode.none =>
        'Your messages never leave your phone. The on-device model is the only '
            'classifier, and a message it cannot classify is marked failed in '
            'Messages, where you can retry it later. By design, Pawlet cannot '
            'identify users.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mode = ref.watch(llmModeProvider);
    final autoCategorize = ref
        .read(settingsRepositoryProvider)
        .autoCategorizeEnabled;
    final blockedCount = ref
        .watch(blockedTemplatesProvider)
        .asData
        ?.value
        .length;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.account_balance_outlined),
            title: const Text('Manage Banks & Cards'),
            subtitle: const Text('Add, edit or remove banks and credit cards'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const BanksPage())),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.sell_outlined),
            title: const Text('Expense Categories'),
            subtitle: const Text('Add, edit or remove categories and colors'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ExpenseCategoriesPage()),
            ),
          ),
          const Divider(height: 32),
          Text('Auto-categorize', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.auto_awesome_outlined),
            title: const Text('Auto-categorize expenses'),
            subtitle: Text(
              autoCategorize
                  ? "Fill in a category for new bank messages that look like "
                        "ones you've categorized"
                  : 'Off. New messages stay uncategorized.',
            ),
            value: autoCategorize,
            onChanged: _setAutoCategorize,
          ),
          Opacity(
            opacity: autoCategorize ? 1 : 0.45,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.block),
              title: Row(
                children: [
                  const Flexible(child: Text('Blocked templates')),
                  if (blockedCount != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '$blockedCount',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ],
              ),
              subtitle: const Text(
                "Messages you've stopped from being auto-categorized",
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const BlockedTemplatesPage()),
              ),
            ),
          ),
          const Divider(height: 32),
          Text('Data', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.backup_outlined),
            title: const Text('Backup & Restore'),
            subtitle: const Text(
              'Export or import all your data as a JSON file',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const BackupRestorePage()),
            ),
          ),
          const SizedBox(height: 4),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.inbox_outlined),
            title: const Text('Import existing messages'),
            subtitle: const Text(
              'Scan your SMS inbox and create records with the on-device model',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: _importInbox,
          ),
          const Divider(height: 32),
          Text('Background delivery', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const _XiaomiSetupTile(),
          Text(
            'Disable battery optimization so Pawlet can keep processing messages '
            'in the background.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _requestBattery,
            icon: const Icon(Icons.battery_saver),
            label: const Text('Disable battery optimization'),
          ),
          const Divider(height: 32),
          Text('Security', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.pin_outlined),
            title: const Text('Change PIN'),
            subtitle: const Text('Update your 4-digit app PIN'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const ChangePinScreen())),
          ),
          if (ref.watch(authControllerProvider).biometricAvailable)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Unlock with biometrics'),
              subtitle: const Text(
                'Use your fingerprint or face to unlock the app.',
              ),
              value: ref.watch(authControllerProvider).biometricEnabled,
              onChanged: _setBiometric,
            ),
          if (mode.showsByokSection) ...[
            const Divider(height: 32),
            const ByokSection(),
          ],
          const Divider(height: 32),
          Text('Privacy', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (mode.usesProxySession) ...[
            const LlmOptOutTile(),
            const SizedBox(height: 8),
          ],
          Text(
            _privacyCopy(mode),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
          const SizedBox(height: 4),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('Privacy policy'),
            subtitle: const Text('Opens in your browser'),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: _openPrivacyPolicy,
          ),
          const Divider(height: 32),
          // Play rejects update checks from installs it did not deliver.
          if (ref.watch(settingsRepositoryProvider).installedFromPlay)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.system_update_alt_rounded),
              title: const Text('Check for updates'),
              subtitle: const Text('Get the latest version from Google Play'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => runAppUpdateCheck(context, ref, manual: true),
            ),
          if (_version != null) ...[
            const SizedBox(height: 8),
            Center(
              child: Text(
                _version!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Xiaomi-only entry to the setup checklist. Renders nothing on other phones.
/// The badge counts settings known to be off; unknown ones never count.
class _XiaomiSetupTile extends ConsumerStatefulWidget {
  const _XiaomiSetupTile();

  @override
  ConsumerState<_XiaomiSetupTile> createState() => _XiaomiSetupTileState();
}

class _XiaomiSetupTileState extends ConsumerState<_XiaomiSetupTile>
    with WidgetsBindingObserver {
  /// Null on non-Xiaomi phones.
  late Future<XiaomiChecks?> _checks = _load();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Settings stays alive in the tab stack, so without this the badge would
  // keep whatever it read at launch, before the launch checklist ran and
  // before any trip to Xiaomi's settings.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) _reload();
  }

  void _reload() => setState(() {
    _checks = _load();
  });

  Future<XiaomiChecks?> _load() async {
    final setup = ref.read(xiaomiSetupProvider);
    if (!await setup.isXiaomi()) return null;
    return setup.checks();
  }

  Future<void> _open() async {
    await showXiaomiSetup(context, ref);
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<XiaomiChecks?>(
      future: _checks,
      builder: (context, snapshot) {
        final checks = snapshot.data;
        if (checks == null) return const SizedBox.shrink();
        final off = checks.offCount;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.shield_outlined),
            title: const Text('Xiaomi setup'),
            subtitle: const Text(
              'Notification SMS, Autostart and Battery saver',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (off > 0) ...[
                  FinanceBadge('$off off', color: theme.colorScheme.error),
                  const SizedBox(width: 4),
                ],
                const Icon(Icons.chevron_right),
              ],
            ),
            onTap: _open,
          ),
        );
      },
    );
  }
}
