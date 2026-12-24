import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/widgets/categories/category_icon_picker.dart';

Future<void> _pump(WidgetTester tester, double width) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.theme,
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: width,
          height: 400,
          child: CategoryIconPicker(
            selected: 'restaurant',
            color: Colors.red,
            onSelected: (_) {},
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('a very narrow sheet does not hit a negative-gap assertion', (
    tester,
  ) async {
    final errors = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d.exceptionAsString());
    addTearDown(() => FlutterError.onError = previous);

    await _pump(tester, 200);

    // The 252px of cells still overflow a 200px row; that is cosmetic. The
    // negative-gap assertion is what must not fire.
    expect(errors, isNotEmpty);
    expect(errors, everyElement(contains('overflowed')));
  });

  testWidgets('cells expose their key, button role and selection', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, 300);
    expect(
      tester.getSemantics(
        find.byKey(const ValueKey('icon-selected-restaurant')),
      ),
      matchesSemantics(
        label: 'restaurant',
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasTapAction: true,
        hasEnabledState: false,
      ),
    );
    handle.dispose();
  });
}
