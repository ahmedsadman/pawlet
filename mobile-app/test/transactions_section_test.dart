import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pawlet/data/categories_repository.dart';
import 'package:pawlet/data/category_blocks.dart';
import 'package:pawlet/services/categorization/category_key.dart';
import 'package:pawlet/ui/settings/blocked_templates_page.dart';
import 'package:pawlet/data/finance_repository.dart';
import 'package:pawlet/models/finance/category.dart';
import 'package:pawlet/data/settings_repository.dart';
import 'package:pawlet/models/finance/sms_text.dart';
import 'package:pawlet/models/finance/transaction.dart';
import 'package:pawlet/models/finance/transactions_page.dart';
import 'package:pawlet/state/finance_providers.dart';
import 'package:pawlet/state/providers.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/widgets/categories/category_avatar.dart';
import 'package:pawlet/ui/widgets/categories/category_grid.dart';
import 'package:pawlet/ui/widgets/expand_reveal.dart';
import 'package:pawlet/ui/widgets/finance/effective_range_text.dart';
import 'package:pawlet/ui/widgets/finance/amount_display.dart';
import 'package:pawlet/ui/widgets/finance/amount_keypad.dart';
import 'package:pawlet/ui/widgets/finance/date_pill.dart';
import 'package:pawlet/ui/widgets/finance/day_header.dart';
import 'package:pawlet/ui/widgets/finance/edit_transaction_sheet.dart';
import 'package:pawlet/ui/widgets/finance/note_pill.dart';
import 'package:pawlet/ui/widgets/finance/finance_badge.dart';
import 'package:pawlet/ui/widgets/finance/transaction_row.dart';
import 'package:pawlet/utils/time_format.dart';
import 'package:pawlet/ui/widgets/finance/transactions_section.dart';
import 'package:pawlet/ui/widgets/skeleton.dart';
import 'package:pawlet/utils/date_range.dart';
import 'package:pawlet/theme/category_palette.dart';

import 'support/balance_test_overrides.dart';

TransactionItem _tx(int id, TxType type, String amount) => TransactionItem(
  id: id,
  messageId: 100 + id,
  sender: 'ACME-$id',
  normalizedAmount: amount,
  normalizedCurrency: 'BDT',
  type: type,
  date: DateTime(2025, 1, id + 1),
  message: SmsText(sender: 'ACME', content: 'SMS body for ${100 + id}'),
);

TransactionsPage _page(int page) => TransactionsPage(
  transactions: [_tx(1, TxType.expense, '50.00')],
  total: 25,
  page: page,
  pageSize: 10,
  totals: const Totals(income: '900.00', expense: '300.00'),
);

