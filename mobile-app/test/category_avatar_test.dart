import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/widgets/categories/category_avatar.dart';

const _color = Color(0xFFF0C6C6);

Future<void> _pump(
  WidgetTester tester, {
  required String? iconKey,
  bool selected = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.theme,
      home: Scaffold(
        body: Center(
          child: CategoryAvatar(
            iconKey: iconKey,
            color: _color,
            selected: selected,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Icon _icon(WidgetTester tester, IconData data) =>
    tester.widget<Icon>(find.byIcon(data));

BoxDecoration _fill(WidgetTester tester) {
  final box = tester.widget<Container>(
    find.byKey(const ValueKey('category-avatar-fill')),
  );
  return box.decoration! as BoxDecoration;
}

void main() {
  testWidgets('unselected avatar tints the background and colours the icon', (
    tester,
  ) async {
    await _pump(tester, iconKey: 'restaurant');
    expect(_icon(tester, Icons.restaurant_outlined).color, _color);
    expect(_fill(tester).color, _color.withValues(alpha: 0.18));
  });

  testWidgets('selected avatar fills solid and uses the surface colour for '
      'the icon', (tester) async {
    await _pump(tester, iconKey: 'restaurant', selected: true);
    final surface = Theme.of(
      tester.element(find.byType(CategoryAvatar)),
    ).colorScheme.surface;
    expect(_icon(tester, Icons.restaurant_outlined).color, surface);
    expect(_fill(tester).color, _color);
  });

  testWidgets('unknown key renders the fallback icon', (tester) async {
    await _pump(tester, iconKey: 'nope');
    expect(find.byIcon(Icons.category_outlined), findsOneWidget);
  });
}
