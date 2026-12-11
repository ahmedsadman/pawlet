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

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 12,
      onCreate: AppDatabase.createSchema,
    );
    shown = null;
  });
  tearDown(() async => db.close());

  Future<void> pumpHost(WidgetTester tester, {required bool pending}) async {
    if (pending) {
      await tester.runAsync(
        () => writeMetaInt(db, AppDatabase.featurePopupPendingKey, 1),
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Builder(
          builder: (c) {
            context = c;
            return const Scaffold();
          },
        ),
      ),
    );
    final future = showFeaturePopupIfPending(
      context,
      db,
    ).then((v) => shown = v);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    if (!pending) await tester.runAsync(() => future);
  }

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
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(find.text('Got it'), findsNothing);
    expect(shown, isTrue);
    expect(await flag(tester), isNull);
  });

  testWidgets('clears the flag when dismissed by tapping outside', (
    tester,
  ) async {
    await pumpHost(tester, pending: true);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(find.text('Got it'), findsNothing);
    expect(await flag(tester), isNull);
  });

  testWidgets('does nothing when not pending', (tester) async {
    await pumpHost(tester, pending: false);
    expect(find.text("WHAT'S NEW"), findsNothing);
    expect(shown, isFalse);
  });
}
