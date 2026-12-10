import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/ui/widgets/confirm_dialog.dart';

/// Opens the dialog from a button and returns a getter for its result
/// (null until the dialog closes).
Future<bool? Function()> _open(WidgetTester tester) async {
  bool? result;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await confirmDialog(
              context,
              title: 'Delete it?',
              message: 'This cannot be undone.',
              confirmLabel: 'Delete',
            );
          },
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  expect(find.text('Delete it?'), findsOneWidget);
  expect(find.text('This cannot be undone.'), findsOneWidget);
  return () => result;
}

void main() {
  testWidgets('the confirm label resolves true', (tester) async {
    final result = await _open(tester);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(result(), isTrue);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Cancel resolves false', (tester) async {
    final result = await _open(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result(), isFalse);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('dismissing the dialog resolves false', (tester) async {
    final result = await _open(tester);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(result(), isFalse);
    expect(find.byType(AlertDialog), findsNothing);
  });
}
