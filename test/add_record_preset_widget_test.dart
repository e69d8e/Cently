import 'package:cently/data/database_helper.dart';
import 'package:cently/providers/category_provider.dart';
import 'package:cently/providers/recurring_rule_provider.dart';
import 'package:cently/providers/transaction_provider.dart';
import 'package:cently/screens/category_manage/category_detail_screen.dart';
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

  testWidgets('从管理预设新增名称后返回记账页立即显示新预设', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(wrapWithProviders(const AddRecordScreen()));
    await tester.pumpAndSettle();

    final category = catProvider.expenseCategories.first;
    expect(
      catProvider.getPresetsForCategory(category.id).any(
        (p) => p.name == '测试新增预设',
      ),
      isFalse,
    );
    expect(find.text('测试新增预设'), findsNothing);

    await tester.tap(find.text('管理预设'));
    await tester.pumpAndSettle();
    expect(find.byType(CategoryDetailScreen), findsOneWidget);

    await tester.tap(find.text('加名称'));
    await tester.pumpAndSettle();

    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      '测试新增预设',
    );
    await tester.tap(find.descendant(of: dialog, matching: find.text('添加')));
    await pumpDbAsync(tester);

    expect(
      catProvider.getPresetsForCategory(category.id).any(
        (p) => p.name == '测试新增预设',
      ),
      isTrue,
    );
    expect(find.text('测试新增预设'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(AddRecordScreen), findsOneWidget);
    expect(find.text('测试新增预设'), findsOneWidget);
  });
}
