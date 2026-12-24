import 'package:decimal/decimal.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/app.dart';
import 'package:pawlet/data/finance_repository.dart';
import 'package:pawlet/data/settings_repository.dart';
import 'package:pawlet/models/finance/category_spend.dart';
import 'package:pawlet/models/finance/summary.dart';
import 'package:pawlet/state/finance_providers.dart';
import 'package:pawlet/state/providers.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/stats_page.dart';
import 'package:pawlet/ui/widgets/finance/date_range_selector.dart';
import 'package:pawlet/ui/widgets/stats/category_spend_list.dart';
import 'package:pawlet/ui/widgets/stats/spending_donut.dart';
import 'package:shared_preferences/shared_preferences.dart';

CategorySpend _spend(
  int id,
  String name,
  int argb,
  String amount, [
  String iconKey = 'category',
]) => CategorySpend(
  categoryId: id,
  name: name,
  argb: argb,
  amount: Decimal.parse(amount),
  iconKey: iconKey,
);

final _data = [
  _spend(1, 'Food', 0xFFE53935, '750'),
  _spend(2, 'Transport', 0xFF1E88E5, '250'),
];

final _summaryOverride = summaryProvider.overrideWith(
  (ref, arg) async => CachedResult(
    data: Summary(
      series: [
        SummaryBucket(
          monthStart: DateTime(2025, 1, 1),
          income: '100',
          expense: '40',
        ),
      ],
    ),
  ),
);

/// The graph card now sits above the donut and list; a tall surface keeps
/// everything on screen so taps land.
void _tallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<SharedPreferences> _pump(
  WidgetTester tester, {
  List<CategorySpend>? data,
  Map<String, Object> prefs = const {},
  Override? spending,
}) async {
  _tallView(tester);
  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(SettingsRepository(sp)),
        currencyProvider.overrideWith(
          (ref) async => const CachedResult(data: 'BDT'),
        ),
        spending ??
            categorySpendingProvider.overrideWith(
              (ref, range) async => CachedResult(data: data ?? _data),
            ),
        _summaryOverride,
      ],
      child: MaterialApp(theme: AppTheme.theme, home: const StatsPage()),
    ),
  );
  await tester.pumpAndSettle();
  return sp;
}

