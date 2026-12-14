import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/battery_prompt_policy.dart';
import '../services/permissions.dart';
import '../services/xiaomi_setup.dart';
import '../services/xiaomi_setup_policy.dart';
import '../state/auth_providers.dart';
import '../state/providers.dart';
import '../theme/catppuccin_theme.dart';
import 'widgets/sheet_parts.dart';

/// Per-app guard so a second resume (one fires when a Xiaomi settings screen
/// closes) or the Settings tile can't stack another checklist.
final _guardProvider = Provider<_Guard>((_) => _Guard());

class _Guard {
  bool busy = false;
}

/// Shows the Xiaomi checklist when it is due (see [XiaomiSetupPolicy]).
///
/// Resolves true when the sheet went up, and also when a checklist was already
/// in progress: either way the caller must not put another sheet on top.
///
/// [canPrompt] has the same meaning as for the battery prompt. It is read
/// before the checks and again right before showing. The pause is written
/// before the sheet shows, so a swipe-away counts as "Remind me later".
Future<bool> runXiaomiSetupCheck(
  BuildContext context,
  WidgetRef ref, {
  required bool Function() canPrompt,
  Future<bool> Function()? hasSms,
  int Function()? clock,
}) async {
  final guard = ref.read(_guardProvider);
  if (guard.busy) return true;
  if (!canPrompt()) return false;

  // Read providers before the first await.
  final xiaomi = ref.read(xiaomiSetupProvider);
  final store = ref.read(xiaomiSetupStoreProvider);
  final health = ref.read(deliveryHealthStoreProvider);
  final power = ref.read(powerStatusProvider);
  final detector = ref.read(missedSmsDetectorProvider);
  final now = clock ?? () => DateTime.now().millisecondsSinceEpoch;

  guard.busy = true;
  try {
    if (!await xiaomi.isXiaomi()) return false;
    // Fresh misses, so the missed-SMS rule isn't deciding on a stale scan.
    await detector.scanIfDue();
    final checks = await xiaomi.checks();
    final reason = XiaomiSetupPolicy.decide(
      isXiaomi: true,
      hasSms: await (hasSms ?? AppPermissions.hasSms)(),
      checks: checks,
      confirmedAt: store.confirmedAt,
      snoozedUntil: store.snoozedUntil,
      batteryExempt: await power.isBatteryExempt(),
      missedAt: health.missedAt,
      now: now(),
    );
    if (reason == XiaomiPromptReason.none) return false;
    if (!context.mounted || !canPrompt()) return false;

    await store.setSnoozedUntil(
      now() + BatteryPromptPolicy.snooze.inMilliseconds,
    );
    if (!context.mounted || !canPrompt()) return false;
    final done = await _showSheet(
      context,
      checks,
      missed: reason == XiaomiPromptReason.missedSms,
    );
    if (done) await store.setConfirmedAt(now());
    return true;
  } finally {
    guard.busy = false;
  }
}

/// The Settings entry: shows the checklist now, whatever the pause, with the
/// normal copy. Done still counts as confirmation.
Future<void> showXiaomiSetup(
  BuildContext context,
  WidgetRef ref, {
  int Function()? clock,
}) async {
  final guard = ref.read(_guardProvider);
  if (guard.busy) return;
  final xiaomi = ref.read(xiaomiSetupProvider);
  final store = ref.read(xiaomiSetupStoreProvider);
  final now = clock ?? () => DateTime.now().millisecondsSinceEpoch;

  guard.busy = true;
  try {
    final checks = await xiaomi.checks();
    if (!context.mounted) return;
    if (await _showSheet(context, checks, missed: false)) {
      await store.setConfirmedAt(now());
    }
  } finally {
    guard.busy = false;
  }
}

/// Resolves true when the user tapped Done.
Future<bool> _showSheet(
  BuildContext context,
  XiaomiChecks checks, {
  required bool missed,
}) async {
  final done = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _XiaomiSetupSheet(initial: checks, missed: missed),
  );
  return done ?? false;
}

class _XiaomiSetupSheet extends ConsumerStatefulWidget {
  const _XiaomiSetupSheet({required this.initial, required this.missed});

  final XiaomiChecks initial;

  /// Shown because bank SMS were missed after Done: swaps the title and lead.
  final bool missed;

