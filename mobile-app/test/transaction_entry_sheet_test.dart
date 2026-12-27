import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/categories_repository.dart';
import 'package:pawlet/data/finance_repository.dart';
import 'package:pawlet/models/finance/category.dart';
import 'package:pawlet/models/finance/transaction.dart';
import 'package:pawlet/state/finance_providers.dart';
import 'package:pawlet/state/providers.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/widgets/finance/amount_display.dart';
import 'package:pawlet/ui/widgets/finance/amount_keypad.dart';
import 'package:pawlet/ui/widgets/finance/note_pill.dart';
import 'package:pawlet/ui/widgets/finance/transaction_entry_sheet.dart';
import 'package:pawlet/theme/category_palette.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Call {
  _Call(this.amount, this.type, this.categoryId, this.note);
  final String amount;
  final TxType type;
  final int? categoryId;
  final String? note;
}

/// Records manual inserts; optionally fails them. Other members throw.
/// Category repo whose insert appends to the shared list the provider reads.
class _FakeCategoriesRepo implements CategoriesRepository {
  _FakeCategoriesRepo(this.onInsert);
  final Category Function(String name) onInsert;

  @override
  Future<int> suggestColor() async => 0xFFEED49F;

  @override
  Future<Category> insert({
    required String name,
    required int argb,
    String iconKey = kFallbackCategoryIcon,
  }) async => onInsert(name);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

class _FakeRepo implements FinanceRepository {
  _FakeRepo({this.fail = false});
  final bool fail;
  final calls = <_Call>[];

