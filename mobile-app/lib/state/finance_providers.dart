import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/category_blocks.dart';
import '../data/finance_repository.dart';
import '../models/finance/bank.dart';
import '../models/finance/bills_page.dart';
import '../models/finance/bills_query.dart';
import '../models/finance/category.dart';
import '../models/finance/category_spend.dart';
import '../models/finance/summary.dart';
import '../models/finance/transaction.dart';
import '../models/finance/trends.dart';
import '../models/finance/transactions_page.dart';
import '../models/finance/tx_query.dart';
import '../services/finance/bill_actions.dart';
import '../services/home_visit.dart';
import '../utils/date_range.dart';
import 'pairing_providers.dart';
import 'providers.dart';

final banksProvider = FutureProvider.autoDispose<CachedResult<List<Bank>>>((
  ref,
) {
  ref.watch(dataRevisionProvider);
  return ref.watch(financeRepositoryProvider).banks();
});

final currencyProvider = FutureProvider.autoDispose<CachedResult<String>>((
  ref,
) {
  ref.watch(dataRevisionProvider);
  return ref.watch(financeRepositoryProvider).currency();
});

final trendsProvider = FutureProvider.autoDispose<CachedResult<Trends>>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.watch(financeRepositoryProvider).trends();
});

final summaryProvider = FutureProvider.autoDispose
    .family<CachedResult<Summary>, DateRange>((ref, range) {
      ref.watch(dataRevisionProvider);
      return ref.watch(financeRepositoryProvider).summary(range);
    });

final transactionsProvider = FutureProvider.autoDispose
    .family<CachedResult<TransactionsPage>, TxQuery>((ref, query) {
      ref.watch(dataRevisionProvider);
      return ref.watch(financeRepositoryProvider).transactions(query);
    });

final billsProvider = FutureProvider.autoDispose
    .family<CachedResult<BillsPage>, BillsQuery>((ref, query) {
      ref.watch(dataRevisionProvider);
      return ref
          .watch(financeRepositoryProvider)
          .bills(query.bankId, page: query.page, pageSize: query.pageSize);
    });

/// A bill's linked payment legs, oldest first.
final billTransactionsProvider = FutureProvider.autoDispose
    .family<List<TransactionItem>, int>((ref, billId) {
      ref.watch(dataRevisionProvider);
      return ref.watch(financeRepositoryProvider).billTransactions(billId);
    });

final categoriesProvider = FutureProvider.autoDispose<List<Category>>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.watch(categoriesRepositoryProvider).list();
});

final categorySpendingProvider = FutureProvider.autoDispose
    .family<CachedResult<List<CategorySpend>>, DateRange>((ref, range) {
      ref.watch(dataRevisionProvider);
      return ref.watch(financeRepositoryProvider).categorySpending(range);
    });

final categoryBlocksProvider = Provider<CategoryBlocks>(
  (ref) => CategoryBlocks(ref.watch(databaseProvider)),
);

/// Blocked message templates, newest block first.
final blockedTemplatesProvider =
    FutureProvider.autoDispose<List<BlockedTemplate>>((ref) {
      ref.watch(dataRevisionProvider);
      return ref.watch(categoryBlocksProvider).list();
    });

final billActionsProvider = Provider<BillActions>(
  (ref) => BillActions(ref.watch(databaseProvider)),
);

/// Invalidates every finance provider so a pull-to-refresh (or a bank edit)
/// reloads all data app-wide. Calling `invalidate` on a family clears all its
/// instances. The pairing suggestions are included: their cards show each
/// row's category, which these edits can change.
void refreshAllFinance(WidgetRef ref) {
  ref.invalidate(banksProvider);
  ref.invalidate(currencyProvider);
  ref.invalidate(trendsProvider);
  ref.invalidate(summaryProvider);
  ref.invalidate(transactionsProvider);
  ref.invalidate(billsProvider);
  ref.invalidate(billTransactionsProvider);
  ref.invalidate(categoriesProvider);
  ref.invalidate(categorySpendingProvider);
  ref.invalidate(pairingSuggestionsProvider);
  ref.invalidate(blockedTemplatesProvider);
}

/// Whether the one-time "long-press a bill" hint is retired. Shared rather
/// than widget-local because the bill history page can retire it too.
class BillHintSeen extends Notifier<bool> {
  @override
  bool build() => ref.watch(settingsRepositoryProvider).billActionsHintSeen;

  Future<void> markSeen() async {
    if (state) return;
    state = true;
    await ref.read(settingsRepositoryProvider).setBillActionsHintSeen(true);
  }
}

final billHintSeenProvider = NotifierProvider<BillHintSeen, bool>(
  BillHintSeen.new,
);

/// Records a Home visit at the given time while Home stays on screen; see
/// [recordHomeVisit]. A provider so page tests can stand in for the
/// database-backed check.
typedef HomeVisitCheck =
    Future<({int count, DateTime? oldest})?> Function(
      DateTime now,
      bool Function() stillOnScreen,
    );

final homeVisitCheckProvider = Provider<HomeVisitCheck>(
  (ref) =>
      (now, stillOnScreen) => recordHomeVisit(
        settings: ref.read(settingsRepositoryProvider),
        finance: ref.read(financeRepositoryProvider),
        db: ref.read(databaseProvider),
        now: now,
        stillOnScreen: stillOnScreen,
      ),
);

/// Asks Home to run its visit check again (when it is on screen). The
/// what's-new popup requests one after clearing its flag: the check records
/// nothing while the flag is set, so without it a user who stays on Home
/// would get no first visit stored until the next launch.
class HomeVisitRequest extends Notifier<int> {
  @override
  int build() => 0;

  void request() => state++;
}

final homeVisitRequestProvider = NotifierProvider<HomeVisitRequest, int>(
  HomeVisitRequest.new,
);

/// Asks the Home Transactions section to reveal rows as old as the given
/// date: it widens its date range if needed and drops a type filter that hides
/// expenses, then clears the request.
class TxRangeRequest extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  void request(DateTime oldest) => state = oldest;

  void clear() => state = null;
}

final txRangeRequestProvider = NotifierProvider<TxRangeRequest, DateTime?>(
  TxRangeRequest.new,
);