  @override
  ConsumerState<_XiaomiSetupSheet> createState() => _XiaomiSetupSheetState();
}

class _XiaomiSetupSheetState extends ConsumerState<_XiaomiSetupSheet>
    with WidgetsBindingObserver {
  late XiaomiChecks _checks = widget.initial;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // The listener in build only sees changes, so a lock that landed between
    // the push and this first build would leave the sheet over the lock
    // overlay. Checked after the frame because a route can't pop mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(authControllerProvider).status != AuthStatus.unlocked) {
        _close();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from a Xiaomi settings screen: show what the user just changed.
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final checks = await ref.read(xiaomiSetupProvider).checks();
    if (mounted) setState(() => _checks = checks);
  }

  void _close([bool done = false]) {
    if (ModalRoute.of(context)?.isCurrent ?? false) {
      Navigator.of(context).pop(done);
    }
  }

  @override
  Widget build(BuildContext context) {
    // The lock overlay lives inside the home route, under this sheet, so a
    // re-lock (screen off during an Open round trip) must take the sheet down.
    // A lock that landed before the first build is caught in initState.
    ref.listen(authControllerProvider, (_, next) {
      if (next.status != AuthStatus.unlocked) _close();
    });
    final setup = ref.read(xiaomiSetupProvider);
    return SheetBody(
      children: [
        const SheetIcon(Icons.shield_outlined),
        const SizedBox(height: 16),
        SheetTitle(
          widget.missed
              ? 'Pawlet missed some bank SMS'
              : 'Finish setup on your Xiaomi phone',
        ),
        const SizedBox(height: 8),
        SheetLead(
          widget.missed
              ? 'HyperOS is likely still pausing Pawlet in the background. '
                    'Check that Battery saver is set to No restrictions.'
              : 'HyperOS can stop Pawlet from seeing bank SMS even when SMS '
                    'permission is on. Allow these so new messages are '
                    'recorded as they arrive.',
        ),
        const SizedBox(height: 20),
        _Row(
          name: 'Notification SMS',
          onLabel: 'Allowed',
          state: _checks.notificationSms,
          why: 'Lets Pawlet read bank and service messages.',
          path: 'Other permissions → Notification SMS → Allow',
          onOpen: () => setup.open(XiaomiRow.notificationSms),
        ),
        const SizedBox(height: 10),
        _Row(
          name: 'Autostart',
          onLabel: 'On',
          state: _checks.autostart,
          why: "Lets Pawlet wake up when an SMS arrives while it's closed.",
          path: 'Turn on Autostart',
          onOpen: () => setup.open(XiaomiRow.autostart),
        ),
        const SizedBox(height: 10),
        _Row(
          name: 'Battery saver',
          onLabel: 'On',
          // Apps can't read this setting.
          state: XiaomiItemState.unknown,
          why: 'Keeps HyperOS from pausing Pawlet in the background.',
          path: 'Battery saver → No restrictions',
          onOpen: () => setup.open(XiaomiRow.batterySaver),
        ),
        const SizedBox(height: 20),
        SheetActions(
          primary: 'Done',
          onPrimary: () => _close(true),
          secondary: 'Remind me later',
          onSecondary: _close,
        ),
      ],
    );
  }
}

/// One checklist row. A row that is on collapses to its name and status.
class _Row extends StatelessWidget {
  const _Row({
    required this.name,
    required this.onLabel,
    required this.state,
    required this.why,
    required this.path,
    required this.onOpen,
  });

  final String name;

  /// The chip text when [state] is on ("Allowed" or "On").
  final String onLabel;
  final XiaomiItemState state;
  final String why;
  final String path;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (icon, color, label) = switch (state) {
      XiaomiItemState.on => (Icons.check_circle, AppTheme.income, onLabel),
      XiaomiItemState.off => (Icons.error, scheme.error, 'Off'),
      XiaomiItemState.unknown => (Icons.help, scheme.outline, "Can't check"),
    };
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.outline,
      height: 1.4,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(color: color),
                ),
              ),
            ],
          ),
          if (state != XiaomiItemState.on)
            Padding(
              padding: const EdgeInsets.only(left: 30, top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(why, style: muted),
                  const SizedBox(height: 4),
                  Text(path, style: muted),
                  const SizedBox(height: 8),
                  OutlinedButton(onPressed: onOpen, child: const Text('Open')),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