Future<void> _pump(
  WidgetTester tester, {
  Map<String, Object> prefsSeed = const {},
  bool hidden = false,
}) async {
  SharedPreferences.setMockInitialValues(prefsSeed);
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
        overrideBalanceHidden(hidden),
        currencyProvider.overrideWith(
          (ref) async => const CachedResult(data: 'BDT'),
        ),
        transactionsProvider.overrideWith(
          (ref, query) async => CachedResult(data: _page(query.page)),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.theme,
        home: const Scaffold(
          body: SingleChildScrollView(child: TransactionsSection()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpManual(WidgetTester tester) => _pumpOne(
  tester,
  TransactionItem(
    id: 1,
    messageId: null,
    bankId: 7,
    sender: 'Manual Bank',
    bankName: 'Manual Bank',
    normalizedAmount: '30.00',
    normalizedCurrency: 'BDT',
    type: TxType.expense,
    date: DateTime(2026, 1, 1),
  ),
);

class _RecordingRepo implements FinanceRepository {
  bool throwOnUpdate = false;
  final calls =
      <
        ({
          int id,
          String amount,
          TxType type,
          int? categoryId,
          String? note,
          DateTime? date,
          bool blockTemplate,
        })
      >[];

  @override
  Future<void> updateTransaction(
    int id, {
    required String amount,
    required TxType type,
    int? categoryId,
    required String? note,
    DateTime? date,
    bool blockTemplate = false,
  }) async {
    if (throwOnUpdate) throw NoteTooLongException('x' * 101);
    calls.add((
      id: id,
      amount: amount,
      type: type,
      categoryId: categoryId,
      note: note,
      date: date,
      blockTemplate: blockTemplate,
    ));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

class _FakeCategoriesRepo implements CategoriesRepository {
  _FakeCategoriesRepo(this.store);
  final List<Category> store;

  @override
  Future<int> suggestColor() async => 0xFFA6DA95;

  @override
  Future<Category> insert({
    required String name,
    required int argb,
    String iconKey = kFallbackCategoryIcon,
  }) async {
    final c = Category(id: 99, name: name, argb: argb, sortOrder: 9);
    store.add(c);
    return c;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder _segment(String label) => find.descendant(
  of: find.byType(SegmentedButton<TxType>),
  matching: find.text(label),
);

TransactionItem categorized({bool categoryAuto = false}) => TransactionItem(
  id: 1,
  messageId: 101,
  sender: 'ACME',
  normalizedAmount: '30.00',
  normalizedCurrency: 'BDT',
  type: TxType.expense,
  date: DateTime(2026, 1, 1),
  categoryId: 5,
  categoryName: 'Food',
  categoryArgb: 0xFFE64A19,
  categoryAuto: categoryAuto,
);

const _autoCaption =
    'Category was selected automatically based on previous data';
const _denyHint = 'Tap the selected category again to leave it uncategorized.';

/// Pumps the edit sheet for [tx] and long-presses its row open; with [step2]
/// it also moves on to the category step.
Future<_RecordingRepo> _openSheet(
  WidgetTester tester,
  TransactionItem tx, {
  bool step2 = false,
}) async {
  final repo = await _pumpEdit(tester, tx);
  await tester.longPress(find.text('ACME'));
  await tester.pumpAndSettle();
  if (step2) await _toStep2(tester);
  return repo;
}

Future<void> _toStep2(WidgetTester tester) async {
  await _tapButton(tester, 'Select Category →');
}

/// Scrolls the sheet's [label] button into view (the keypad makes step 1 taller
/// than the test screen) and taps it.
Future<void> _tapButton(WidgetTester tester, String label) async {
  final button = find.widgetWithText(FilledButton, label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

/// [f] restricted to the open edit sheet (the row behind it shows similar text).
Finder _inSheet(Finder f) =>
    find.descendant(of: find.byType(EditTransactionSheet), matching: f);

Future<void> _openKeypad(WidgetTester tester) async {
  await tester.tap(find.text('Tap to change amount'));
  await tester.pumpAndSettle();
}

/// Taps keypad keys; `<` is backspace.
Future<void> _typeKeys(WidgetTester tester, String keys) async {
  for (final c in keys.split('')) {
    final id = c == '<' ? 'back' : c;
    await tester.tap(find.byKey(ValueKey('amount-key-$id')));
  }
  await tester.pump();
}

Finder _noteField() => find.widgetWithText(TextField, 'Note (optional)');

Future<void> _openNote(WidgetTester tester) async {
  await tester.tap(_inSheet(find.byType(NotePill)));
  await tester.pumpAndSettle();
}

/// Opens note mode, types [text] and leaves with the keyboard's done key.
Future<void> _enterNote(WidgetTester tester, String text) async {
  await _openNote(tester);
  await tester.enterText(_noteField(), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

FilledButton _button(WidgetTester tester, String label) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, label));

const _food = Category(id: 5, name: 'Food', argb: 0xFFE64A19, sortOrder: 0);
const _fun = Category(id: 6, name: 'Fun', argb: 0xFF1976D2, sortOrder: 1);

TransactionItem _manualTransfer() => TransactionItem(
  id: 1,
  messageId: null,
  sender: '',
  normalizedAmount: '30.00',
  normalizedCurrency: 'BDT',
  type: TxType.transfer,
  date: DateTime(2026, 1, 1),
  note: 'Cash to wallet',
);

/// Pumps the section with a single row, a recording repo and [categories].
Future<_RecordingRepo> _pumpEdit(
  WidgetTester tester,
  TransactionItem item, {
  List<Category>? categories,
}) async {
  final repo = _RecordingRepo();
  final cats = categories ?? [_food, _fun];
  await _pumpOne(
    tester,
    item,
    overrides: [
      financeRepositoryProvider.overrideWithValue(repo),
      categoriesRepositoryProvider.overrideWithValue(_FakeCategoriesRepo(cats)),
      categoriesProvider.overrideWith((ref) async => List.of(cats)),
    ],
  );
  return repo;
}

/// Pumps the section with a single-row page holding [item].
Future<void> _pumpOne(
  WidgetTester tester,
  TransactionItem item, {
  List<Override> overrides = const [],
}) async {
  // Drop any previous tree so repeated calls in one test rebuild fresh state.
  await tester.pumpWidget(const SizedBox());
  SharedPreferences.setMockInitialValues(const {'tx_type_hint_seen': true});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
        ...overrides,
        currencyProvider.overrideWith(
          (ref) async => const CachedResult(data: 'BDT'),
        ),
        transactionsProvider.overrideWith(
          (ref, query) async => CachedResult(
            data: TransactionsPage(
              transactions: [item],
              total: 1,
              page: 1,
              pageSize: 10,
              totals: const Totals(income: '0.00', expense: '30.00'),
            ),
          ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.theme,
        home: const Scaffold(
          body: SingleChildScrollView(child: TransactionsSection()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

TransactionItem _txOn(int id, DateTime date, {String amount = '10.00'}) =>
    TransactionItem(
      id: id,
      messageId: 100 + id,
      sender: 'ACME',
      normalizedAmount: amount,
      normalizedCurrency: 'BDT',
      type: TxType.expense,
      date: date,
      message: const SmsText(sender: 'ACME', content: 'body'),
    );

Future<void> _pumpPages(
  WidgetTester tester,
  TransactionsPage Function(int page) build, {
  String sort = 'date-desc',
}) async {
  SharedPreferences.setMockInitialValues({
    'tx_type_hint_seen': true,
    'tx_sort': sort,
  });
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
        currencyProvider.overrideWith(
          (ref) async => const CachedResult(data: 'BDT'),
        ),
        transactionsProvider.overrideWith(
          (ref, query) async => CachedResult(data: build(query.page)),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.theme,
        home: const Scaffold(
          body: SingleChildScrollView(child: TransactionsSection()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

TransactionsPage _daysPage(int page, Map<DateTime, String> nets) =>
    TransactionsPage(
      transactions: [
        _txOn(1, DateTime(2020, 3, 4, 16, 23)),
        _txOn(2, DateTime(2020, 3, 4, 9, 5)),
        _txOn(3, DateTime(2020, 3, 3, 12, 0)),
      ],
      total: 25,
      page: page,
      pageSize: 10,
      totals: const Totals(income: '0.00', expense: '30.00'),
      dayNets: nets,
    );

const _blockLabel = "Don't auto-categorize messages like this";
const _blockedNote = "Messages like this aren't auto-categorized.";
const _smsBody = 'Paid 30 BDT to Foodpanda on 12 Jan';

TransactionItem _autoSms({bool auto = true}) => TransactionItem(
  id: 1,
  messageId: 101,
  sender: 'ACME',
  normalizedAmount: '30.00',
  normalizedCurrency: 'BDT',
  type: TxType.expense,
  date: DateTime(2026, 1, 1),
  categoryId: 5,
  categoryName: 'Food',
  categoryArgb: 0xFFE64A19,
  categoryAuto: auto,
  message: const SmsText(sender: 'ACME', content: _smsBody),
);

Override _blockedOverride(List<BlockedTemplate> blocks) =>
    blockedTemplatesProvider.overrideWith((ref) async => blocks);

Future<_RecordingRepo> _openAutoSheet(
  WidgetTester tester,
  TransactionItem tx, {
  List<BlockedTemplate> blocks = const [],
}) async {
  final repo = _RecordingRepo();
  const cats = [_food, _fun];
  await _pumpOne(
    tester,
    tx,
    overrides: [
      financeRepositoryProvider.overrideWithValue(repo),
      categoriesRepositoryProvider.overrideWithValue(_FakeCategoriesRepo(cats)),
      categoriesProvider.overrideWith((ref) async => List.of(cats)),
      _blockedOverride(blocks),
    ],
  );
  await tester.longPress(find.text('ACME'));
  await tester.pumpAndSettle();
  await _toStep2(tester);
  return repo;
}

BlockedTemplate _blockFor(String content) => BlockedTemplate(
  key: categoryKey(content)!,
  sender: 'ACME',
  content: content,
  messageDate: DateTime(2026, 1, 1),
  createdAt: DateTime(2026, 1, 2),
);

Finder _blockButton() => find.widgetWithText(TextButton, _blockLabel);

void main() {
  testWidgets('an auto row shows the block button under the automatic '
      'caption', (tester) async {
    await _openAutoSheet(tester, _autoSms());
    expect(find.text(_autoCaption), findsOneWidget);
    expect(_blockButton(), findsOneWidget);
  });

  testWidgets('a user row shows no block button', (tester) async {
    await _openSheet(tester, categorized(), step2: true);
    expect(_blockButton(), findsNothing);
  });

  testWidgets('tapping block clears the selection and shows the blocked '
      'note with Undo', (tester) async {
    await _openAutoSheet(tester, _autoSms());
    await tester.tap(_blockButton());
    await tester.pumpAndSettle();
    expect(find.text(_blockedNote), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Undo'), findsOneWidget);
    expect(find.text(_autoCaption), findsNothing);
    expect(_blockButton(), findsNothing);
    expect(find.text('Blocked templates →'), findsNothing);
    expect(
      tester.widget<CategoryGrid>(find.byType(CategoryGrid)).selectedId,
      isNull,
    );
  });

  testWidgets('Undo restores the selection and the button', (tester) async {
    await _openAutoSheet(tester, _autoSms());
    await tester.tap(_blockButton());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Undo'));
    await tester.pumpAndSettle();
    expect(find.text(_blockedNote), findsNothing);
    expect(_blockButton(), findsOneWidget);
    expect(find.text(_autoCaption), findsOneWidget);
    expect(
      tester.widget<CategoryGrid>(find.byType(CategoryGrid)).selectedId,
      5,
    );
  });

  testWidgets('saving with a pending block passes blockTemplate: true', (
    tester,
  ) async {
    final repo = await _openAutoSheet(tester, _autoSms());
    await tester.tap(_blockButton());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls, hasLength(1));
    expect(repo.calls.single.blockTemplate, isTrue);
    expect(repo.calls.single.categoryId, isNull);
  });

  testWidgets('a category picked after blocking is still saved', (
    tester,
  ) async {
    final repo = await _openAutoSheet(tester, _autoSms());
    await tester.tap(_blockButton());
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(CategoryGrid),
        matching: find.text('Fun'),
      ),
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.blockTemplate, isTrue);
    expect(repo.calls.single.categoryId, 6);
  });

  testWidgets('dismissing the sheet with a pending block writes nothing', (
    tester,
  ) async {
    final repo = await _openAutoSheet(tester, _autoSms());
    await tester.tap(_blockButton());
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byType(EditTransactionSheet), findsNothing);
    expect(repo.calls, isEmpty);
  });

  testWidgets('a row whose template is blocked shows the blocked note '
      'instead of the deselect hint', (tester) async {
    await _openAutoSheet(
      tester,
      _autoSms(auto: false),
      blocks: [_blockFor(_smsBody)],
    );
    expect(find.text(_blockedNote), findsOneWidget);
    expect(find.text('Blocked templates →'), findsOneWidget);
    expect(find.text(_denyHint), findsNothing);
    expect(_blockButton(), findsNothing);
  });

  testWidgets('a leftover auto row of a blocked template keeps the block '
      'button', (tester) async {
    final repo = await _openAutoSheet(
      tester,
      _autoSms(),
      blocks: [_blockFor(_smsBody)],
    );
    expect(
      find.text('Category was selected automatically based on previous data'),
      findsOneWidget,
    );
    expect(find.text(_blockedNote), findsNothing);
    await tester.tap(_blockButton());
    await tester.pumpAndSettle();
    expect(find.text(_blockedNote), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.blockTemplate, isTrue);
  });

  testWidgets('a pending block is dropped when the type can no longer carry '
      'a category', (tester) async {
    final repo = await _openAutoSheet(tester, _autoSms());
    await tester.tap(_blockButton());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(_segment('Income'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.type, TxType.income);
    expect(repo.calls.single.blockTemplate, isFalse);
  });

  testWidgets('the Blocked templates link opens the page', (tester) async {
    await _openAutoSheet(
      tester,
      _autoSms(auto: false),
      blocks: [_blockFor(_smsBody)],
    );
    await tester.tap(find.text('Blocked templates →'));
    await tester.pumpAndSettle();
    expect(find.byType(BlockedTemplatesPage), findsOneWidget);
  });
  testWidgets('expense edit goes to step 2 with the current category '
      'preselected and saves the pick', (tester) async {
    final repo = await _openSheet(tester, categorized());

    expect(find.byType(CategoryGrid), findsNothing);
    await _toStep2(tester);
    expect(find.byType(CategoryGrid), findsOneWidget);
    expect(
      tester.widget<CategoryGrid>(find.byType(CategoryGrid)).selectedId,
      5,
    );
    expect(
      find.text('Tap the selected category again to leave it uncategorized.'),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(
        of: find.byType(CategoryGrid),
        matching: find.text('Fun'),
      ),
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(repo.calls, hasLength(1));
    expect(repo.calls.single.id, 1);
    expect(repo.calls.single.type, TxType.expense);
    expect(repo.calls.single.categoryId, 6);
  });

  testWidgets('step 2 title shows type, amount and date; Back returns to '
      'step 1', (tester) async {
    await _openSheet(tester, categorized(), step2: true);
    expect(find.textContaining('Expense · '), findsOneWidget);
    expect(find.textContaining('30.00'), findsWidgets);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(CategoryGrid), findsNothing);
    expect(find.text('Edit transaction'), findsOneWidget);
    expect(_inSheet(find.text('30')), findsOneWidget);
  });

  testWidgets('step 1 shows the current category', (tester) async {
    await _openSheet(tester, categorized());
    expect(find.text('Currently: Food'), findsOneWidget);
    // The row's own 38px avatar stays behind the sheet; the sheet's is 26px.
    final sheetAvatar = find.byWidgetPredicate(
      (w) => w is CategoryAvatar && w.size == 26,
    );
    expect(sheetAvatar, findsOneWidget);
  });

  testWidgets('step 1 marks an automatic category', (tester) async {
    await _openSheet(tester, categorized(categoryAuto: true));
    expect(_inSheet(find.text('Set automatically')), findsOneWidget);
    expect(find.text('Currently: Food'), findsOneWidget);
  });

  testWidgets('step 2 shows the automatic caption instead of the deselect '
      'hint', (tester) async {
    await _openSheet(tester, categorized(categoryAuto: true), step2: true);
    expect(find.text(_autoCaption), findsOneWidget);
    expect(find.text(_denyHint), findsNothing);
  });

  testWidgets('picking another category brings back the deselect hint', (
    tester,
  ) async {
    await _openSheet(tester, categorized(categoryAuto: true), step2: true);
    await tester.tap(
      find.descendant(
        of: find.byType(CategoryGrid),
        matching: find.text('Fun'),
      ),
    );
    await tester.pump();
    expect(find.text(_autoCaption), findsNothing);
    expect(find.text(_denyHint), findsOneWidget);
  });

  testWidgets('a user row keeps the deselect hint', (tester) async {
    await _openSheet(tester, categorized(), step2: true);
    expect(find.text(_denyHint), findsOneWidget);
    expect(find.text(_autoCaption), findsNothing);
    expect(_inSheet(find.text('Set automatically')), findsNothing);
  });

  testWidgets('saving an unchanged auto row still writes', (tester) async {
    final repo = await _openSheet(
      tester,
      categorized(categoryAuto: true),
      step2: true,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls, hasLength(1));
    expect(repo.calls.single.categoryId, 5);
  });

  testWidgets('step 1 shows no current category for an uncategorized row', (
    tester,
  ) async {
    await _pumpEdit(tester, _tx(1, TxType.expense, '50.00'));
    await tester.longPress(find.text('ACME-1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Currently:'), findsNothing);
  });

  testWidgets('invalid amount blocks step 2', (tester) async {
    await _openSheet(tester, categorized());
    await _openKeypad(tester);
    await _typeKeys(tester, '0');
    expect(_button(tester, 'Select Category →').onPressed, isNull);
    expect(find.byType(CategoryGrid), findsNothing);
  });

  testWidgets('tapping the selected category saves the row uncategorized', (
    tester,
  ) async {
    final repo = await _openSheet(tester, categorized(), step2: true);
    await tester.tap(
      find.descendant(
        of: find.byType(CategoryGrid),
        matching: find.text('Food'),
      ),
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.categoryId, isNull);
  });

  testWidgets('a rejected note shows a message instead of failing silently', (
    tester,
  ) async {
    final repo = await _pumpEdit(tester, categorized());
    repo.throwOnUpdate = true;
    await tester.longPress(find.text('ACME'));
    await tester.pumpAndSettle();
    await _openKeypad(tester);
    await _typeKeys(tester, '77');
    await _toStep2(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Could not save: the note is too long'), findsOneWidget);
    expect(repo.calls, isEmpty);
  });

  testWidgets('income shows Save on step 1 and clears the category', (
    tester,
  ) async {
    final repo = await _openSheet(tester, categorized());
    expect(find.text('Select Category →'), findsOneWidget);

    await tester.tap(_segment('Income'));
    await tester.pumpAndSettle();
    expect(find.text('Select Category →'), findsNothing);
    expect(find.textContaining('Currently:'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.type, TxType.income);
    expect(repo.calls.single.categoryId, isNull);
  });

  testWidgets('back then Income drops the category', (tester) async {
    final repo = await _pumpEdit(tester, _tx(1, TxType.expense, '50.00'));
    await tester.longPress(find.text('ACME-1'));
    await tester.pumpAndSettle();
    await _toStep2(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(CategoryGrid),
        matching: find.text('Fun'),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(_segment('Income'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.type, TxType.income);
    expect(repo.calls.single.categoryId, isNull);
  });

  testWidgets('edit sheet opens without focusing a field or raising the '
      'keyboard', (tester) async {
    await _pumpEdit(tester, _tx(1, TxType.expense, '50.00'));
    await tester.longPress(find.text('ACME-1'));
    await tester.pumpAndSettle();
    // Past the old 250 ms auto-focus delay.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.byType(AmountKeypad), findsNothing);
    expect(find.text('Tap to change amount'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('bank-linked transfer saves from step 1; bank-less transfer '
      'goes to step 2', (tester) async {
    await _pumpEdit(tester, _tx(1, TxType.expense, '50.00'));
    await tester.longPress(find.text('ACME-1'));
    await tester.pumpAndSettle();
    await tester.tap(_segment('Transfer'));
    await tester.pumpAndSettle();
    expect(find.text('Select Category →'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);

    await tester.tapAt(const Offset(5, 5)); // dismiss the sheet
    await tester.pumpAndSettle();

    await _pumpEdit(tester, _manualTransfer());
    await tester.longPress(find.text('Cash to wallet'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Save'), findsNothing);
    await _toStep2(tester);
    expect(find.byType(CategoryGrid), findsOneWidget);
  });

  testWidgets('bank-less row shows its note in the editable field, not '
      'read-only', (tester) async {
    await _pumpEdit(tester, _manualTransfer());
    await tester.longPress(find.text('Cash to wallet'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputDecorator, 'Note'), findsNothing);
    expect(find.text('Bank'), findsNothing);
    await _openNote(tester);
    final field = tester.widget<TextField>(_noteField());
    expect(field.controller!.text, 'Cash to wallet');

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await _pumpEdit(
      tester,
      TransactionItem(
        id: 1,
        messageId: null,
        sender: '',
        normalizedAmount: '30.00',
        normalizedCurrency: 'BDT',
        type: TxType.expense,
        date: DateTime(2026, 1, 1),
      ),
    );
    await tester.longPress(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Bank'), findsNothing);
    expect(find.text('Note'), findsNothing);
    expect(_inSheet(find.text('Add note')), findsOneWidget);
  });

  testWidgets('bank row shows Bank read-only', (tester) async {
    await _pumpEdit(
      tester,
      TransactionItem(
        id: 1,
        messageId: null,
        bankId: 7,
        sender: 'Manual Bank',
        bankName: 'Manual Bank',
        normalizedAmount: '30.00',
        normalizedCurrency: 'BDT',
        type: TxType.expense,
        date: DateTime(2026, 1, 1),
      ),
    );
    await tester.longPress(find.text('Manual Bank'));
    await tester.pumpAndSettle();
    expect(_inSheet(find.byIcon(Icons.account_balance)), findsOneWidget);
    expect(_inSheet(find.text('Manual Bank')), findsOneWidget);
    expect(find.text('Bank'), findsNothing);
  });

  testWidgets('a category deleted elsewhere is not saved', (tester) async {
    final repo = await _pumpEdit(
      tester,
      TransactionItem(
        id: 1,
        messageId: 101,
        sender: 'ACME',
        normalizedAmount: '30.00',
        normalizedCurrency: 'BDT',
        type: TxType.expense,
        date: DateTime(2026, 1, 1),
        categoryId: 42,
      ),
    );
    await tester.longPress(find.text('ACME'));
    await tester.pumpAndSettle();
    await _openKeypad(tester);
    await _typeKeys(tester, '31');
    await _toStep2(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.categoryId, isNull);
  });

  testWidgets('SMS row without a bank name shows Bank with the sender', (
    tester,
  ) async {
    await _pumpEdit(tester, _tx(1, TxType.expense, '50.00'));
    await tester.longPress(find.text('ACME-1'));
    await tester.pumpAndSettle();
    expect(_inSheet(find.byIcon(Icons.account_balance)), findsOneWidget);
    expect(_inSheet(find.text('ACME-1')), findsOneWidget);
    expect(find.text('Bank'), findsNothing);
  });

  testWidgets('an amount-only edit keeps the category', (tester) async {
    final repo = await _openSheet(tester, categorized());
    await _openKeypad(tester);
    await _typeKeys(tester, '31');
    await _toStep2(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.amount, '31');
    expect(repo.calls.single.categoryId, 5);
  });

  testWidgets('saving while categories are still loading preserves the '
      'category', (tester) async {
    final repo = _RecordingRepo();
    final never = Completer<List<Category>>();
    await _pumpOne(
      tester,
      categorized(),
      overrides: [
        financeRepositoryProvider.overrideWithValue(repo),
        categoriesProvider.overrideWith((ref) => never.future),
      ],
    );
    await tester.longPress(find.text('ACME'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Currently:'), findsNothing);
    await _openKeypad(tester);
    await _typeKeys(tester, '31');
    // The loading spinner never settles, so pump a fixed duration.
    final next = find.widgetWithText(FilledButton, 'Select Category →');
    await tester.ensureVisible(next);
    await tester.pump();
    await tester.tap(next);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.categoryId, 5);
  });

  testWidgets('hint banner uses the new copy', (tester) async {
    await _pump(tester);
    expect(
      find.text('Tip: long-press a transaction to categorize or edit it.'),
      findsOneWidget,
    );
  });

  testWidgets('+ New creates a category and selects it', (tester) async {
    final repo = await _pumpEdit(tester, _tx(1, TxType.expense, '50.00'));
    await tester.longPress(find.text('ACME-1'));
    await tester.pumpAndSettle();
    await _toStep2(tester);

    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Travel');
    await tester.tap(find.widgetWithText(FilledButton, 'Save').last);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.categoryId, 99);
  });

  testWidgets('saving while categories reload keeps a just-created category', (
    tester,
  ) async {
    final repo = _RecordingRepo();
    final cats = [_food, _fun];
    final reload = Completer<List<Category>>();
    var loads = 0;
    await _pumpOne(
      tester,
      _tx(1, TxType.expense, '50.00'),
      overrides: [
        financeRepositoryProvider.overrideWithValue(repo),
        categoriesRepositoryProvider.overrideWithValue(
          _FakeCategoriesRepo(cats),
        ),
        // The first load answers; the reload after "+ New" is still running.
        categoriesProvider.overrideWith(
          (ref) => loads++ == 0 ? Future.value(List.of(cats)) : reload.future,
        ),
      ],
    );
    await tester.longPress(find.text('ACME-1'));
    await tester.pumpAndSettle();
    await _toStep2(tester);

    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Travel');
    await tester.tap(find.widgetWithText(FilledButton, 'Save').last);
    await tester.pumpAndSettle();
    expect(loads, 2);

    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    // A dropped category would equal the row's own (none): no write at all.
    expect(repo.calls.map((c) => c.categoryId), [99]);
  });

  testWidgets('shows totals and a color-coded row', (tester) async {
    await _pump(tester);

    // Income/Expense totals (the value is unique; the labels also appear in the
    // type-filter chips, so assert on the amounts).
    expect(find.text('900.00 BDT'), findsOneWidget);
    expect(find.text('300.00 BDT'), findsOneWidget);
    expect(find.text('ACME-1'), findsOneWidget);
    expect(find.text('−50.00 BDT'), findsOneWidget); // expense sign
  });

  testWidgets('row shows the date and time, with the year for a past year', (
    tester,
  ) async {
    // The flat (amount-sorted) list shows full dates.
    await _pump(tester, prefsSeed: {'tx_sort': 'amount-desc'});
    // _tx(1, ...) is dated 2 Jan 2025 00:00 local: a past year, so the year
    // is shown.
    expect(find.text('2 Jan 2025 · 12:00 AM'), findsOneWidget);
  });

  testWidgets('tapping a row reveals the backing message', (tester) async {
    await _pump(tester);

    expect(find.text('SMS body for 101'), findsNothing);
    await tester.tap(find.text('ACME-1'));
    await tester.pumpAndSettle();
    expect(find.text('SMS body for 101'), findsOneWidget);
  });

  testWidgets('the message text shows on the first frame, no skeleton', (
    tester,
  ) async {
    await _pump(tester);

    await tester.tap(find.text('ACME-1'));
    await tester.pump();
    expect(find.text('SMS body for 101'), findsOneWidget);
    expect(find.byType(MessageLinesSkeleton), findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('hidden balances leave amounts and messages visible', (
    tester,
  ) async {
    await _pump(tester, hidden: true);

    expect(find.text('900.00 BDT'), findsOneWidget);
    expect(find.text('300.00 BDT'), findsOneWidget);
    expect(find.text('−50.00 BDT'), findsOneWidget);
    expect(find.text('**** BDT'), findsNothing);

    await tester.tap(find.text('ACME-1'));
    await tester.pumpAndSettle();
    expect(find.text('SMS body for 101'), findsOneWidget);
  });

  testWidgets('paginates when there is more than one page', (tester) async {
    await _pump(tester);

    expect(find.text('Page 1 of 3'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    expect(find.text('Page 2 of 3'), findsOneWidget);
  });

  testWidgets('long-press opens the edit sheet with amount and type', (
    tester,
  ) async {
    await _pump(tester);
    await tester.longPress(find.text('ACME-1'));
    await tester.pumpAndSettle();

    // Amount field prefilled with the current amount.
    expect(_inSheet(find.text('50')), findsOneWidget);
    // All three type options offered as segments.
    expect(find.text('Income'), findsWidgets);
    expect(find.text('Expense'), findsWidgets);
    expect(find.text('Transfer'), findsWidgets);
    // Read-only bank shown.
    expect(find.textContaining('ACME-1'), findsWidgets);
    // An SMS expense continues to the category step.
    expect(find.text('Select Category →'), findsOneWidget);
  });

  testWidgets(
    'manual row shows a pencil icon (no Manual badge) and does not expand',
    (tester) async {
      await _pumpManual(tester);
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
      expect(find.text('Manual'), findsNothing);

      // Tapping must not reveal a backing SMS (there is none).
      await tester.tap(find.text('Manual Bank'));
      await tester.pumpAndSettle();
      expect(find.textContaining('SMS body'), findsNothing);
    },
  );

  TransactionItem row({
    int? messageId = 101,
    String? bankAccountType,
    TxType type = TxType.expense,
    int? pairedWithId,
    int? billId,
    bool category = false,
    String? note,
  }) => TransactionItem(
    id: 1,
    messageId: messageId,
    bankAccountType: bankAccountType,
    sender: messageId == null ? '' : 'ACME',
    normalizedAmount: '30.00',
    normalizedCurrency: 'BDT',
    type: type,
    date: DateTime(2026, 1, 1),
    pairedWithId: pairedWithId,
    billId: billId,
    note: note,
    categoryId: category ? 5 : null,
    categoryName: category ? 'Food' : null,
    categoryArgb: category ? 0xFFE64A19 : null,
    categoryIcon: category ? 'restaurant' : null,
  );

  Finder under(String key, IconData icon) => find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byIcon(icon),
  );

  testWidgets('categorized SMS row leads with its category icon and shows no '
      'category text', (tester) async {
    await _pumpOne(tester, row(category: true));
    expect(under('tx-leading', Icons.restaurant_outlined), findsOneWidget);
    expect(find.text('Food'), findsNothing);
    expect(find.byType(FinanceBadge), findsNothing);
  });

  testWidgets('uncategorized rows lead with their source icon', (tester) async {
    await _pumpOne(tester, row(bankAccountType: 'credit'));
    expect(under('tx-leading', Icons.credit_card_outlined), findsOneWidget);

    await _pumpOne(tester, row());
    expect(under('tx-leading', Icons.account_balance_outlined), findsOneWidget);

    await _pumpOne(tester, row(messageId: null));
    expect(under('tx-leading', Icons.edit_outlined), findsOneWidget);
  });

  testWidgets('categorized credit/manual rows show those icons on line two', (
    tester,
  ) async {
    await _pumpOne(tester, row(category: true, bankAccountType: 'credit'));
    expect(under('tx-meta', Icons.credit_card_outlined), findsOneWidget);
    expect(under('tx-meta', Icons.edit_outlined), findsNothing);

    await _pumpOne(tester, row(category: true, messageId: null));
    expect(under('tx-meta', Icons.edit_outlined), findsOneWidget);
    expect(under('tx-meta', Icons.credit_card_outlined), findsNothing);

    await _pumpOne(tester, row());
    expect(under('tx-meta', Icons.account_balance_outlined), findsNothing);
    expect(under('tx-meta', Icons.edit_outlined), findsNothing);
  });

  testWidgets('transfer row shows the transfer badge', (tester) async {
    await _pumpOne(tester, row(type: TxType.transfer));
    expect(under('tx-badge', Icons.sync_alt), findsOneWidget);
    expect(under('tx-badge', Icons.link), findsNothing);
    expect(find.byType(FinanceBadge), findsNothing);

    await _pumpOne(tester, row());
    expect(find.byKey(const ValueKey('tx-badge')), findsNothing);
  });

  testWidgets('paired row shows the link badge, not the transfer one', (
    tester,
  ) async {
    await _pumpOne(tester, row(type: TxType.transfer, pairedWithId: 2));
    expect(under('tx-badge', Icons.link), findsOneWidget);
    expect(under('tx-badge', Icons.sync_alt), findsNothing);
  });

  testWidgets('bill-linked paired row shows both the link badge and the '
      'receipt on line two', (tester) async {
    await _pumpOne(tester, row(pairedWithId: 2, billId: 9));
    expect(under('tx-badge', Icons.link), findsOneWidget);
    expect(under('tx-meta', Icons.receipt_long_outlined), findsOneWidget);
    expect(under('tx-badge', Icons.receipt_long_outlined), findsNothing);
  });

  TransactionItem smsWithNote([String? note]) => TransactionItem(
    id: 1,
    messageId: 101,
    sender: 'EBL',
    normalizedAmount: '30.00',
    normalizedCurrency: 'BDT',
    type: TxType.income,
    date: DateTime(2026, 1, 1),
    note: note,
  );

  testWidgets('edit sheet shows an editable note prefilled for an SMS row', (
    tester,
  ) async {
    await _pumpEdit(tester, smsWithNote('Rent'));
    await tester.longPress(find.text('Rent'));
    await tester.pumpAndSettle();
    await _openNote(tester);
    final field = tester.widget<TextField>(_noteField());
    expect(field.controller!.text, 'Rent');
    expect(field.maxLength, kNoteMaxLength);
    expect(_inSheet(find.byIcon(Icons.account_balance)), findsOneWidget);
  });

  testWidgets('saving a new note on an SMS row writes it', (tester) async {
    final repo = await _pumpEdit(tester, smsWithNote());
    await tester.longPress(find.text('EBL'));
    await tester.pumpAndSettle();
    await _enterNote(tester, '  Hotel deposit ');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.note, 'Hotel deposit');
  });

  testWidgets('clearing the note saves null', (tester) async {
    final repo = await _pumpEdit(tester, smsWithNote('Rent'));
    await tester.longPress(find.text('Rent'));
    await tester.pumpAndSettle();
    await _enterNote(tester, '   ');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.note, isNull);
  });

  testWidgets('a note-only change is saved', (tester) async {
    final repo = await _pumpEdit(tester, smsWithNote('Rent'));
    await tester.longPress(find.text('Rent'));
    await tester.pumpAndSettle();
    await _enterNote(tester, 'Rent Jan');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.note, 'Rent Jan');
    expect(repo.calls.single.amount, '30.00');
  });

  testWidgets('an unchanged edit writes nothing', (tester) async {
    final repo = await _pumpEdit(tester, smsWithNote('Rent'));
    await tester.longPress(find.text('Rent'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.calls, isEmpty);
  });

  testWidgets('an SMS row with a note is titled by it and shows the sender '
      'on line two', (tester) async {
    await _pumpOne(tester, smsWithNote('Hotel deposit'));
    expect(find.text('Hotel deposit'), findsOneWidget);
    final meta = find.descendant(
      of: find.byKey(const ValueKey('tx-meta')),
      matching: find.textContaining('EBL · '),
    );
    expect(meta, findsOneWidget);
  });

  testWidgets('bank-less manual row is titled by its note', (tester) async {
    await _pumpOne(
      tester,
      TransactionItem(
        id: 1,
        messageId: null,
        sender: '',
        normalizedAmount: '30.00',
        normalizedCurrency: 'BDT',
        type: TxType.expense,
        date: DateTime(2026, 1, 1),
        note: 'Lunch with Sam',
      ),
    );
    expect(find.text('Lunch with Sam'), findsOneWidget);
  });

  testWidgets('bank-less manual row without a note is titled by its '
      'category', (tester) async {
    await _pumpOne(tester, row(messageId: null, category: true));
    expect(find.text('Food'), findsOneWidget);
  });

  testWidgets('a row whose SMS is missing does not expand to an empty panel', (
    tester,
  ) async {
    // Linked to a message id with no SMS row behind it (e.g. a restore
    // mismatch): nothing to reveal, so the row must not open.
    await _pumpOne(
      tester,
      TransactionItem(
        id: 1,
        messageId: 999,
        sender: 'Orphan Bank',
        normalizedAmount: '30.00',
        normalizedCurrency: 'BDT',
        type: TxType.expense,
        date: DateTime(2026, 1, 1),
      ),
    );
    await tester.tap(find.text('Orphan Bank'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(ExpandReveal)).height, 0);
  });

  testWidgets('shows the one-time long-press hint until dismissed', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.textContaining('long-press a transaction'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    expect(find.textContaining('long-press a transaction'), findsNothing);
  });

  testWidgets('does not show the hint once it has been seen', (tester) async {
    await _pump(tester, prefsSeed: const {'tx_type_hint_seen': true});
    expect(find.textContaining('long-press a transaction'), findsNothing);
  });

  testWidgets('restores persisted filters on load', (tester) async {
    await _pump(
      tester,
      prefsSeed: const {
        'tx_range': 'last_3_months',
        'tx_sort': 'amount-desc',
        'tx_types': 'income',
      },
    );

    // The date-range selector and sort dropdown reflect the saved choices, and
    // a non-default state exposes the Reset affordance.
    expect(find.text('Last 3 months'), findsOneWidget);
    expect(find.text('Highest amount'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
  });

  testWidgets('a row reveals its message through ExpandReveal', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('ACME-1'));
    await tester.pumpAndSettle();
    expect(
      find.ancestor(
        of: find.text('SMS body for 101'),
        matching: find.byType(ExpandReveal),
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows the effective range under the title', (tester) async {
    await _pump(tester, prefsSeed: {'tx_range': 'last_7_days'});

    expect(
      find.text(formatDateRange(resolveDateRange(DateRangePreset.last7Days))!),
      findsOneWidget,
    );
  });

  testWidgets('all time shows no range line', (tester) async {
    await _pump(tester, prefsSeed: {'tx_range': 'all_time'});

    expect(find.byType(EffectiveRangeText), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(EffectiveRangeText),
        matching: find.byType(Text),
      ),
      findsNothing,
    );
  });

  testWidgets('sort pill opens a menu and applies the choice', (tester) async {
    await _pump(tester);

    expect(find.byType(DropdownButton<String>), findsNothing);
    await tester.tap(find.text('Newest first'));
    await tester.pumpAndSettle();
    for (final label in [
      'Newest first',
      'Oldest first',
      'Highest amount',
      'Lowest amount',
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    await tester.tap(find.text('Highest amount'));
    await tester.pumpAndSettle();

    expect(find.text('Highest amount'), findsOneWidget);
    expect(find.text('Newest first'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('tx_sort'), 'amount-desc');
  });

  testWidgets('reset restores the sort label and range line', (tester) async {
    await _pump(
      tester,
      prefsSeed: {'tx_sort': 'amount-asc', 'tx_range': 'last_7_days'},
    );
    expect(find.text('Lowest amount'), findsOneWidget);

    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();

    expect(find.text('Newest first'), findsOneWidget);
    expect(
      find.text(formatDateRange(resolveDateRange(DateRangePreset.thisMonth))!),
      findsOneWidget,
    );
  });

  testWidgets('long filter labels fit a 360dp-wide screen', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await _pump(
      tester,
      prefsSeed: {'tx_range': 'last_3_months', 'tx_sort': 'amount-desc'},
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Last 3 months'), findsOneWidget);
    expect(find.text('Highest amount'), findsOneWidget);
  });

  testWidgets('filter pills meet the tap-target guideline', (tester) async {
    // Hide the one-time tip: its dismiss button is a separate, pre-existing
    // compact control and not what this checks.
    await _pump(tester, prefsSeed: {'tx_type_hint_seen': true});

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  });

  testWidgets('date sort groups rows under day headers and rows show only '
      'the time', (tester) async {
    await _pumpPages(
      tester,
      (p) => _daysPage(p, {DateTime(2020, 3, 4): '-8910.31'}),
    );

    expect(find.text('Wednesday, Mar 4, 2020'), findsOneWidget);
    expect(find.text('Tuesday, Mar 3, 2020'), findsOneWidget);
    expect(find.byType(DayHeader), findsNWidgets(2));
    expect(find.textContaining('8,910.31', findRichText: true), findsOneWidget);
    expect(find.text('4:23 PM'), findsOneWidget);
    expect(find.text('9:05 AM'), findsOneWidget);
    expect(find.textContaining('Mar 4, 2020 ·'), findsNothing);
  });

  testWidgets('amount sort shows a flat list with dates and no headers', (
    tester,
  ) async {
    await _pumpPages(
      tester,
      (p) => _daysPage(p, {DateTime(2020, 3, 4): '-8910.31'}),
      sort: 'amount-desc',
    );

    expect(find.byType(DayHeader), findsNothing);
    expect(find.text('4:23 PM'), findsNothing);
    expect(
      find.text(dateTimeLabel(DateTime(2020, 3, 4, 16, 23))),
      findsOneWidget,
    );
  });

  testWidgets('rows have no dividers', (tester) async {
    await _pumpPages(tester, (p) => _daysPage(p, const {}));

    expect(find.byType(TransactionRow), findsNWidgets(3));
    expect(find.byType(Divider), findsNothing);
  });

  testWidgets('a day continuing on the next page repeats its header with '
      'the same net', (tester) async {
    await _pumpPages(
      tester,
      (p) => _daysPage(p, {DateTime(2020, 3, 4): '-8910.31'}),
    );
    expect(find.text('Wednesday, Mar 4, 2020'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();

    expect(find.text('Wednesday, Mar 4, 2020'), findsOneWidget);
    expect(find.textContaining('8,910.31', findRichText: true), findsOneWidget);
  });

  testWidgets('adopts the page the repository clamped to', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final asked = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(
            SettingsRepository(prefs),
          ),
          overrideBalanceHidden(false),
          currencyProvider.overrideWith(
            (ref) async => const CachedResult(data: 'BDT'),
          ),
          transactionsProvider.overrideWith((ref, query) async {
            asked.add(query.page);
            // The repository only has page 1 left: it clamps and says so.
            return CachedResult(data: _page(1));
          }),
        ],
        child: MaterialApp(
          theme: AppTheme.theme,
          home: const Scaffold(
            body: SingleChildScrollView(child: TransactionsSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();

    expect(asked, [1, 2, 1]);
  });

  group('edit keypad', () {
    TransactionItem income(String amount) => TransactionItem(
      id: 1,
      messageId: 101,
      sender: 'EBL',
      normalizedAmount: amount,
      normalizedCurrency: 'BDT',
      type: TxType.income,
      date: DateTime(2026, 1, 1),
    );

    /// [text] in the amount readout (keypad keys carry digit labels too).
    Finder shown(String text) => find.descendant(
      of: find.byType(AmountDisplay),
      matching: find.text(text),
    );

    Future<_RecordingRepo> openCategorized(WidgetTester tester) async {
      final repo = await _pumpEdit(tester, categorized());
      await tester.longPress(find.text('ACME'));
      await tester.pumpAndSettle();
      return repo;
    }

    testWidgets('the type toggle spans the sheet width', (tester) async {
      await openCategorized(tester);
      expect(
        tester.getSize(find.byType(SegmentedButton<TxType>)).width,
        tester
            .getSize(find.widgetWithText(FilledButton, 'Select Category →'))
            .width,
      );
    });

    testWidgets('the first digit replaces the saved amount', (tester) async {
      await openCategorized(tester);
      await _openKeypad(tester);
      await _typeKeys(tester, '4');
      expect(shown('4'), findsOneWidget);
      expect(shown('30'), findsNothing);
    });

    testWidgets('the first operator continues from the saved amount', (
      tester,
    ) async {
      final repo = await openCategorized(tester);
      await _openKeypad(tester);
      await _typeKeys(tester, '+5');
      expect(_inSheet(find.text('30 + 5')), findsOneWidget);
      expect(_inSheet(find.text('35')), findsOneWidget);
      await _toStep2(tester);
      await _tapButton(tester, 'Save');
      expect(find.byType(EditTransactionSheet), findsNothing);
      expect(repo.calls.single.amount, '35');
    });

    testWidgets('the first backspace edits the saved amount', (tester) async {
      await openCategorized(tester);
      await _openKeypad(tester);
      await _typeKeys(tester, '<');
      expect(shown('3'), findsOneWidget);
    });

    testWidgets('typing back the same number writes nothing', (tester) async {
      final repo = await _pumpEdit(tester, income('30.00'));
      await tester.longPress(find.text('EBL'));
      await tester.pumpAndSettle();
      await _openKeypad(tester);
      await _typeKeys(tester, '<0');
      await _tapButton(tester, 'Save');
      expect(find.byType(EditTransactionSheet), findsNothing);
      expect(repo.calls, isEmpty);
    });

    testWidgets('an odd stored amount is shown rounded and kept verbatim '
        'when untouched', (tester) async {
      final repo = await _pumpEdit(tester, income('1234.567'));
      await tester.longPress(find.text('EBL'));
      await tester.pumpAndSettle();
      expect(_inSheet(find.text('1,234.57')), findsOneWidget);
      await _tapButton(tester, 'Save');
      expect(find.byType(EditTransactionSheet), findsNothing);
      expect(repo.calls, isEmpty);
    });

    testWidgets('an unparsable stored amount can still be saved untouched', (
      tester,
    ) async {
      await _pumpEdit(tester, income('abc'));
      await tester.longPress(find.text('EBL'));
      await tester.pumpAndSettle();
      expect(_button(tester, 'Save').onPressed, isNotNull);
    });

    testWidgets('a huge typed amount does not crash and cannot be saved', (
      tester,
    ) async {
      await openCategorized(tester);
      await _openKeypad(tester);
      await _typeKeys(tester, '9' * 24);
      expect(tester.takeException(), isNull);
      expect(_button(tester, 'Select Category →').onPressed, isNull);
    });

    testWidgets('a negative stored amount opens without crashing and is kept '
        'when untouched', (tester) async {
      final repo = await _pumpEdit(tester, income('-50'));
      await tester.longPress(find.text('EBL'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _tapButton(tester, 'Save');
      expect(find.byType(EditTransactionSheet), findsNothing);
      expect(repo.calls, isEmpty);
    });

    testWidgets('the Currently row hides while the keypad is open', (
      tester,
    ) async {
      await openCategorized(tester);
      expect(find.text('Currently: Food'), findsOneWidget);
      await _openKeypad(tester);
      expect(find.textContaining('Currently:'), findsNothing);
      expect(find.byType(AmountKeypad), findsOneWidget);
    });

    testWidgets('leaving note mode returns to the card until the keypad was '
        'opened, then to the keypad', (tester) async {
      await openCategorized(tester);
      await _openNote(tester);
      expect(_noteField(), findsOneWidget);
      expect(find.byType(AmountKeypad), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Tap to change amount'), findsOneWidget);
      expect(find.byType(AmountKeypad), findsNothing);

      await _openKeypad(tester);
      await _openNote(tester);
      expect(find.byType(AmountKeypad), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byType(AmountKeypad), findsOneWidget);
    });

    testWidgets('tapping the amount in note mode opens the keypad', (
      tester,
    ) async {
      await openCategorized(tester);
      await _openNote(tester);
      expect(find.text('Tap to change amount'), findsNothing);
      await tester.tap(find.byType(AmountDisplay));
      await tester.pumpAndSettle();
      expect(find.byType(AmountKeypad), findsOneWidget);
      expect(_noteField(), findsNothing);
    });

    testWidgets('replace applies only once, even across step changes', (
      tester,
    ) async {
      await openCategorized(tester);
      await _openKeypad(tester);
      await _typeKeys(tester, '4');
      await _toStep2(tester);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(AmountKeypad), findsOneWidget);
      await _typeKeys(tester, '2');
      expect(shown('42'), findsOneWidget);
    });
  });

  group('edit day', () {
    final day = DateTime(2026, 1, 1, 14, 5);
    final picked = DateTime(2026, 1, 15, 14, 5);

    TransactionItem manual({TxType type = TxType.income}) => TransactionItem(
      id: 1,
      messageId: null,
      sender: '',
      normalizedAmount: '30.00',
      normalizedCurrency: 'BDT',
      type: type,
      date: day,
      note: 'Lunch',
    );

    Future<_RecordingRepo> openManual(
      WidgetTester tester, {
      TxType type = TxType.income,
    }) async {
      final repo = await _pumpEdit(tester, manual(type: type));
      await tester.longPress(find.text('Lunch'));
      await tester.pumpAndSettle();
      return repo;
    }

    Future<void> pickDay(WidgetTester tester, String dayOfMonth) async {
      await tester.tap(_inSheet(find.byType(DatePill)));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.text(dayOfMonth),
        ),
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    testWidgets('manual row: picking a new day saves it with the time kept', (
      tester,
    ) async {
      final repo = await openManual(tester);
      await pickDay(tester, '15');
      expect(_inSheet(find.text(dateLabel(picked))), findsOneWidget);
      await _tapButton(tester, 'Save');
      expect(repo.calls.single.date, picked);
    });

    testWidgets('manual row: saving without touching the day makes no update', (
      tester,
    ) async {
      final repo = await openManual(tester);
      await _tapButton(tester, 'Save');
      expect(repo.calls, isEmpty);
    });

    testWidgets('manual row: re-picking the same day makes no update', (
      tester,
    ) async {
      final precise = DateTime(2026, 1, 1, 14, 5, 33, 120);
      final repo = await _pumpEdit(
        tester,
        TransactionItem(
          id: 1,
          messageId: null,
          sender: '',
          normalizedAmount: '30.00',
          normalizedCurrency: 'BDT',
          type: TxType.income,
          date: precise,
          note: 'Lunch',
        ),
      );
      await tester.longPress(find.text('Lunch'));
      await tester.pumpAndSettle();
      await pickDay(tester, '1');
      await _tapButton(tester, 'Save');
      expect(repo.calls, isEmpty);
    });

    testWidgets('SMS row shows its day greyed out and saves it unchanged', (
      tester,
    ) async {
      final repo = await _pumpEdit(tester, categorized());
      await tester.longPress(find.text('ACME'));
      await tester.pumpAndSettle();
      final pill = tester.widget<DatePill>(_inSheet(find.byType(DatePill)));
      expect(pill.onChanged, isNull);
      expect(pill.date, DateTime(2026, 1, 1));
      expect(_inSheet(find.byIcon(Icons.lock_outline)), findsNothing);
      expect(_inSheet(find.byIcon(Icons.lock)), findsNothing);

      await _openKeypad(tester);
      await _typeKeys(tester, '45');
      await _toStep2(tester);
      await _tapButton(tester, 'Save');
      expect(repo.calls.single.date, DateTime(2026, 1, 1));
    });

    testWidgets('step 2 title shows the picked day', (tester) async {
      await openManual(tester, type: TxType.expense);
      await pickDay(tester, '15');
      await _toStep2(tester);
      expect(find.textContaining(dateLabel(picked)), findsWidgets);
      expect(
        find.textContaining('Expense · ').evaluate().single.widget,
        isA<Text>().having((t) => t.data, 'data', contains(dateLabel(picked))),
      );
    });

    testWidgets('note mode hides the date pill and keeps the picked day', (
      tester,
    ) async {
      await openManual(tester);
      await pickDay(tester, '15');
      await _openNote(tester);
      expect(_inSheet(find.byType(DatePill)), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(_inSheet(find.text(dateLabel(picked))), findsOneWidget);
    });
  });
}