  @override
  Future<int> insertManualTransaction({
    required String amount,
    required TxType type,
    required DateTime date,
    int? categoryId,
    String? note,
    String? currency,
  }) async {
    if (fail) throw Exception('disk full');
    calls.add(_Call(amount, type, categoryId, note));
    return 1;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

void main() {
  const food = Category(id: 1, name: 'Food', argb: 0xFFEED49F, sortOrder: 1);
  const fuel = Category(id: 2, name: 'Fuel', argb: 0xFFA6DA95, sortOrder: 2);

  late SharedPreferences prefs;
  late ProviderContainer container;
  var currentCats = <Category>[food, fuel];

  Future<void> openSheet(
    WidgetTester tester, {
    required _FakeRepo repo,
    List<Override> extra = const [],
  }) async {
    final overrides = <Override>[
      sharedPreferencesProvider.overrideWithValue(prefs),
      ...extra,
      financeRepositoryProvider.overrideWithValue(repo),
      categoriesProvider.overrideWith((ref) async => currentCats),
    ];
    container = ProviderContainer(overrides: overrides);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showAddTransactionSheet(context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    currentCats = [food, fuel];
  });

  Finder button(String label) => find.widgetWithText(FilledButton, label);

  /// Taps keypad keys; `<` is backspace.
  Future<void> typeAmount(WidgetTester tester, String keys) async {
    for (final c in keys.split('')) {
      final id = c == '<' ? 'back' : c;
      await tester.tap(find.byKey(ValueKey('amount-key-$id')));
    }
    await tester.pump();
  }

  Finder noteField() => find.widgetWithText(TextField, 'Note (optional)');

  Future<void> openNote(WidgetTester tester) async {
    await tester.tap(find.byType(NotePill));
    await tester.pumpAndSettle();
  }

  /// Opens note mode, types [text] and leaves with the keyboard's done key.
  Future<void> enterNote(WidgetTester tester, String text) async {
    await openNote(tester);
    await tester.enterText(noteField(), text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  Future<void> toStepTwo(WidgetTester tester) async {
    await typeAmount(tester, '450');
    await tester.tap(button('Select Category →'));
    await tester.pumpAndSettle();
  }

  testWidgets('step 1 shows Income/Expense, keypad, date and note pills, CTA', (
    tester,
  ) async {
    await openSheet(tester, repo: _FakeRepo());
    expect(find.text('Income'), findsOneWidget);
    expect(find.text('Expense'), findsOneWidget);
    expect(find.text('Transfer'), findsNothing);
    expect(find.byType(AmountKeypad), findsOneWidget);
    expect(find.text('Add note'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Change date'), findsNothing);
    expect(find.widgetWithText(TextField, 'Amount'), findsNothing);
    expect(button('Select Category →'), findsOneWidget);
  });

  testWidgets('the Income/Expense toggle spans the sheet width', (
    tester,
  ) async {
    await openSheet(tester, repo: _FakeRepo());
    expect(
      tester.getSize(find.byType(SegmentedButton<TxType>)).width,
      tester.getSize(button('Select Category →')).width,
    );
  });

  testWidgets('the sheet does not grow when an operator is typed', (
    tester,
  ) async {
    await openSheet(tester, repo: _FakeRepo());
    await typeAmount(tester, '60');
    final top = tester.getTopLeft(find.text('Add transaction')).dy;
    await typeAmount(tester, '+');
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Add transaction')).dy, top);
  });

  testWidgets('opens without raising the keyboard', (tester) async {
    await openSheet(tester, repo: _FakeRepo());
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('Select Category is disabled until amount is valid', (
    tester,
  ) async {
    await openSheet(tester, repo: _FakeRepo());
    FilledButton cta() => tester.widget(button('Select Category →'));
    expect(cta().onPressed, isNull);
    await typeAmount(tester, '0');
    expect(cta().onPressed, isNull);
    await typeAmount(tester, '<12.5');
    expect(cta().onPressed, isNotNull);
    await typeAmount(tester, '<<<<5-9'); // negative
    expect(cta().onPressed, isNull);
    await typeAmount(tester, '<<<5/0'); // division by zero
    expect(cta().onPressed, isNull);
  });

  testWidgets(
    'shows the expression with its live result and saves the result',
    (tester) async {
      final repo = _FakeRepo();
      await openSheet(tester, repo: repo);
      await tester.tap(find.text('Income'));
      await tester.pump();
      await typeAmount(tester, '60*2');
      expect(find.text('60 × 2'), findsOneWidget);
      expect(find.text('120'), findsOneWidget);
      await tester.tap(button('Add Transaction'));
      await tester.pumpAndSettle();
      expect(repo.calls.single.amount, '120');
    },
  );

  testWidgets('a huge amount does not crash and cannot be saved', (
    tester,
  ) async {
    await openSheet(tester, repo: _FakeRepo());
    await typeAmount(tester, '9' * 24);
    expect(tester.takeException(), isNull);
    expect(
      tester.widget<FilledButton>(button('Select Category →')).onPressed,
      isNull,
    );
    await openNote(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a decimal sum saves exactly', (tester) async {
    final repo = _FakeRepo();
    await openSheet(tester, repo: repo);
    await tester.tap(find.text('Income'));
    await tester.pump();
    await typeAmount(tester, '0.1+0.2');
    await tester.tap(button('Add Transaction'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.amount, '0.3');
  });

  testWidgets('note mode swaps the keypad for the keyboard and back', (
    tester,
  ) async {
    await openSheet(tester, repo: _FakeRepo());
    await openNote(tester);
    expect(find.byType(AmountKeypad), findsNothing);
    expect(noteField(), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(noteField(), 'lunch');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(AmountKeypad), findsOneWidget);
    expect(noteField(), findsNothing);
    expect(
      find.descendant(of: find.byType(NotePill), matching: find.text('lunch')),
      findsOneWidget,
    );
  });

  testWidgets('note mode keeps the same amount readout as the keypad screen', (
    tester,
  ) async {
    await openSheet(tester, repo: _FakeRepo());
    await typeAmount(tester, '60*2');
    final height = tester.getSize(find.byType(AmountDisplay)).height;
    await openNote(tester);
    expect(find.byType(AmountDisplay), findsOneWidget);
    expect(find.text('60 × 2'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
    expect(tester.getSize(find.byType(AmountDisplay)).height, height);
  });

  testWidgets('tapping the amount leaves note mode', (tester) async {
    await openSheet(tester, repo: _FakeRepo());
    await typeAmount(tester, '60*2');
    await openNote(tester);
    await tester.tap(
      find
          .ancestor(
            of: find.byType(AmountDisplay),
            matching: find.byType(InkWell),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.byType(AmountKeypad), findsOneWidget);
    expect(noteField(), findsNothing);
  });

  testWidgets('step 2 header shows the result', (tester) async {
    await openSheet(tester, repo: _FakeRepo());
    await typeAmount(tester, '60*2');
    await tester.tap(button('Select Category →'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Expense · 120.00 BDT · Today'), findsOneWidget);
  });

  testWidgets('income saves directly with no category and no transfer switch', (
    tester,
  ) async {
    final repo = _FakeRepo();
    await openSheet(tester, repo: repo);
    await tester.tap(find.text('Income'));
    await tester.pump();
    await typeAmount(tester, '100');
    expect(find.text('Mark as transfer'), findsNothing);
    expect(find.byType(Switch), findsNothing);
    await tester.tap(button('Add Transaction'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.type, TxType.income);
    expect(repo.calls.single.categoryId, isNull);
    expect(find.text('Add transaction'), findsNothing); // sheet closed
  });

  testWidgets('expense goes to step 2; Add is disabled until a pick', (
    tester,
  ) async {
    final repo = _FakeRepo();
    await openSheet(tester, repo: repo);
    await toStepTwo(tester);
    expect(find.textContaining('Expense · 450.00 BDT · Today'), findsOneWidget);
    FilledButton add() => tester.widget(button('Add Transaction'));
    expect(add().onPressed, isNull);
    await tester.tap(find.text('Fuel'));
    await tester.pump();
    expect(add().onPressed, isNotNull);
    await tester.tap(button('Add Transaction'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.type, TxType.expense);
    expect(repo.calls.single.categoryId, 2);
  });

  testWidgets('back from step 2 keeps amount and note', (tester) async {
    await openSheet(tester, repo: _FakeRepo());
    await enterNote(tester, 'lunch');
    await toStepTwo(tester);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('450'), findsOneWidget);
    expect(find.text('lunch'), findsOneWidget);
  });

  testWidgets('transfer switch saves a transfer and is remembered', (
    tester,
  ) async {
    final repo = _FakeRepo();
    await openSheet(tester, repo: repo);
    await toStepTwo(tester);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    await tester.tap(find.text('Food'));
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.tap(button('Add Transaction'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.type, TxType.transfer);
    expect(repo.calls.single.categoryId, 1);
    expect(prefs.getBool('manual_transfer_default'), isTrue);

    // Reopen against a fresh container: only the stored pref carries over.
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await openSheet(tester, repo: repo);
    await toStepTwo(tester);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
  });

  testWidgets('note longer than 100 chars cannot be entered', (tester) async {
    await openSheet(tester, repo: _FakeRepo());
    await openNote(tester);
    await tester.enterText(noteField(), 'a' * 120);
    await tester.pump();
    expect(find.text('100/100'), findsOneWidget);
  });

  testWidgets('blank note is sent as null', (tester) async {
    final repo = _FakeRepo();
    await openSheet(tester, repo: repo);
    await tester.tap(find.text('Income'));
    await tester.pump();
    await enterNote(tester, '   ');
    await typeAmount(tester, '5');
    await tester.tap(button('Add Transaction'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.note, isNull);
  });

  testWidgets('selected category missing from list renders no selection', (
    tester,
  ) async {
    final repo = _FakeRepo();
    await openSheet(tester, repo: repo);
    await toStepTwo(tester);
    await tester.tap(find.text('Fuel'));
    await tester.pump();
    expect(
      tester.widget<FilledButton>(button('Add Transaction')).onPressed,
      isNotNull,
    );

    // The category is deleted while step 2 is open.
    currentCats = [food];
    container.invalidate(categoriesProvider);
    await tester.pumpAndSettle();
    expect(find.text('Fuel'), findsNothing);
    expect(
      tester.widget<FilledButton>(button('Add Transaction')).onPressed,
      isNull,
    );
  });

  testWidgets('a failed insert shows an error and keeps the sheet open', (
    tester,
  ) async {
    await openSheet(tester, repo: _FakeRepo(fail: true));
    await tester.tap(find.text('Income'));
    await tester.pump();
    await typeAmount(tester, '10');
    await tester.tap(button('Add Transaction'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not add transaction'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(button('Add Transaction')).onPressed,
      isNotNull,
    );
  });

  testWidgets('+ New category comes back selected in step 2', (tester) async {
    final repo = _FakeRepo();
    await openSheet(
      tester,
      repo: repo,
      extra: [
        categoriesRepositoryProvider.overrideWithValue(
          _FakeCategoriesRepo((name) {
            final c = Category(
              id: 9,
              name: name,
              argb: 0xFFEED49F,
              sortOrder: 9,
            );
            currentCats = [...currentCats, c];
            return c;
          }),
        ),
      ],
    );
    await toStepTwo(tester);
    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Pets');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(button('Add Transaction')).onPressed,
      isNotNull,
    );
    await tester.tap(button('Add Transaction'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.categoryId, 9);
  });

  testWidgets('step 2 does not overflow on a small screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await openSheet(tester, repo: _FakeRepo());
    await typeAmount(tester, '450');
    await tester.ensureVisible(button('Select Category →'));
    await tester.tap(button('Select Category →'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Step 2 scrolls, so the switch and button stay reachable.
    await tester.ensureVisible(button('Add Transaction'));
    expect(find.text('Mark as transfer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('step 1 with the keypad does not overflow on a small screen '
      'with large text', (tester) async {
    tester.view.physicalSize = const Size(360, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await openSheet(tester, repo: _FakeRepo());
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(button('Select Category →'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