void main() {
  testWidgets(
    'shows title, total, explanation inside the Spending card, sorted list',
    (tester) async {
      await _pump(tester);

      expect(find.text('Spending Behavior'), findsOneWidget);
      expect(find.text('1,000.00 BDT'), findsOneWidget);
      expect(find.text('categorized spending'), findsOneWidget);
      expect(find.textContaining('Only categorized'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Card),
          matching: find.textContaining('Only categorized'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byType(Card), matching: find.text('Food')),
        findsOneWidget,
      );
      expect(find.text('75%'), findsOneWidget);
      expect(find.text('25%'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Food')).dy,
        lessThan(tester.getTopLeft(find.text('Transport')).dy),
      );
    },
  );

  testWidgets('tapping a row selects it; tapping again deselects', (
    tester,
  ) async {
    await _pump(tester);

    await tester.tap(find.text('Transport'));
    await tester.pump();
    // Name now also appears in the donut center, in its color.
    expect(find.text('Transport'), findsNWidgets(2));
    expect(find.text('25.0%'), findsOneWidget);
    expect(find.text('250.00 BDT'), findsNWidgets(2));
    expect(find.text('categorized spending'), findsNothing);
    final center = tester.widgetList<Text>(find.text('Transport')).first;
    expect(center.style?.color, const Color(0xFF1E88E5));

    await tester.tap(find.text('Transport').last);
    await tester.pump();
    expect(find.text('Transport'), findsOneWidget);
    expect(find.text('categorized spending'), findsOneWidget);
  });

  testWidgets('tapping a donut slice selects it; tapping again deselects', (
    tester,
  ) async {
    await _pump(tester);
    final donut = find.byType(PieChart);
    final c = tester.getCenter(donut);
    // Food (75%) spans 270 degrees clockwise from the top; its midpoint is
    // 135 degrees, on the ring at radius ~94.
    final p = c + const Offset(66, 66);

    await tester.tapAt(p);
    await tester.pump();
    expect(find.text('75.0%'), findsOneWidget);
    expect(find.text('categorized spending'), findsNothing);

    await tester.tapAt(p);
    await tester.pump();
    expect(find.text('75.0%'), findsNothing);
    expect(find.text('categorized spending'), findsOneWidget);
  });

  testWidgets('donut shows icons only for slices of at least 4%', (
    tester,
  ) async {
    await _pump(
      tester,
      data: [
        _spend(1, 'Food', 0xFFE53935, '9300', 'restaurant'),
        _spend(2, 'Fun', 0xFF1E88E5, '400', 'movie'),
        _spend(3, 'Pets', 0xFF43A047, '300', 'pets'),
      ],
    );
    Finder inDonut(IconData i) => find.descendant(
      of: find.byType(SpendingDonut),
      matching: find.byIcon(i),
    );
    expect(inDonut(Icons.restaurant_outlined), findsOneWidget);
    expect(inDonut(Icons.movie_outlined), findsOneWidget);
    expect(inDonut(Icons.pets_outlined), findsNothing);
  });

  testWidgets('spend list rows show the category icon', (tester) async {
    await _pump(
      tester,
      data: [_spend(1, 'Food', 0xFFE53935, '750', 'restaurant')],
    );
    expect(
      find.descendant(
        of: find.byType(CategorySpendList),
        matching: find.byIcon(Icons.restaurant_outlined),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a selection dropped by a refresh dims nothing', (tester) async {
    final data = ValueNotifier(_data);
    await _pump(
      tester,
      spending: categorySpendingProvider.overrideWith((ref, range) async {
        ref.watch(dataRevisionProvider);
        return CachedResult(data: data.value);
      }),
    );
    await tester.tap(find.text('Transport'));
    await tester.pump();

    data.value = [_data.first];
    final container = ProviderScope.containerOf(
      tester.element(find.byType(StatsPage)),
    );
    container.read(dataRevisionProvider.notifier).bump();
    await tester.pumpAndSettle();

    expect(find.text('Transport'), findsNothing);
    expect(find.text('categorized spending'), findsOneWidget);
    expect(tester.widget<Opacity>(find.byType(Opacity).first).opacity, 1);
  });

  testWidgets('empty data shows Nothing yet and the empty explanation', (
    tester,
  ) async {
    await _pump(tester, data: const []);

    expect(find.text('Nothing yet'), findsOneWidget);
    expect(find.text('No categorized expenses in this range'), findsOneWidget);
    expect(
      find.textContaining('Long-press an expense on Home'),
      findsOneWidget,
    );
    expect(find.textContaining('cash withdrawals'), findsNothing);
  });

  testWidgets('range selection persists to stats_range, not tx_range', (
    tester,
  ) async {
    final sp = await _pump(tester, prefs: {'tx_range': 'last_7_days'});

    await tester.tap(find.text('This month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last 3 months'));
    await tester.pumpAndSettle();

    expect(sp.getString('stats_range'), 'last_3_months');
    expect(sp.getString('tx_range'), 'last_7_days');
    expect(sp.getString('summary_range'), isNull);
  });

  testWidgets('Summary Graph card comes before the Spending Behavior card', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.text('Summary Graph'), findsOneWidget);
    expect(find.text('Spending Behavior'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Summary Graph')).dy,
      lessThan(tester.getTopLeft(find.text('Spending Behavior')).dy),
    );
    expect(find.byType(Card), findsNWidgets(2));
  });

  testWidgets('each card has its own range button', (tester) async {
    await _pump(tester);

    expect(find.byType(DateRangeSelector), findsNWidgets(2));
    expect(find.text('Last year'), findsOneWidget);
    expect(find.text('This month'), findsOneWidget);
  });

  testWidgets('graph range persists to summary_range, not stats_range', (
    tester,
  ) async {
    final sp = await _pump(tester);

    await tester.tap(find.text('Last year'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last 3 months'));
    await tester.pumpAndSettle();

    expect(sp.getString('summary_range'), 'last_3_months');
    expect(sp.getString('stats_range'), isNull);
  });

  testWidgets('a spending error leaves the graph card visible', (tester) async {
    await _pump(
      tester,
      spending: categorySpendingProvider.overrideWith(
        (ref, range) async => throw Exception('x'),
      ),
    );

    expect(find.text('Could not load stats'), findsOneWidget);
    expect(find.byType(LineChart), findsOneWidget);
  });

  testWidgets('app shows Home, Stats, Messages, Settings tabs', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: RootShell.withPages(const [
            Text('p0'),
            Text('p1'),
            Text('p2'),
            Text('p3'),
          ]),
        ),
      ),
    );

    for (final label in ['Home', 'Stats', 'Messages', 'Settings']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Finance'), findsNothing);
    expect(kStatsTabIndex, 1);
    expect(kMessagesTabIndex, 2);
  });
}
