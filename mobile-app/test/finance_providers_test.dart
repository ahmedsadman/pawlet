import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/models/finance/pairing_suggestion.dart';
import 'package:pawlet/state/finance_providers.dart';
import 'package:pawlet/state/pairing_providers.dart';

void main() {
  testWidgets('refreshAllFinance recomputes the pairing suggestions', (
    tester,
  ) async {
    var builds = 0;
    late WidgetRef widgetRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pairingSuggestionsProvider.overrideWith((ref) async {
            builds++;
            return const <PairingSuggestion>[];
          }),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            widgetRef = ref;
            ref.watch(pairingSuggestionsProvider);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pump();
    expect(builds, 1);

    refreshAllFinance(widgetRef);
    await tester.pump();
    expect(builds, 2);
  });
}
