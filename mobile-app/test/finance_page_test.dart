import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/models/finance/bank.dart';
import 'package:pawlet/state/auth_providers.dart';
import 'package:pawlet/state/finance_providers.dart';
import 'package:pawlet/state/providers.dart';
import 'package:pawlet/utils/date_range.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/finance_page.dart';
import 'package:pawlet/ui/widgets/finance/summary_graph_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/finance_overrides.dart';
import 'support/pairing_fakes.dart';

Bank _deposit(String name, String balance) => Bank(
  id: name.hashCode,
  name: name,
  accountType: 'deposit',
  lastBalance: balance,
  lastBalanceAt: DateTime(2026, 1, 1),
  createdAt: DateTime(2026, 1, 1),
);

Future<void> _pump(
  WidgetTester tester,
  List<Bank> banks, {
  bool hidden = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...financeOverrides(banks: banks, hidden: hidden),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: MaterialApp(theme: AppTheme.theme, home: const FinancePage()),
    ),
  );
  // Resolve the (canned) futures then let finite chart animations run. Avoid
  // pumpAndSettle: the loading skeletons animate indefinitely.
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('empty database shows the Pawlet header and Add Bank CTA', (
    tester,
  ) async {
    await _pump(tester, const []);
    expect(find.widgetWithText(AppBar, 'Pawlet'), findsOneWidget);
    expect(find.text('Add a bank to get started'), findsOneWidget);
  });

  testWidgets('renders the total balance from a deposit bank', (tester) async {
    await _pump(tester, [_deposit('Checking', '2000.00')]);
    expect(find.text('Total Balance'), findsOneWidget);
    expect(find.text('2,000.00 BDT'), findsOneWidget);
    expect(find.text('Add a bank to get started'), findsNothing);
  });

  testWidgets('Home does not show the Summary Graph', (tester) async {
    await _pump(tester, [_deposit('Checking', '2000.00')]);

    expect(find.text('Summary Graph'), findsNothing);
    expect(find.byType(SummaryGraphCard), findsNothing);
  });

  testWidgets('the toggle under Trends reveals and re-hides the total', (
    tester,
  ) async {
    await _pump(tester, [_deposit('Checking', '2000.00')], hidden: true);
    // No eye button in the app bar any more.
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.byType(Icon)),
      findsNothing,
    );
    expect(find.text('2,000.00 BDT'), findsNothing);
    expect(find.text('Hide balances'), findsNothing);

    // Sits between Trends and the sections below it (no bills here, so
    // Transactions comes next).
    final toggle = tester.getTopLeft(find.text('Show balances')).dy;
    expect(toggle, greaterThan(tester.getTopLeft(find.text('Trends')).dy));
    expect(toggle, lessThan(tester.getTopLeft(find.text('Transactions')).dy));

    await tester.tap(find.text('Show balances'));
    await tester.pump();
    expect(find.text('2,000.00 BDT'), findsOneWidget);

    await tester.tap(find.text('Hide balances'));
    await tester.pump();
    expect(find.text('2,000.00 BDT'), findsNothing);
    expect(find.text('Show balances'), findsOneWidget);
  });

  testWidgets('shows a FAB that opens the add transaction sheet directly', (
    tester,
  ) async {
    await _pump(tester, const []);

    expect(find.byType(FloatingActionButton), findsOneWidget);

    await tester.tap(find.byType(FloatingActionButton));
    // Avoid pumpAndSettle (loading skeletons animate indefinitely); pump the
    // modal route open manually.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // No intermediate menu: the entry sheet is already open.
    expect(find.text('Add transaction'), findsOneWidget);
    expect(find.text('Banks & Cards'), findsNothing);
  });

  testWidgets('shows the review entry card above the balance', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...financeOverrides(
            banks: [_deposit('Checking', '2000.00')],
            pairings: [transferSuggestion(1, 2)],
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(theme: AppTheme.theme, home: const FinancePage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final card = tester.getTopLeft(find.text('1 pairing to review'));
    final balance = tester.getTopLeft(find.text('Total Balance'));
    expect(card.dy, lessThan(balance.dy));
  });

  Future<SharedPreferences> prefsWith(Map<String, Object> v) async {
    SharedPreferences.setMockInitialValues(v);
    return SharedPreferences.getInstance();
  }

  Future<void> pumpHome(
    WidgetTester tester,
    SharedPreferences prefs,
    ({int count, DateTime? oldest}) visit,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...financeOverrides(homeVisit: visit),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(theme: AppTheme.theme, home: const FinancePage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets(
    'shows the reminder snackbar with Categorize when there are new rows',
    (tester) async {
      final prefs = await prefsWith({});
      await pumpHome(tester, prefs, (count: 2, oldest: DateTime.now()));
      expect(
        find.text('New transactions since your last visit. Categorize them?'),
        findsOneWidget,
      );
      expect(find.text('Categorize'), findsOneWidget);
    },
  );

  testWidgets('shows no snackbar when the check finds nothing', (tester) async {
    final prefs = await prefsWith({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...financeOverrides(),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(theme: AppTheme.theme, home: const FinancePage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets(
    'tapping Categorize scrolls to Transactions, shows Long-press to categorize, and widens the range when needed',
    (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final prefs = await prefsWith({
        'tx_range': DateRangePreset.last7Days.key,
      });
      await pumpHome(tester, prefs, (
        count: 3,
        oldest: DateTime.now().subtract(const Duration(days: 40)),
      ));
      final scrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(scrollable.position.pixels, 0);

      await tester.tap(find.text('Categorize'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(scrollable.position.pixels, greaterThan(0));
      expect(find.text('Long-press to categorize'), findsOneWidget);
      expect(prefs.getString('tx_range'), DateRangePreset.last3Months.key);
    },
  );

  group('visit triggers', () {
    late SharedPreferences prefs;
    late int checks;
    late Completer<({int count, DateTime? oldest})?>? gate;
    late bool Function() onScreen;

    Future<void> pumpVisit(
      WidgetTester tester, {
      AuthStatus auth = AuthStatus.unlocked,
      Completer<({int count, DateTime? oldest})?>? completer,
    }) async {
      prefs = await prefsWith({});
      checks = 0;
      gate = completer;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...financeOverrides(
              authStatus: auth,
              homeVisitCheck: (now, stillOnScreen) async {
                checks++;
                onScreen = stillOnScreen;
                if (gate != null) return gate!.future;
                return (count: 1, oldest: DateTime.now());
              },
            ),
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
          child: MaterialApp(theme: AppTheme.theme, home: const FinancePage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    ProviderContainer container(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(FinancePage)));

    testWidgets('locked: no check and no snackbar, then unlock triggers once', (
      tester,
    ) async {
      await pumpVisit(tester, auth: AuthStatus.locked);
      expect(checks, 0);
      expect(find.byType(SnackBar), findsNothing);

      (container(tester).read(authControllerProvider.notifier) as FakeAuth).set(
        AuthStatus.unlocked,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(checks, 1);
      expect(find.text('Categorize'), findsOneWidget);
    });

    testWidgets('switching to Home triggers; other tabs do not', (
      tester,
    ) async {
      await pumpVisit(tester);
      expect(checks, 1);

      final tab = container(tester).read(selectedTabProvider.notifier);
      tab.select(kStatsTabIndex);
      await tester.pump();
      expect(checks, 1);

      tab.select(kHomeTabIndex);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(checks, 2);
    });

    testWidgets('does not check while another tab is selected', (tester) async {
      prefs = await prefsWith({});
      checks = 0;
      final c = ProviderContainer(
        overrides: [
          ...financeOverrides(
            homeVisitCheck: (now, stillOnScreen) async {
              checks++;
              return null;
            },
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(c.dispose);
      c.read(selectedTabProvider.notifier).select(kStatsTabIndex);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(theme: AppTheme.theme, home: const FinancePage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(checks, 0);
    });

    testWidgets('overlapping triggers run a single check', (tester) async {
      final completer = Completer<({int count, DateTime? oldest})?>();
      await pumpVisit(tester, completer: completer);
      expect(checks, 1);

      final c = container(tester);
      c.read(selectedTabProvider.notifier).select(kStatsTabIndex);
      c.read(selectedTabProvider.notifier).select(kHomeTabIndex);
      await tester.pump();
      expect(checks, 1);

      completer.complete((count: 1, oldest: DateTime.now()));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Categorize'), findsOneWidget);
    });

    FakeAuth fakeAuth(WidgetTester tester) =>
        container(tester).read(authControllerProvider.notifier) as FakeAuth;

    void backgroundAndResume(WidgetTester tester) {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
    }

    testWidgets('resume waits for the lock decision; a re-lock skips the '
        'check until unlock', (tester) async {
      await pumpVisit(tester);
      expect(checks, 1);
      final auth = fakeAuth(tester);
      final settle = Completer<void>();
      auth.settled = settle.future;

      backgroundAndResume(tester);
      await tester.pump();
      await tester.pump();
      expect(checks, 1);

      // The screen went off while away: the platform answers "lock".
      auth.set(AuthStatus.locked);
      settle.complete();
      await tester.pump();
      await tester.pump();
      expect(checks, 1);

      auth.set(AuthStatus.unlocked);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(checks, 2);
    });

    testWidgets('resume checks once the lock decision keeps it unlocked', (
      tester,
    ) async {
      await pumpVisit(tester);
      expect(checks, 1);
      final settle = Completer<void>();
      fakeAuth(tester).settled = settle.future;

      backgroundAndResume(tester);
      await tester.pump();
      expect(checks, 1);

      settle.complete();
      await tester.pump();
      await tester.pump();
      expect(checks, 2);
    });

    testWidgets('a visit request (the popup closed) runs the check', (
      tester,
    ) async {
      await pumpVisit(tester);
      expect(checks, 1);

      container(tester).read(homeVisitRequestProvider.notifier).request();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(checks, 2);
    });

    testWidgets('a lock during the check drops its result', (tester) async {
      final completer = Completer<({int count, DateTime? oldest})?>();
      await pumpVisit(tester, completer: completer);
      expect(checks, 1);
      expect(onScreen(), isTrue);

      fakeAuth(tester).set(AuthStatus.locked);
      expect(onScreen(), isFalse);

      completer.complete((count: 1, oldest: DateTime.now()));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  testWidgets('Categorize drops a type filter that hides expenses', (
    tester,
  ) async {
    final prefs = await prefsWith({'tx_types': 'income'});
    await pumpHome(tester, prefs, (count: 1, oldest: DateTime.now()));
    await tester.tap(find.text('Categorize'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(prefs.getString('tx_types') ?? '', '');
  });
}
