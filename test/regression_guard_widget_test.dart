import 'package:cently/data/database_helper.dart';
import 'package:cently/main.dart';
import 'package:cently/models/category.dart';
import 'package:cently/models/preset_item.dart';
import 'package:cently/providers/category_provider.dart';
import 'package:cently/providers/recurring_rule_provider.dart';
import 'package:cently/providers/transaction_provider.dart';
import 'package:cently/screens/category_manage/category_detail_screen.dart';
import 'package:cently/screens/home/home_screen.dart';
import 'package:cently/screens/record/add_record_screen.dart';
import 'package:cently/theme/app_theme.dart';
import 'package:cently/widgets/numeric_keyboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 2026-12 UI/UX 审计里实测到的问题的回归测试：
/// 连点「完成」重复记账 / 二次 pop 黑屏、撤销后幽灵行、根路由返回键直接退出、
/// 数字键盘的「再记一笔」占位键与读屏标签。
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

  Future<void> openAddRecord(WidgetTester tester) async {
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
  }

  testWidgets('连点两次「完成」只保存一条记录，且只弹出记账页', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await openAddRecord(tester);

    await tester.tap(find.text('5'));
    await tester.pump();
    await tester.tap(find.text('完成'));
    // 第一次保存尚未落库时再点一次，不等待中间过程。
    await tester.tap(find.text('完成'));
    await pumpDbAsync(tester);

    expect(await DatabaseHelper.instance.getAllTransactions(), hasLength(1));
    // 页面只弹出一次：宿主页还在，没有把上一页也弹掉（表现为黑屏）。
    expect(find.text('打开记账'), findsOneWidget);
    expect(find.byType(AddRecordScreen), findsNothing);
  });

  testWidgets('金额为 0 点「完成」提示错误，重新输入后提示立即消失', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await openAddRecord(tester);

    await tester.tap(find.text('完成'));
    await tester.pump();
    expect(find.text('请输入有效金额'), findsOneWidget);
    expect(await DatabaseHelper.instance.getAllTransactions(), isEmpty);

    // 模拟器实测：键盘走的是 onChanged 回调，之前不会清掉错误提示。
    await tester.tap(find.text('5'));
    await tester.pump();
    expect(find.text('请输入有效金额'), findsNothing);

    await tester.tap(find.text('完成'));
    await pumpDbAsync(tester);
    expect(await DatabaseHelper.instance.getAllTransactions(), hasLength(1));
  });

  testWidgets('添加预设名称：空名称与同名都给出提示，合法名称才写入', (tester) async {
    final category = catProvider.expenseCategories.first;
    final existing = catProvider.getPresetsForCategory(category.id);
    expect(existing, isNotEmpty);
    final before = existing.length;

    await tester.pumpWidget(
      wrapWithProviders(CategoryDetailScreen(category: category)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('加名称'));
    await tester.pumpAndSettle();
    expect(find.text('添加预设名称'), findsOneWidget);

    // 空名称：留在弹窗里并提示。
    await tester.tap(find.text('添加'));
    await tester.pump();
    expect(find.text('请输入预设名称'), findsOneWidget);
    expect(catProvider.getPresetsForCategory(category.id), hasLength(before));

    // 与现有预设同名：提示重复。
    await tester.enterText(find.byType(TextField), existing.first.name);
    await tester.pump();
    expect(find.text('请输入预设名称'), findsNothing);
    await tester.tap(find.text('添加'));
    await tester.pump();
    expect(find.text('该分类下已有同名预设'), findsOneWidget);
    expect(catProvider.getPresetsForCategory(category.id), hasLength(before));

    // 合法名称：写入并关闭弹窗。
    await tester.enterText(find.byType(TextField), '下午茶测试');
    await tester.tap(find.text('添加'));
    await pumpDbAsync(tester);
    expect(find.text('添加预设名称'), findsNothing);
    final after = catProvider.getPresetsForCategory(category.id);
    expect(after, hasLength(before + 1));
    expect(after.map((p) => p.name), contains('下午茶测试'));
  });

  testWidgets('删除预设名称后可在 4 秒内「撤销」，顺序保持不变', (tester) async {
    final category = catProvider.expenseCategories.first;
    final before = List<PresetItem>.of(
      catProvider.getPresetsForCategory(category.id),
    );
    final victim = before[2];

    await tester.pumpWidget(
      wrapWithProviders(CategoryDetailScreen(category: category)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('删除预设名称').at(2));
    await pumpDbAsync(tester);
    final afterDelete = catProvider.getPresetsForCategory(category.id);
    expect(afterDelete.map((p) => p.id), isNot(contains(victim.id)));
    expect(find.text('已删除「${victim.name}」'), findsOneWidget);

    await tester.tap(find.text('撤销'));
    await pumpDbAsync(tester);
    final afterUndo = catProvider.getPresetsForCategory(category.id);
    expect(afterUndo.map((p) => p.id), before.map((p) => p.id));
  });

  test('撤销刚保存的记录后，当月列表与合计同步移除', () async {
    final record = await txProvider.addTransaction(
      amount: 18,
      type: CategoryType.expense,
      categoryId: 'cat_exp_food',
      categoryName: '餐饮',
      name: '午餐',
      dateTime: DateTime.now(),
    );
    expect(txProvider.monthRecords, hasLength(1));
    expect(txProvider.totalExpense, 18);

    await txProvider.permanentlyDeleteTransaction(record.id);

    expect(txProvider.monthRecords, isEmpty);
    expect(txProvider.totalExpense, 0);
  });

  testWidgets('根路由按返回键先提示「再按一次退出」，不会直接退出', (tester) async {
    await tester.pumpWidget(const CentlyApp());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(HomeScreen), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('再按一次退出'), findsOneWidget);

    // 2 秒内再按一次才退出；测试宿主不是 Android，不会调用 SystemNavigator.pop。
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('再按一次退出'), findsNothing);
  });

  testWidgets('数字键盘：未提供回调时不渲染「再记一笔」，按键带读屏标签', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NumericKeyboard(
            amountText: '0',

            onSaveAndContinue: null,
            onChanged: (_) {},
            onSave: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('再记一笔'), findsNothing);
    expect(find.text('清空'), findsNothing);
    expect(find.text('完成'), findsOneWidget);

    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel('退格'), findsOneWidget);
    expect(find.bySemanticsLabel('小数点'), findsOneWidget);
    expect(find.bySemanticsLabel('完成'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('数字键盘：提供回调时显示「再记一笔」', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NumericKeyboard(
            amountText: '0',

            onSaveAndContinue: () {},
            onChanged: (_) {},
            onSave: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('再记一笔'), findsOneWidget);
  });
}
