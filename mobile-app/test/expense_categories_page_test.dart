import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/categories_repository.dart';
import 'package:pawlet/models/finance/category.dart';
import 'package:pawlet/state/providers.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/settings/expense_categories_page.dart';

class _FakeRepo implements CategoriesRepository {
  _FakeRepo(this.rows);

  final List<Category> rows;
  final deleted = <int>[];

  @override
  Future<List<Category>> list() async => List.of(rows);

  @override
  Future<void> delete(int id) async {
    deleted.add(id);
    rows.removeWhere((c) => c.id == id);
  }

  @override
  Future<int> suggestColor() async => 0xFFA6DA95;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _food = Category(id: 1, name: 'Food', argb: 0xFFA6DA95, sortOrder: 0);
const _fun = Category(id: 2, name: 'Fun', argb: 0xFFEED49F, sortOrder: 1);

Future<_FakeRepo> _pump(WidgetTester tester, List<Category> rows) async {
  final repo = _FakeRepo(List.of(rows));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [categoriesRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        theme: AppTheme.theme,
        home: const ExpenseCategoriesPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('lists categories in order', (tester) async {
    await _pump(tester, [_food, _fun]);
    expect(
      tester.getTopLeft(find.text('Food')).dy,
      lessThan(tester.getTopLeft(find.text('Fun')).dy),
    );
    expect(find.byIcon(Icons.delete_outline), findsNWidgets(2));
  });

  testWidgets('rows lead with the category icon', (tester) async {
    await _pump(tester, [
      const Category(
        id: 3,
        name: 'Cinema',
        argb: 0xFFEED49F,
        sortOrder: 0,
        iconKey: 'movie',
      ),
    ]);
    expect(find.byIcon(Icons.movie_outlined), findsOneWidget);
  });

  testWidgets('delete asks with the unlink warning and removes on confirm', (
    tester,
  ) async {
    final repo = await _pump(tester, [_food, _fun]);
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();

    expect(find.text('Delete "Food"?'), findsOneWidget);
    expect(
      find.text(
        "Transactions in this category will be unlinked and become "
        "uncategorized. This can't be undone.",
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(repo.deleted, [1]);
    expect(find.text('Food'), findsNothing);
    expect(find.text('Fun'), findsOneWidget);
  });

  testWidgets('cancel keeps the category', (tester) async {
    final repo = await _pump(tester, [_food]);
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(repo.deleted, isEmpty);
    expect(find.text('Food'), findsOneWidget);
  });

  testWidgets('add opens the editor sheet', (tester) async {
    await _pump(tester, [_food]);
    await tester.tap(find.text('Add category'));
    await tester.pumpAndSettle();
    expect(find.text('New category'), findsOneWidget);
  });

  testWidgets('tapping a row opens the editor with the category', (
    tester,
  ) async {
    await _pump(tester, [_food]);
    await tester.tap(find.text('Food'));
    await tester.pumpAndSettle();
    expect(find.text('Edit category'), findsOneWidget);
  });

  testWidgets('empty list still shows the add button', (tester) async {
    await _pump(tester, const []);
    expect(find.text('Add category'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
  });
}
