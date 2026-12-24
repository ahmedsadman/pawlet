import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart'
    show ColorPickerArea;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/categories_repository.dart';
import 'package:pawlet/models/finance/category.dart';
import 'package:pawlet/state/providers.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/theme/category_icons.dart';
import 'package:pawlet/theme/category_palette.dart';
import 'package:pawlet/ui/widgets/categories/category_avatar.dart';
import 'package:pawlet/ui/widgets/categories/category_editor_sheet.dart';
import 'package:pawlet/ui/widgets/categories/color_picker_dialog.dart';

/// Asserts the picker cell for [key] reports itself selected.
void _expectIconSelected(WidgetTester tester, String key) {
  final handle = tester.ensureSemantics();
  expect(
    tester.getSemantics(find.byKey(ValueKey('icon-$key'))),
    isSemantics(isSelected: true),
  );
  handle.dispose();
}

class _FakeRepo implements CategoriesRepository {
  _FakeRepo({
    this.duplicate = false,
    this.fail = false,
    this.suggestFails = false,
  });

  final bool duplicate;
  final bool fail;
  final bool suggestFails;
  final inserted = <(String, int)>[];
  final updated = <(int, String, int)>[];
  final insertedIcons = <String>[];
  final updatedIcons = <String>[];

  @override
  Future<int> suggestColor() async {
    if (suggestFails) throw StateError('x');
    return 0xFFA6DA95;
  }

  @override
  Future<Category> insert({
    required String name,
    required int argb,
    String iconKey = kFallbackCategoryIcon,
  }) async {
    if (duplicate) throw const DuplicateCategoryNameException();
    if (fail) throw StateError('db');
    inserted.add((name, argb));
    insertedIcons.add(iconKey);
    return Category(id: 7, name: name, argb: argb, sortOrder: 0);
  }

