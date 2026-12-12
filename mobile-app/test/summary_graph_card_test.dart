import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pawlet/data/finance_repository.dart';
import 'package:pawlet/data/settings_repository.dart';
import 'package:pawlet/models/finance/summary.dart';
import 'package:pawlet/state/finance_providers.dart';
import 'package:pawlet/state/providers.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/widgets/finance/summary_graph_card.dart';

import 'support/balance_test_overrides.dart';

Future<void> _pump(
  WidgetTester tester,
  Summary summary, {
  bool hidden = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
        overrideBalanceHidden(hidden),
        currencyProvider.overrideWith(
          (ref) async => const CachedResult(data: 'BDT'),
        ),
        summaryProvider.overrideWith(
          (ref, arg) async => CachedResult(data: summary),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.theme,
        home: const Scaffold(body: SummaryGraphCard()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The tooltip texts the chart builds for the given bars at bucket [x],
/// read straight off the chart data (no touch simulation).
List<String> _tooltipTexts(WidgetTester tester, List<int> barIndexes, int x) {
  final data = tester.widget<LineChart>(find.byType(LineChart)).data;
  final spots = [
    for (final b in barIndexes)
      LineBarSpot(data.lineBarsData[b], b, data.lineBarsData[b].spots[x]),
  ];
  return data.lineTouchData.touchTooltipData
      .getTooltipItems(spots)
      .map((i) => TextSpan(text: i!.text, children: i.children).toPlainText())
      .toList();
}

final _twoMonths = Summary(
  series: [
    SummaryBucket(
      monthStart: DateTime(2025, 1, 1),
      income: '100',
      expense: '40',
    ),
    SummaryBucket(
      monthStart: DateTime(2025, 2, 1),
      income: '120',
      expense: '90',
    ),
  ],
);

void main() {
  testWidgets('tooltip shows the month above both amounts', (tester) async {
    await _pump(tester, _twoMonths);

    expect(_tooltipTexts(tester, [0, 1], 1), [
      'Feb 2025\n120.00 BDT',
      '90.00 BDT',
    ]);
  });

  testWidgets('tooltip shows the month for a single-bucket range', (
    tester,
  ) async {
    await _pump(
      tester,
      Summary(
        series: [
          SummaryBucket(
            monthStart: DateTime(2025, 1, 1),
            income: '100',
            expense: '40',
          ),
        ],
      ),
    );

    expect(_tooltipTexts(tester, [0, 1], 0), [
      'Jan 2025\n100.00 BDT',
      '40.00 BDT',
    ]);
  });

  testWidgets('a held spot past the data after a refresh drops the header', (
    tester,
  ) async {
    // fl_chart keeps touched spots across a data change, so a refresh that
    // returns fewer buckets can ask for a tooltip at an x that no longer exists.
    await _pump(
      tester,
      Summary(
        series: [
          SummaryBucket(
            monthStart: DateTime(2025, 1, 1),
            income: '100',
            expense: '40',
          ),
        ],
      ),
    );
    final data = tester.widget<LineChart>(find.byType(LineChart)).data;
    final bar = data.lineBarsData[0];
    final items = data.lineTouchData.touchTooltipData.getTooltipItems([
      LineBarSpot(bar, 0, const FlSpot(1, 120)),
    ]);

    expect(
      TextSpan(
        text: items.single!.text,
        children: items.single!.children,
      ).toPlainText(),
      '120.00 BDT',
    );
  });

  testWidgets(
    'month header goes on the first touched spot, whichever line it is',
    (tester) async {
      await _pump(tester, _twoMonths);

      expect(_tooltipTexts(tester, [1], 0), ['Jan 2025\n40.00 BDT']);
    },
  );

  testWidgets('renders a line chart with a legend when data exists', (
    tester,
  ) async {
    await _pump(
      tester,
      Summary(
        series: [
          SummaryBucket(
            monthStart: DateTime(2025, 1, 1),
            income: '100',
            expense: '40',
          ),
          SummaryBucket(
            monthStart: DateTime(2025, 2, 1),
            income: '120',
            expense: '90',
          ),
        ],
      ),
    );

    expect(find.byType(LineChart), findsOneWidget);
    expect(find.text('Income'), findsOneWidget);
    expect(find.text('Expense'), findsOneWidget);
    // Compact axis labels with an apostrophe year.
    expect(find.text("Jan '25"), findsOneWidget);
    expect(find.text("Feb '25"), findsOneWidget);
  });

  testWidgets('shows an empty message when there is no data', (tester) async {
    await _pump(tester, const Summary(series: []));

    expect(find.byType(LineChart), findsNothing);
    expect(find.text('No transactions in selected range.'), findsOneWidget);
  });

  testWidgets('hidden balances leave the chart and legend visible', (
    tester,
  ) async {
    await _pump(
      tester,
      Summary(
        series: [
          SummaryBucket(
            monthStart: DateTime(2025, 1, 1),
            income: '100',
            expense: '40',
          ),
        ],
      ),
      hidden: true,
    );

    expect(find.byType(LineChart), findsOneWidget);
    expect(find.text('Amounts hidden'), findsNothing);
    expect(find.text('Income'), findsOneWidget);
    expect(find.text('Expense'), findsOneWidget);
  });
}
