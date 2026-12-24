import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/models/finance/category.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/widgets/categories/category_avatar.dart';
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

Iterable<CategoryAvatar> _avatars(WidgetTester tester) =>
    tester.widgetList<CategoryAvatar>(find.byType(CategoryAvatar));

FontWeight? _weight(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.fontWeight;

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

  testWidgets('grid shows New last and calls onAddNew', (tester) async {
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
    final add = find.text('New');
    expect(add, findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(
      tester.getTopLeft(add).dx,
      greaterThan(tester.getTopLeft(find.text('Cat 3')).dx),
    );
    await tester.tap(add);
    expect(added, 1);
  });

  testWidgets('grid lays out four columns', (tester) async {
    await tester.pumpWidget(
      _wrap(
        CategoryGrid(
          categories: _cats(5),
          selectedId: null,
          onSelected: (_) {},
          onAddNew: () {},
        ),
      ),
    );
    double dy(int i) => tester.getTopLeft(find.text('Cat $i')).dy;
    expect(dy(2), dy(1));
    expect(dy(3), dy(1));
    expect(dy(4), dy(1));
    expect(dy(5), greaterThan(dy(1)));
  });

  testWidgets('grid cells show the category icon', (tester) async {
    await tester.pumpWidget(
      _wrap(
        CategoryGrid(
          categories: [
            Category(
              id: 1,
              name: 'Food',
              argb: 0xFFEED49F,
              sortOrder: 1,
              iconKey: 'restaurant',
            ),
          ],
          selectedId: null,
          onSelected: (_) {},
          onAddNew: () {},
        ),
      ),
    );
    expect(find.byIcon(Icons.restaurant_outlined), findsOneWidget);
  });

  testWidgets('tapping the selected cell deselects only when allowed', (
    tester,
  ) async {
    Future<int?> tapSelected({required bool allow}) async {
      int? result = -1;
      await tester.pumpWidget(
        _wrap(
          CategoryGrid(
            categories: _cats(3),
            selectedId: 2,
            allowDeselect: allow,
            onSelected: (v) => result = v,
            onAddNew: () {},
          ),
        ),
      );
      await tester.tap(find.text('Cat 2'));
      return result;
    }

    expect(await tapSelected(allow: true), isNull);
    expect(await tapSelected(allow: false), 2);
  });

  testWidgets('grid marks only the selected category', (tester) async {
    await tester.pumpWidget(
      _wrap(
        CategoryGrid(
          categories: _cats(3),
          selectedId: 2,
          onSelected: (_) {},
          onAddNew: () {},
        ),
      ),
    );
    expect(_avatars(tester).map((a) => a.selected), [false, true, false]);
    expect(_weight(tester, 'Cat 2'), FontWeight.w700);
    expect(_weight(tester, 'Cat 1'), isNot(FontWeight.w700));
    expect(_weight(tester, 'Cat 3'), isNot(FontWeight.w700));
  });

  testWidgets('grid calls onSelected', (tester) async {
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
    await tester.tap(find.text('Cat 3'));
    expect(picked, 3);
  });

  testWidgets('selecting a cell does not shift the layout', (tester) async {
    Widget build(int? sel) => _wrap(
      CategoryGrid(
        categories: _cats(5),
        selectedId: sel,
        onSelected: (_) {},
        onAddNew: () {},
      ),
    );
    await tester.pumpWidget(build(null));
    final before = tester.getTopLeft(find.text('Cat 5'));
    await tester.pumpWidget(build(1));
    expect(tester.getTopLeft(find.text('Cat 5')), before);
  });

  testWidgets('long names ellipsize without overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: Scaffold(
          body: CategoryGrid(
            categories: [
              Category(
                id: 1,
                name: 'A very long category name',
                argb: 0xFFEED49F,
                sortOrder: 1,
              ),
            ],
            selectedId: 1,
            onSelected: (_) {},
            onAddNew: () {},
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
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
    expect(find.text('New'), findsOneWidget);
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
    expect(_avatars(tester).where((a) => a.selected), isEmpty);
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
    await tester.tap(find.text('New'));
    expect(chipAdd, 1);
    expect(gridAdd, 1);
  });
}
