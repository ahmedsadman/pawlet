import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/models/finance/category.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/widgets/categories/category_chip_row.dart';
import 'package:pawlet/ui/widgets/categories/category_grid.dart';

List<Category> _cats(int n) => [
  for (var i = 1; i <= n; i++)
    Category(id: i, name: 'Cat $i', argb: 0xFFEED49F, sortOrder: i),
];

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.theme,
  home: Scaffold(body: child),
);

void main() {
  testWidgets(
    'chip row calls onChanged with id, and null when tapping the selected chip',
    (tester) async {
      final calls = <int?>[];
      int? selected;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => _wrap(
            CategoryChipRow(
              categories: _cats(3),
              selectedId: selected,
              onChanged: (v) {
                calls.add(v);
                setState(() => selected = v);
              },
              onAddNew: () {},
            ),
          ),
        ),
      );
      await tester.tap(find.text('Cat 2'));
      await tester.pump();
      await tester.tap(find.text('Cat 2'));
      await tester.pump();
      expect(calls, [2, null]);
    },
  );

  testWidgets('chip row has fixed height with 30 categories', (tester) async {
    await tester.pumpWidget(
      _wrap(
        CategoryChipRow(
          categories: _cats(30),
          selectedId: null,
          onChanged: (_) {},
          onAddNew: () {},
        ),
      ),
    );
    expect(tester.getSize(find.byType(CategoryChipRow)).height, 40);
  });

  testWidgets('chip row scrolls the selected chip into view', (tester) async {
    await tester.pumpWidget(
      _wrap(
        CategoryChipRow(
          categories: _cats(30),
          selectedId: 25,
          onChanged: (_) {},
          onAddNew: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final finder = find.text('Cat 25');
    expect(finder, findsOneWidget);
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    final rect = tester.getRect(finder);
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(screen.width));
    expect(finder.hitTestable(), findsOneWidget);
  });

  testWidgets('chip shows its color dot', (tester) async {
    await tester.pumpWidget(
      _wrap(
        CategoryChipRow(
          categories: _cats(2),
          selectedId: null,
          onChanged: (_) {},
          onAddNew: () {},
        ),
      ),
    );
    final dot = tester.widget<Container>(
      find.byKey(const ValueKey('chip-dot-1')),
    );
    expect((dot.decoration! as BoxDecoration).color, const Color(0xFFEED49F));
  });

  testWidgets('chip row scrolls when selectedId changes later', (tester) async {
    Widget build(int? sel) => _wrap(
      CategoryChipRow(
        categories: _cats(30),
        selectedId: sel,
        onChanged: (_) {},
        onAddNew: () {},
      ),
    );
    await tester.pumpWidget(build(null));
    await tester.pumpAndSettle();
    expect(find.text('Cat 28').hitTestable(), findsNothing);
    await tester.pumpWidget(build(28));
    await tester.pumpAndSettle();
    expect(find.text('Cat 28').hitTestable(), findsOneWidget);
  });

  testWidgets('chip row scrolls once categories load', (tester) async {
    Widget build(List<Category> cats) => _wrap(
      CategoryChipRow(
        categories: cats,
        selectedId: 28,
        onChanged: (_) {},
        onAddNew: () {},
      ),
    );
    await tester.pumpWidget(build(const []));
    await tester.pumpWidget(build(_cats(30)));
    await tester.pumpAndSettle();
    expect(find.text('Cat 28').hitTestable(), findsOneWidget);
  });

  testWidgets('grid shows + New category last and calls onAddNew', (
    tester,
  ) async {
    var added = 0;
    await tester.pumpWidget(
      _wrap(
        CategoryGrid(
          categories: _cats(3),
          selectedId: null,
          onSelected: (_) {},
          onAddNew: () => added++,
        ),
      ),
    );
    final add = find.text('+ New category');
    expect(add, findsOneWidget);
    expect(
      tester.getTopLeft(add).dy,
      greaterThanOrEqualTo(tester.getTopLeft(find.text('Cat 3')).dy),
    );
    await tester.tap(add);
    expect(added, 1);
  });

  testWidgets('grid calls onSelected and marks the selected tile', (
    tester,
  ) async {
    int? picked;
    await tester.pumpWidget(
      _wrap(
        CategoryGrid(
          categories: _cats(3),
          selectedId: 2,
          onSelected: (v) => picked = v,
          onAddNew: () {},
        ),
      ),
    );
    expect(find.text('✓'), findsOneWidget);
    await tester.tap(find.text('Cat 3'));
    expect(picked, 3);
  });

  testWidgets('grid scrolls internally inside a bounded parent', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        SizedBox(
          height: 200,
          child: CategoryGrid(
            categories: _cats(30),
            selectedId: null,
            onSelected: (_) {},
            onAddNew: () {},
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(GridView), const Offset(0, -2000));
    await tester.pump();
    expect(find.text('+ New category'), findsOneWidget);
  });

  testWidgets('selected id missing from list renders no selection', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        Column(
          children: [
            CategoryChipRow(
              categories: _cats(3),
              selectedId: 999,
              onChanged: (_) {},
              onAddNew: () {},
            ),
            Expanded(
              child: CategoryGrid(
                categories: _cats(3),
                selectedId: 999,
                onSelected: (_) {},
                onAddNew: () {},
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('✓'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty category list still offers + New in both pickers', (
    tester,
  ) async {
    var chipAdd = 0;
    var gridAdd = 0;
    await tester.pumpWidget(
      _wrap(
        Column(
          children: [
            CategoryChipRow(
              categories: const [],
              selectedId: null,
              onChanged: (_) {},
              onAddNew: () => chipAdd++,
            ),
            Expanded(
              child: CategoryGrid(
                categories: const [],
                selectedId: null,
                onSelected: (_) {},
                onAddNew: () => gridAdd++,
              ),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('+ New'));
    await tester.tap(find.text('+ New category'));
    expect(chipAdd, 1);
    expect(gridAdd, 1);
  });
}
