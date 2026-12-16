import 'package:cently/data/database_helper.dart';
import 'package:cently/providers/category_provider.dart';
import 'package:cently/providers/recurring_rule_provider.dart';
import 'package:cently/providers/transaction_provider.dart';
import 'package:cently/screens/record/add_record_screen.dart';
import 'package:cently/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 推进 `sqflite_common_ffi` 在 `testWidgets` FakeAsync 环境下的异步 SQLite 回调。
Future<void> pumpDbAsync(WidgetTester tester) async {
  for (int i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  late Database db;
  late CategoryProvider catProvider;
  late TransactionProvider txProvider;
  late RecurringRuleProvider recurringProvider;

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 8,
      onCreate: (db, version) async {
        await DatabaseHelper.instance.createDBForTesting(db);
      },
    );
    DatabaseHelper.setDatabaseForTesting(db);

    catProvider = CategoryProvider();
    txProvider = TransactionProvider();
    recurringProvider = RecurringRuleProvider();
    await catProvider.loadData();
    await txProvider.loadCurrentMonth();
  });

  tearDown(() async {
    DatabaseHelper.setDatabaseForTesting(null);
    await db.close();
  });

  Widget wrapWithProviders(Widget home) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: catProvider),
        ChangeNotifierProvider.value(value: recurringProvider),
        ChangeNotifierProvider.value(value: txProvider),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme, home: home),
    );
  }

  testWidgets('记账完成后提示自动消失且金额仅显示一个 ¥', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      wrapWithProviders(
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => AddRecordScreen.show(context),
                child: const Text('打开记账'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('打开记账'));
    await tester.pumpAndSettle();
    expect(find.byType(AddRecordScreen), findsOneWidget);

    await tester.tap(find.text('2'));
    await tester.pump();
    await tester.tap(find.text('5'));
    await tester.pump();
    expect(find.text('25'), findsOneWidget);

    await tester.tap(find.text('完成'));
    await pumpDbAsync(tester);

    expect(find.byType(AddRecordScreen), findsNothing);
    final snackBarFinder = find.byType(SnackBar);
    expect(snackBarFinder, findsOneWidget);
    final snackBar = tester.widget<SnackBar>(snackBarFinder);
    expect(snackBar.duration, const Duration(milliseconds: 3000));
    expect(snackBar.persist, isFalse);
    expect(find.text('已记一笔「早餐」 ¥25.00'), findsOneWidget);
    expect(find.textContaining('¥¥'), findsNothing);

    await tester.pump(const Duration(milliseconds: 3000));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });
}
