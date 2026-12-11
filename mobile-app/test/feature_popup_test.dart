import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/app_meta.dart';
import 'package:pawlet/data/database.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/feature_popup.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late BuildContext context;
  late bool? shown;
  late Future<bool> popup;

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 12,
      onCreate: AppDatabase.createSchema,
    );
    shown = null;
  });
  tearDown(() async => db.close());

  Future<void> pumpHost(
    WidgetTester tester, {
    required bool pending,
    double textScale = 1,
  }) async {
    if (pending) {
      await tester.runAsync(
        () => writeMetaInt(db, AppDatabase.featurePopupPendingKey, 1),
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(
            c,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (c) {
            context = c;
            return const Scaffold();
          },
        ),
      ),
    );
    popup = showFeaturePopupIfPending(context, db).then((v) => shown = v);
    if (!pending) {
      await tester.runAsync(() => popup);
      await tester.pump();
      return;
    }
    // The flag read runs on real async; wait until the dialog is up.
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
      if (find.byType(FeaturePopupDialog).evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();
  }

  /// Completes once the dialog has closed and the flag delete has finished.
  Future<void> closed(WidgetTester tester) => tester.runAsync(() => popup);

  Future<int?> flag(WidgetTester tester) => tester.runAsync<int?>(
    () => readMetaInt(db, AppDatabase.featurePopupPendingKey),
  );

  testWidgets('shows the dialog when pending and clears the flag on Got it', (
    tester,
  ) async {
    await pumpHost(tester, pending: true);
    expect(find.text("WHAT'S NEW"), findsOneWidget);
    expect(find.text('Track where your money goes'), findsOneWidget);
    expect(find.text('Expense categories'), findsOneWidget);
    expect(find.text('Stats'), findsOneWidget);
    expect(find.text('Manual entries'), findsOneWidget);

    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    await closed(tester);
    expect(find.text('Got it'), findsNothing);
    expect(shown, isTrue);
    expect(await flag(tester), isNull);
  });

  testWidgets('clears the flag when dismissed by tapping outside', (
    tester,
  ) async {
    await pumpHost(tester, pending: true);
    expect(find.text('Got it'), findsOneWidget);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    await closed(tester);
    expect(find.text('Got it'), findsNothing);
    expect(shown, isTrue);
    expect(await flag(tester), isNull);
  });

  testWidgets('scrolls to Got it on a small screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpHost(tester, pending: true, textScale: 2);

    await tester.scrollUntilVisible(find.text('Got it'), 100);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    await closed(tester);
    expect(find.text('Got it'), findsNothing);
    expect(await flag(tester), isNull);
  });

  testWidgets('does nothing when not pending', (tester) async {
    await pumpHost(tester, pending: false);
    expect(find.text("WHAT'S NEW"), findsNothing);
    expect(shown, isFalse);
  });
}