  @override
  Future<void> update(
    int id, {
    required String name,
    required int argb,
    required String iconKey,
  }) async {
    updated.add((id, name, argb));
    updatedIcons.add(iconKey);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _host(
  _FakeRepo repo,
  void Function(Category?) onResult, {
  Category? existing,
}) {
  return ProviderScope(
    overrides: [categoriesRepositoryProvider.overrideWithValue(repo)],
    child: MaterialApp(
      theme: AppTheme.theme,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => onResult(
              await showCategoryEditorSheet(context, existing: existing),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> _tapSave(WidgetTester tester) async {
  await tester.tap(find.text('Save'));
}

/// Save must be on screen without scrolling: inside the sheet's bounds and
/// above the keyboard.
void _expectSaveVisible(WidgetTester tester, double visibleBottom) {
  final save = tester.getRect(find.text('Save'));
  final sheet = tester.getRect(find.byType(BottomSheet));
  expect(save.bottom, lessThanOrEqualTo(visibleBottom));
  expect(save.top, greaterThanOrEqualTo(sheet.top));
  expect(
    find.text('Save').hitTestable().evaluate().length,
    1,
    reason: 'Save is hit-testable',
  );
}

void main() {
  testWidgets('new category is prefilled with suggested color and saves '
      'trimmed name', (tester) async {
    final repo = _FakeRepo();
    Category? result;
    var done = false;
    await tester.pumpWidget(
      _host(repo, (c) {
        result = c;
        done = true;
      }),
    );
    await _open(tester);

    final selected = find.byKey(const ValueKey('swatch-selected-A6DA95'));
    expect(selected, findsOneWidget);

    await tester.enterText(find.byType(TextField), '  Pets ');
    await _tapSave(tester);
    await tester.pumpAndSettle();

    expect(repo.inserted, [('Pets', 0xFFA6DA95)]);
    expect(done, isTrue);
    expect(result?.name, 'Pets');
    expect(find.text('Save'), findsNothing);
  });

  testWidgets('new category starts with the Other icon and saves it', (
    tester,
  ) async {
    final repo = _FakeRepo();
    await tester.pumpWidget(_host(repo, (_) {}));
    await _open(tester);
    _expectIconSelected(tester, 'category');
    await tester.enterText(find.byType(TextField), 'Pets');
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(repo.insertedIcons, ['category']);
  });

  testWidgets('picking an icon updates the preview and is saved', (
    tester,
  ) async {
    final repo = _FakeRepo();
    await tester.pumpWidget(_host(repo, (_) {}));
    await _open(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('icon-restaurant')));
    await tester.tap(find.byKey(const ValueKey('icon-restaurant')));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(CategoryAvatar),
        matching: find.byIcon(Icons.restaurant_outlined),
      ),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), 'Dining');
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(repo.insertedIcons, ['restaurant']);
  });

  testWidgets('editing preselects the existing icon and saves it', (
    tester,
  ) async {
    final repo = _FakeRepo();
    const existing = Category(
      id: 3,
      name: 'Trips',
      argb: 0xFF8BD5CA,
      sortOrder: 4,
      iconKey: 'beach_access',
    );
    await tester.pumpWidget(_host(repo, (_) {}, existing: existing));
    await _open(tester);
    _expectIconSelected(tester, 'beach_access');
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(repo.updatedIcons, ['beach_access']);
  });

  testWidgets('picker offers all 64 icons under 10 headings', (tester) async {
    await tester.pumpWidget(_host(_FakeRepo(), (_) {}));
    await _open(tester);
    var count = 0;
    for (final (title, keys) in kCategoryIconGroups) {
      expect(find.text(title.toUpperCase()), findsOneWidget, reason: title);
      for (final k in keys) {
        count += find.byKey(ValueKey('icon-$k')).evaluate().length;
      }
    }
    expect(kCategoryIconGroups.length, 10);
    expect(count, 64);
  });

  testWidgets('Save stays visible on a small screen and on 800x600', (
    tester,
  ) async {
    for (final size in [const Size(360, 640), const Size(800, 600)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_host(_FakeRepo(), (_) {}));
      await _open(tester);
      _expectSaveVisible(tester, size.height);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Save stays visible with the keyboard open', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(_FakeRepo(), (_) {}));
    await _open(tester);
    _expectSaveVisible(tester, 640 - 280);
    await tester.enterText(find.byType(TextField), 'Pets');
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsNothing);
  });

  testWidgets('duplicate name shows inline error and stays open', (
    tester,
  ) async {
    await tester.pumpWidget(_host(_FakeRepo(duplicate: true), (_) {}));
    await _open(tester);
    await tester.enterText(find.byType(TextField), 'Grocery');
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(
      find.text('A category with this name already exists'),
      findsOneWidget,
    );
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('empty name shows Enter a name', (tester) async {
    final repo = _FakeRepo();
    await tester.pumpWidget(_host(repo, (_) {}));
    await _open(tester);
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(find.text('Enter a name'), findsOneWidget);
    expect(repo.inserted, isEmpty);
  });

  testWidgets('editing updates the existing category', (tester) async {
    final repo = _FakeRepo();
    Category? result;
    const existing = Category(
      id: 3,
      name: 'Health',
      argb: 0xFF8BD5CA,
      sortOrder: 4,
    );
    await tester.pumpWidget(_host(repo, (c) => result = c, existing: existing));
    await _open(tester);
    await tester.enterText(find.byType(TextField), 'Wellness');
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(repo.updated, [(3, 'Wellness', 0xFF8BD5CA)]);
    expect(result?.name, 'Wellness');
    expect(result?.id, 3);
  });

  testWidgets('color picker disables Use color for invalid hex and returns '
      'the typed color for valid hex', (tester) async {
    int? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showCategoryColorPicker(
                context,
                initialArgb: 0xFFA6DA95,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    FilledButton useColor() => tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Use color'),
    );
    expect(useColor().onPressed, isNotNull);

    final field = find.byType(TextField);
    await tester.enterText(field, 'zz');
    await tester.pump();
    expect(find.text('Enter 6 hex digits, e.g. A6DA95'), findsOneWidget);
    expect(useColor().onPressed, isNull);

    await tester.enterText(field, 'eed49f');
    await tester.pump();
    expect(find.text('Enter 6 hex digits, e.g. A6DA95'), findsNothing);
    await tester.tap(find.text('Use color'));
    await tester.pumpAndSettle();
    expect(result, 0xFFEED49F);
  });

  testWidgets('color picker area fills the dialog width', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showCategoryColorPicker(context, initialArgb: 0xFFA6DA95),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // The saturation/value gradient is a CustomPaint inside the area; with no
    // width it paints nothing and the area shows as an empty dark box.
    final paint = find.descendant(
      of: find.byType(ColorPickerArea),
      matching: find.byType(CustomPaint),
    );
    final size = tester.getSize(paint.first);
    expect(size.width, greaterThan(200));
    expect(size.height, 180);
  });

  testWidgets('unexpected save error shows snackbar and re-enables Save', (
    tester,
  ) async {
    final repo = _FakeRepo(fail: true);
    await tester.pumpWidget(_host(repo, (_) {}));
    await _open(tester);
    await tester.enterText(find.byType(TextField), 'Pets');
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(find.text('Could not save category'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('failed suggestColor falls back to first pool color', (
    tester,
  ) async {
    final repo = _FakeRepo(suggestFails: true);
    await tester.pumpWidget(_host(repo, (_) {}));
    await _open(tester);
    await tester.enterText(find.byType(TextField), 'Pets');
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(repo.inserted, [('Pets', kCategoryAccentPool.first)]);
  });

  testWidgets('typed hex comes back exactly, not via an HSV round-trip', (
    tester,
  ) async {
    for (final hex in ['123456', 'A6DA95', '7DC4E4', '3B8EEA', '9F1C77']) {
      int? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => result = await showCategoryColorPicker(
                  context,
                  initialArgb: 0xFF000000,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), hex);
      await tester.pump();
      await tester.tap(find.text('Use color'));
      await tester.pumpAndSettle();
      expect(result, 0xFF000000 | int.parse(hex, radix: 16), reason: hex);
    }
  });
}
