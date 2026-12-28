import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/finance_repository.dart';
import 'package:pawlet/models/finance/bank.dart';
import 'package:pawlet/models/finance/category.dart';
import 'package:pawlet/services/app_update_service.dart';
import 'package:pawlet/services/llm/llm_mode.dart';
import 'package:pawlet/services/privacy_policy.dart';
import 'package:pawlet/services/xiaomi_setup.dart';
import 'package:pawlet/state/finance_providers.dart';
import 'package:pawlet/state/providers.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/settings/blocked_templates_page.dart';
import 'package:pawlet/ui/settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_category_blocks.dart';
import 'support/play_update_fakes.dart';
import 'support/xiaomi_fakes.dart';

Future<(Widget, ProviderContainer)> _app(
  List<Override> extra, {
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final instance = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(instance),
      bootstrapApiKeyProvider.overrideWithValue(''),
      categoryBlocksProvider.overrideWithValue(
        FakeCategoryBlocks([blockedTemplate('a'), blockedTemplate('b')]),
      ),
      ...extra,
    ],
  );
  addTearDown(container.dispose);
  final widget = UncontrolledProviderScope(
    container: container,
    child: MaterialApp(theme: AppTheme.theme, home: const SettingsPage()),
  );
  return (widget, container);
}

void main() {
  testWidgets('privacy copy and the key input follow the resolved mode', (
    tester,
  ) async {
    final (widget, _) = await _app(const []);
    await tester.pumpWidget(widget);
    await tester.pump();

    // Privacy sits near the bottom of the (lazy) ListView — scroll it in.
    await tester.dragUntilVisible(
      find.text('Privacy'),
      find.byType(ListView),
      const Offset(0, -200),
    );

    expect(
      find.textContaining('Your messages never leave your phone'),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'The on-device model is the only classifier, and a message it cannot '
        'classify is marked failed in Messages',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('By design, Pawlet cannot identify users.'),
      findsOneWidget,
    );

    // The BYOK section sits below Privacy, scroll it in.
    await tester.dragUntilVisible(
      find.text('Use LLM to improve accuracy'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    expect(find.text('Use LLM to improve accuracy'), findsOneWidget);
  });

  testWidgets('proxy mode shows Pawlet service copy and no key input', (
    tester,
  ) async {
    final (widget, _) = await _app([
      llmModeProvider.overrideWithValue(LlmMode.proxy),
    ]);
    await tester.pumpWidget(widget);
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Privacy'),
      find.byType(ListView),
      const Offset(0, -200),
    );

    // Scroll past the LLM switch to find the privacy copy.
    await tester.dragUntilVisible(
      find.textContaining("Pawlet's service"),
      find.byType(ListView),
      const Offset(0, -100),
    );

    expect(
      find.textContaining(
        "Messages the on-device model can't categorize may be sent to "
        "Pawlet's service",
      ),
      findsOneWidget,
    );
    expect(find.textContaining('never stores or logs them'), findsOneWidget);
    expect(
      find.textContaining('By design, Pawlet cannot identify users.'),
      findsOneWidget,
    );
    expect(find.text('Use LLM to improve accuracy'), findsNothing);
  });

  testWidgets('proxy mode shows the LLM switch on by default', (tester) async {
    final (widget, _) = await _app([
      llmModeProvider.overrideWithValue(LlmMode.proxy),
    ]);
    await tester.pumpWidget(widget);
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Use LLM for unknown messages'),
      find.byType(ListView),
      const Offset(0, -200),
    );

    expect(find.text('Use LLM for unknown messages'), findsOneWidget);
    final switchTile = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, 'Use LLM for unknown messages'),
    );
    expect(switchTile.value, true);
    // The privacy copy below explains where messages go; the switch has no
    // description of its own.
    expect(switchTile.subtitle, isNull);
  });

  testWidgets('byok and none modes hide the LLM switch', (tester) async {
    final (widgetByok, _) = await _app([
      llmModeProvider.overrideWithValue(LlmMode.byok),
    ]);
    await tester.pumpWidget(widgetByok);
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Privacy'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    expect(find.text('Use LLM for unknown messages'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));

    final (widgetNone, _) = await _app([
      llmModeProvider.overrideWithValue(LlmMode.none),
    ]);
    await tester.pumpWidget(widgetNone);
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Privacy'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    expect(find.text('Use LLM for unknown messages'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('turning the switch off asks first and Turn off confirms', (
    tester,
  ) async {
    final (widget, container) = await _app(
      [
        llmModeProvider.overrideWith((ref) {
          final enabled = ref.watch(llmEnabledProvider);
          // Simulate proxy → optedOut when llmEnabled flips.
          return enabled ? LlmMode.proxy : LlmMode.optedOut;
        }),
      ],
      prefs: {'llm_enabled': true},
    );
    await tester.pumpWidget(widget);
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Use LLM for unknown messages'),
      find.byType(ListView),
      const Offset(0, -200),
    );

    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();

    expect(find.text('Turn off LLM?'), findsOneWidget);
    expect(
      find.text(
        "Messages the on-device model can't classify will be marked failed "
        'instead of categorized. You may miss transactions, bills and '
        'balance updates, so your Finance totals can be incomplete. '
        'Not recommended.',
      ),
      findsOneWidget,
    );
    expect(find.text('Keep on'), findsOneWidget);
    expect(find.text('Turn off'), findsOneWidget);

    await tester.tap(find.text('Turn off'));
    await tester.pumpAndSettle();

    expect(container.read(llmEnabledProvider), false);
    await tester.dragUntilVisible(
      find.textContaining('Your messages never leave your phone'),
      find.byType(ListView),
      const Offset(0, -100),
    );
    expect(
      find.textContaining('Your messages never leave your phone'),
      findsOneWidget,
    );
  });

  testWidgets('Keep on leaves the LLM on', (tester) async {
    final (widget, container) = await _app([
      llmModeProvider.overrideWithValue(LlmMode.proxy),
    ]);
    await tester.pumpWidget(widget);
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Use LLM for unknown messages'),
      find.byType(ListView),
      const Offset(0, -200),
    );

    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Keep on'));
    await tester.pumpAndSettle();

    expect(container.read(llmEnabledProvider), true);
    final switchTile = tester.widget<SwitchListTile>(
      find.byType(SwitchListTile).first,
    );
    expect(switchTile.value, true);
  });

  testWidgets('dismissing the sheet keeps the LLM on', (tester) async {
    final (widget, container) = await _app([
      llmModeProvider.overrideWithValue(LlmMode.proxy),
    ]);
    await tester.pumpWidget(widget);
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Use LLM for unknown messages'),
      find.byType(ListView),
      const Offset(0, -200),
    );

    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();

    // Dismiss by tapping outside the modal (on the barrier).
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(container.read(llmEnabledProvider), true);
    final switchTile = tester.widget<SwitchListTile>(
      find.byType(SwitchListTile).first,
    );
    expect(switchTile.value, true);
  });

  testWidgets('turning it back on needs no confirmation', (tester) async {
    final (widget, container) = await _app(
      [llmModeProvider.overrideWithValue(LlmMode.optedOut)],
      prefs: {'llm_enabled': false},
    );
    await tester.pumpWidget(widget);
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Use LLM for unknown messages'),
      find.byType(ListView),
      const Offset(0, -200),
    );

    final switchTileBefore = tester.widget<SwitchListTile>(
      find.byType(SwitchListTile).first,
    );
    expect(switchTileBefore.value, false);

    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();

    // No sheet shown, just immediate flip.
    expect(find.text('Turn off LLM?'), findsNothing);
    expect(container.read(llmEnabledProvider), true);
    final switchTileAfter = tester.widget<SwitchListTile>(
      find.byType(SwitchListTile).first,
    );
    expect(switchTileAfter.value, true);
  });

  testWidgets('Manage Banks & Cards navigates to the Banks page', (
    tester,
  ) async {
    final (widget, _) = await _app([
      banksProvider.overrideWith(
        (ref) async => const CachedResult(data: <Bank>[]),
      ),
    ]);
    await tester.pumpWidget(widget);
    await tester.pump();

    await tester.tap(find.text('Manage Banks & Cards'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(AppBar, 'Banks & Cards'), findsOneWidget);
    expect(find.text('No banks yet'), findsOneWidget);
  });

  testWidgets(
    'shows Expense Categories after Manage Banks & Cards and opens the page',
    (tester) async {
      final (widget, _) = await _app([
        categoriesProvider.overrideWith((ref) async => const <Category>[]),
      ]);
      await tester.pumpWidget(widget);
      await tester.pump();

      expect(
        tester.getTopLeft(find.text('Expense Categories')).dy,
        greaterThan(tester.getTopLeft(find.text('Manage Banks & Cards')).dy),
      );
      expect(
        find.text('Add, edit or remove categories and colors'),
        findsOneWidget,
      );

      await tester.tap(find.text('Expense Categories'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(AppBar, 'Expense Categories'), findsOneWidget);
      expect(find.text('Add category'), findsOneWidget);
    },
  );

  testWidgets('Backup & Restore navigates to the backup page', (tester) async {
    final (widget, _) = await _app(const []);
    await tester.pumpWidget(widget);
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Backup & Restore'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.tap(find.text('Backup & Restore'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(AppBar, 'Backup & Restore'), findsOneWidget);
    expect(find.text('Save backup to device'), findsOneWidget);
    expect(find.text('Restore from file'), findsOneWidget);
  });

  testWidgets('Data section offers the inbox import', (tester) async {
    final (widget, _) = await _app(const []);
    await tester.pumpWidget(widget);
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Import existing messages'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    expect(find.text('Import existing messages'), findsOneWidget);
    expect(find.textContaining('Scan your SMS inbox'), findsOneWidget);
  });

  testWidgets('the privacy policy tile opens the hosted policy', (
    tester,
  ) async {
    Uri? launched;
    PrivacyPolicy.launcher = (uri) async {
      launched = uri;
      return true;
    };
    addTearDown(PrivacyPolicy.resetLauncher);

    final (widget, _) = await _app(const []);
    await tester.pumpWidget(widget);
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Privacy policy'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.tap(find.text('Privacy policy'));
    await tester.pumpAndSettle();

    expect(launched, Uri.parse(PrivacyPolicy.url));
  });

  testWidgets('a failed launch tells the user instead of failing silently', (
    tester,
  ) async {
    PrivacyPolicy.launcher = (_) async => false;
    addTearDown(PrivacyPolicy.resetLauncher);

    final (widget, _) = await _app(const []);
    await tester.pumpWidget(widget);
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Privacy policy'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.tap(find.text('Privacy policy'));
    await tester.pumpAndSettle();

    expect(find.text('Could not open your browser'), findsOneWidget);
  });

  testWidgets('Check for updates runs a manual check on Play installs', (
    tester,
  ) async {
    final api = FakePlayUpdateApi(); // Play says: up to date.
    final (widget, _) = await _app(
      [
        // Built from the container's own settings, so it sees the seeded
        // installed_from_play flag.
        appUpdateServiceProvider.overrideWith(
          (ref) => AppUpdateService(
            api: api,
            settings: ref.watch(settingsRepositoryProvider),
          ),
        ),
      ],
      prefs: {'installed_from_play': true},
    );
    await tester.pumpWidget(widget);
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Check for updates'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.tap(find.text('Check for updates'));
    await tester.pumpAndSettle();

    expect(api.checkCalls, 1);
    expect(find.text("You're on the latest version"), findsOneWidget);
  });

  testWidgets('Check for updates is hidden on sideloaded installs', (
    tester,
  ) async {
    final (widget, _) = await _app(const []);
    await tester.pumpWidget(widget);
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Privacy policy'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    expect(find.text('Check for updates'), findsNothing);
  });

  group('Xiaomi setup tile', () {
    Future<void> scrollToBattery(WidgetTester tester) =>
        tester.dragUntilVisible(
          find.text('Disable battery optimization'),
          find.byType(ListView),
          const Offset(0, -200),
        );

    testWidgets('Xiaomi phones get the setup tile with an off badge', (
      tester,
    ) async {
      final xiaomi = FakeXiaomiSetup(
        checks: const XiaomiChecks(
          notificationSms: XiaomiItemState.off,
          autostart: XiaomiItemState.off,
        ),
      );
      final (widget, _) = await _app([
        xiaomiSetupProvider.overrideWithValue(xiaomi),
      ]);
      await tester.pumpWidget(widget);
      await tester.pumpAndSettle();
      await scrollToBattery(tester);

      expect(find.text('Xiaomi setup'), findsOneWidget);
      expect(
        find.text('Notification SMS, Autostart and Battery saver'),
        findsOneWidget,
      );
      expect(find.text('2 off'), findsOneWidget);
    });

    testWidgets('the badge refreshes when the app resumes', (tester) async {
      final xiaomi = FakeXiaomiSetup(
        checks: const XiaomiChecks(
          notificationSms: XiaomiItemState.off,
          autostart: XiaomiItemState.off,
        ),
      );
      final (widget, _) = await _app([
        xiaomiSetupProvider.overrideWithValue(xiaomi),
      ]);
      await tester.pumpWidget(widget);
      await tester.pumpAndSettle();
      await scrollToBattery(tester);
      expect(find.text('2 off'), findsOneWidget);

      // Fixed in Xiaomi's settings (e.g. from the launch checklist).
      xiaomi.current = const XiaomiChecks(
        notificationSms: XiaomiItemState.on,
        autostart: XiaomiItemState.off,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      // Other sections can re-lay out on resume; bring the tile back into view.
      await tester.dragUntilVisible(
        find.text('Xiaomi setup'),
        find.byType(ListView),
        const Offset(0, 100),
      );
      expect(find.text('1 off'), findsOneWidget);
    });

    testWidgets('no badge when nothing checkable is off', (tester) async {
      final (widget, _) = await _app([
        xiaomiSetupProvider.overrideWithValue(FakeXiaomiSetup()),
      ]);
      await tester.pumpWidget(widget);
      await tester.pumpAndSettle();
      await scrollToBattery(tester);

      expect(find.text('Xiaomi setup'), findsOneWidget);
      expect(find.textContaining(' off'), findsNothing);
    });

    testWidgets('no Xiaomi tile on other phones', (tester) async {
      final (widget, _) = await _app([
        xiaomiSetupProvider.overrideWithValue(FakeXiaomiSetup(xiaomi: false)),
      ]);
      await tester.pumpWidget(widget);
      await tester.pumpAndSettle();
      await scrollToBattery(tester);

      expect(find.text('Xiaomi setup'), findsNothing);
    });
  });

  testWidgets('shows the Auto-categorize section after Expense Categories', (
    tester,
  ) async {
    final (widget, _) = await _app(const []);
    await tester.pumpWidget(widget);
    await tester.pump();

    double y(String t) => tester.getTopLeft(find.text(t)).dy;
    expect(y('Expense Categories'), lessThan(y('Auto-categorize')));
    expect(y('Auto-categorize'), lessThan(y('Auto-categorize expenses')));
    expect(y('Auto-categorize expenses'), lessThan(y('Blocked templates')));
    expect(y('Blocked templates'), lessThan(y('Data')));
  });

  testWidgets('the switch toggles autoCategorizeEnabled and its subtitle', (
    tester,
  ) async {
    final (widget, container) = await _app(const []);
    await tester.pumpWidget(widget);
    await tester.pump();

    const on =
        "Fill in a category for new bank messages that look like ones you've "
        'categorized';
    const off = 'Off. New messages stay uncategorized.';
    expect(find.text(on), findsOneWidget);

    await tester.tap(find.text('Auto-categorize expenses'));
    await tester.pump();
    expect(
      container.read(settingsRepositoryProvider).autoCategorizeEnabled,
      isFalse,
    );
    expect(find.text(off), findsOneWidget);
    expect(find.text(on), findsNothing);

    await tester.tap(find.text('Auto-categorize expenses'));
    await tester.pump();
    expect(
      container.read(settingsRepositoryProvider).autoCategorizeEnabled,
      isTrue,
    );
    expect(find.text(on), findsOneWidget);
  });

  testWidgets('Blocked templates shows the count and opens the page', (
    tester,
  ) async {
    final (widget, _) = await _app(const []);
    await tester.pumpWidget(widget);
    await tester.pump();

    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.text('Blocked templates'));
    await tester.pumpAndSettle();
    expect(find.byType(BlockedTemplatesPage), findsOneWidget);
  });

  testWidgets('Blocked templates is dimmed but still opens while the switch '
      'is off', (tester) async {
    final (widget, _) = await _app(
      const [],
      prefs: {'auto_categorize_enabled': false},
    );
    await tester.pumpWidget(widget);
    await tester.pump();

    final opacity = tester.widget<Opacity>(
      find.ancestor(
        of: find.text('Blocked templates'),
        matching: find.byType(Opacity),
      ),
    );
    expect(opacity.opacity, lessThan(1));
    await tester.tap(find.text('Blocked templates'));
    await tester.pumpAndSettle();
    expect(find.byType(BlockedTemplatesPage), findsOneWidget);
  });

  testWidgets('Undo still works after leaving the blocked templates page', (
    tester,
  ) async {
    final (widget, _) = await _app(const []);
    await tester.pumpWidget(widget);
    await tester.pump();

    await tester.tap(find.text('Blocked templates'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unblock').first);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('2'), findsOneWidget);
  });
}
