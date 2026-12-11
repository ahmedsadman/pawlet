import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'; // ScrollDirection
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/auth_providers.dart';
import '../state/finance_providers.dart';
import '../state/providers.dart';
import 'banks_page.dart';
import 'widgets/finance/balance_visibility_toggle.dart';
import 'widgets/finance/credit_card_bills_section.dart';
import 'widgets/finance/review_entry_card.dart';
import 'widgets/finance/summary_graph_card.dart';
import 'widgets/finance/total_balance_card.dart';
import 'widgets/finance/transaction_entry_sheet.dart';
import 'widgets/finance/transactions_section.dart';
import 'widgets/finance/trends_card.dart';

/// The Home tab: balances, credit-card bills, stats, summary graph and
/// transactions. Read-only and served entirely from the local database.
/// When no banks exist yet, the Total Balance card shows an Add Bank CTA.
/// Total Balance and Trends amounts stay masked until the user taps the
/// toggle under Trends.
class FinancePage extends ConsumerStatefulWidget {
  const FinancePage({super.key});

  @override
  ConsumerState<FinancePage> createState() => _FinancePageState();
}

class _FinancePageState extends ConsumerState<FinancePage> {
  // Drives the FAB show/hide animation.
  bool _fabVisible = true;
  final _transactionsKey = GlobalKey();
  late final AppLifecycleListener _lifecycle;

  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_onResume()));
    WidgetsBinding.instance.addPostFrameCallback((_) => _onHomeVisit());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Home is on screen: unlocked and the Home tab selected.
  bool get _homeOnScreen =>
      mounted &&
      ref.read(authControllerProvider).status == AuthStatus.unlocked &&
      ref.read(selectedTabProvider) == kHomeTabIndex;

  /// On a resume after the screen went off, the status still reads unlocked
  /// until the platform answers whether to re-lock. Waits for that answer, so
  /// a check never stamps the visit (or shows the nudge) under a lock about to
  /// engage; when it does lock, the unlock transition runs the check instead.
  Future<void> _onResume() async {
    await ref.read(authControllerProvider.notifier).resumeSettled;
    await _onHomeVisit();
  }

  /// Records the visit and, when new uncategorized transactions arrived since
  /// the last one, nudges the user to categorize them. One check at a time.
  Future<void> _onHomeVisit() async {
    if (_checking || !_homeOnScreen) return;
    _checking = true;
    final ({int count, DateTime? oldest})? result;
    try {
      result = await ref.read(homeVisitCheckProvider)(
        DateTime.now(),
        () => _homeOnScreen,
      );
    } catch (e) {
      debugPrint('Home visit check failed: $e');
      return;
    } finally {
      _checking = false;
    }
    if (!mounted || result == null || !_homeOnScreen) return;
    final oldest = result.oldest ?? DateTime.now();
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: const Text(
          'New transactions since your last visit. Categorize them?',
        ),
        action: SnackBarAction(
          label: 'Categorize',
          onPressed: () => _showTransactions(oldest),
        ),
      ),
    );
  }

  void _showTransactions(DateTime oldest) {
    if (!mounted) return;
    ref.read(txRangeRequestProvider.notifier).request(oldest);
    final target = _transactionsKey.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Long-press to categorize')));
  }

  Future<void> _refresh() async {
    refreshAllFinance(ref);
    try {
      await ref.read(banksProvider.future);
    } catch (_) {
      // Sections render their own error state.
    }
  }

  // Hide the FAB while scrolling down; show it while scrolling up or near the
  // top. Returns false so the notification keeps bubbling.
  bool _onScroll(ScrollNotification n) {
    if (n is UserScrollNotification) {
      if (n.direction == ScrollDirection.reverse && _fabVisible) {
        setState(() => _fabVisible = false);
      } else if (n.direction == ScrollDirection.forward && !_fabVisible) {
        setState(() => _fabVisible = true);
      }
    }
    if (n.metrics.pixels <= 0 && !_fabVisible) {
      setState(() => _fabVisible = true);
    }
    return false;
  }

  Future<void> _openAddMenu() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.receipt_long_outlined),
              title: const Text('Transaction'),
              subtitle: const Text('Add a manual income or expense'),
              onTap: () => Navigator.of(context).pop('transaction'),
            ),
            ListTile(
              leading: const Icon(Icons.account_balance_outlined),
              title: const Text('Banks & Cards'),
              subtitle: const Text('Add or manage your accounts'),
              onTap: () => Navigator.of(context).pop('banks'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'transaction') {
      // The sheet inserts + refreshes on success; returns true when added.
      await showAddTransactionSheet(context);
    } else if (choice == 'banks') {
      // BanksPage refreshes finance itself after edits.
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const BanksPage()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    ref.listen(selectedTabProvider, (_, tab) {
      if (tab == kHomeTabIndex) _onHomeVisit();
    });
    ref.listen(homeVisitRequestProvider, (_, _) => _onHomeVisit());
    ref.listen(authControllerProvider, (prev, next) {
      if (next.status == AuthStatus.unlocked &&
          prev?.status != AuthStatus.unlocked) {
        _onHomeVisit();
      }
    });

    return Scaffold(
      // The page has no text inputs of its own; keyboards only appear from modal
      // sheets, which manage their own inset (see KeyboardInset). Not resizing
      // for the IME keeps the heavy page (charts/rows) from relaying out every
      // keyboard-animation frame, which was stuttering the sheet animation.
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: Text(
          'Pawlet',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      floatingActionButton: AnimatedSlide(
        duration: const Duration(milliseconds: 200),
        offset: _fabVisible ? Offset.zero : const Offset(0, 2),
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: _fabVisible ? 1 : 0,
          child: FloatingActionButton(
            onPressed: _openAddMenu,
            tooltip: 'Add',
            child: const Icon(Icons.add),
          ),
        ),
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ReviewEntryCard(),
                const TotalBalanceCard(),
                const SizedBox(height: 8),
                const TrendsCard(),
                // Reveals the two cards above; it reads as their divider, so
                // it replaces the usual gap.
                const BalanceVisibilityToggle(),
                const CreditCardBillsSection(),
                const SizedBox(height: 8),
                const SummaryGraphCard(),
                const SizedBox(height: 8),
                TransactionsSection(key: _transactionsKey),
                // Bottom padding so the FAB never covers the last row.
                const SizedBox(height: 72),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
