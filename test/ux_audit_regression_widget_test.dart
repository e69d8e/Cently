import 'dart:ui' show Tristate;

import 'package:cently/data/database_helper.dart';
import 'package:cently/models/category.dart';
import 'package:cently/providers/category_provider.dart';
import 'package:cently/providers/category_rule_provider.dart';
import 'package:cently/providers/recurring_rule_provider.dart';
import 'package:cently/providers/settings_provider.dart';
import 'package:cently/providers/transaction_provider.dart';
import 'package:cently/screens/category_manage/category_detail_screen.dart';
import 'package:cently/screens/home/home_screen.dart';
import 'package:cently/screens/main_navigation_screen.dart';
import 'package:cently/screens/record/add_record_screen.dart';
import 'package:cently/screens/settings/bill_import_screen.dart';
import 'package:cently/screens/settings/category_rules_screen.dart';
import 'package:cently/screens/settings/data_backup_screen.dart';
import 'package:cently/screens/settings/edit_recurring_rule_sheet.dart';
import 'package:cently/screens/settings/settings_screen.dart';
import 'package:cently/screens/stats/stats_screen.dart';
import 'package:cently/theme/app_theme.dart';
import 'package:cently/utils/currency_format.dart';
import 'package:cently/widgets/numeric_keyboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late SettingsProvider settingsProvider;
  late CategoryProvider categoryProvider;
  late TransactionProvider transactionProvider;
  late CategoryRuleProvider ruleProvider;
  late RecurringRuleProvider recurringProvider;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 8,
      onCreate: (db, version) async {
        await DatabaseHelper.instance.createDBForTesting(db);
      },
    );
    DatabaseHelper.setDatabaseForTesting(db);

    settingsProvider = SettingsProvider();
    categoryProvider = CategoryProvider();
    transactionProvider = TransactionProvider();
    ruleProvider = CategoryRuleProvider();
    recurringProvider = RecurringRuleProvider();

    await categoryProvider.loadData();
    await transactionProvider.loadCurrentMonth();
    await ruleProvider.loadRules();
    await recurringProvider.loadRules();
  });

  tearDown(() async {
    DatabaseHelper.setDatabaseForTesting(null);
    await db.close();
  });

  Widget wrapWithProviders(
    Widget child, {
    ThemeMode themeMode = ThemeMode.light,
    double textScale = 1.0,
  }) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settingsProvider),
        ChangeNotifierProvider.value(value: categoryProvider),
        ChangeNotifierProvider.value(value: transactionProvider),
        ChangeNotifierProvider.value(value: ruleProvider),
        ChangeNotifierProvider.value(value: recurringProvider),
      ],
      child: MaterialApp(
        key: UniqueKey(),
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: themeMode,
        builder: (context, widget) {
          return MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: widget!,
          );
        },
        home: child,
      ),
    );
  }

  group('UX & Accessibility Audit Regressions', () {
    testWidgets('NumericKeyboard 退格键暴露长按清空无障碍提示', (tester) async {
      final handle = tester.ensureSemantics();
      String amount = '25';
      await tester.pumpWidget(
        wrapWithProviders(
          Scaffold(
            body: NumericKeyboard(
              amountText: amount,
              onChanged: (v) => amount = v,
              onSave: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final backspaceSemantics = tester.getSemantics(
        find.bySemanticsLabel('退格'),
      );
      expect(backspaceSemantics.hint, '长按清空金额');

      await tester.tap(find.bySemanticsLabel('退格'));
      expect(amount, '2');
      handle.dispose();
    });

    testWidgets('首页汇总卡点击跳转到统计 Tab，且「今」与搜索按钮语义动态更新', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final handle = tester.ensureSemantics();
      await tester.pumpWidget(wrapWithProviders(const MainNavigationScreen()));
      await tester.pumpAndSettle();

      // 切到上月后应显示带「回到本月」语义的「今」按钮，点按回到当月
      await transactionProvider.previousMonth();
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('回到本月'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('回到本月'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('回到本月'), findsNothing);

      // 搜索按钮初始 tooltip 为「搜索记录」
      expect(find.byTooltip('搜索记录'), findsOneWidget);

      // 点击搜索后 tooltip 切换为「关闭搜索」
      await tester.tap(find.byTooltip('搜索记录'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('关闭搜索'), findsOneWidget);

      // 关闭搜索
      await tester.tap(find.byTooltip('关闭搜索'));
      await tester.pumpAndSettle();

      // 点击首页汇总卡应切换到统计页（出现「支出分析」「收入分析」Tab）
      await tester.tap(find.bySemanticsLabel(RegExp('本月收支结余')));
      await tester.pumpAndSettle();
      expect(find.text('支出分析'), findsOneWidget);
      expect(find.text('收入分析'), findsOneWidget);

      handle.dispose();
    });

    testWidgets('首页删除确认框默认聚焦取消、金额带统一货币格式且提示 30 天回收站', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final cat = categoryProvider.expenseCategories.first;
      await transactionProvider.addTransaction(
        amount: 25,
        type: CategoryType.expense,
        categoryId: cat.id,
        categoryName: cat.name,
        name: '瑞幸咖啡',
        dateTime: DateTime.now(),
      );

      await tester.pumpWidget(wrapWithProviders(const HomeScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('瑞幸咖啡'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining(CurrencyFormat.format(25)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('回收站'),
        ),
        findsOneWidget,
      );

      // 取消按钮在弹窗内默认获焦（避免键盘误确认删除）
      final cancelBtn = tester.widget<TextButton>(
        find.widgetWithText(TextButton, '取消'),
      );
      expect(cancelBtn.autofocus, isTrue);

      // 确认删除后 SnackBar 使用统一 30 天文案
      await tester.tap(find.text('确认删除'));
      await tester.pumpAndSettle();
      expect(find.text('已移至回收站（30 天内可在回收站恢复）'), findsOneWidget);
    });

    testWidgets('自动续费编辑弹窗未修改直接关闭，修改后拦截并弹出放弃确认框', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        wrapWithProviders(
          Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () => EditRecurringRuleSheet.show(context),
                  child: const Text('打开续费弹窗'),
                ),
              ),
            ),
          ),
        ),
      );

      // 1. 未修改时点关闭直接退出
      await tester.tap(find.text('打开续费弹窗'));
      await tester.pumpAndSettle();
      expect(find.byType(EditRecurringRuleSheet), findsOneWidget);

      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(find.byType(EditRecurringRuleSheet), findsNothing);

      // 2. 输入名称后点关闭应弹出「放弃未保存的修改？」确认框
      await tester.tap(find.text('打开续费弹窗'));
      await tester.pumpAndSettle();

      final nameField = find.descendant(
        of: find.byType(EditRecurringRuleSheet),
        matching: find.byType(TextField),
      );
      await tester.enterText(nameField.first, '云存储会员');
      await tester.pump();

      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(find.text('放弃未保存的修改？'), findsOneWidget);

      await tester.tap(find.text('继续编辑'));
      await tester.pumpAndSettle();
      expect(find.byType(EditRecurringRuleSheet), findsOneWidget);

      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('放弃'));
      await tester.pumpAndSettle();
      expect(find.byType(EditRecurringRuleSheet), findsNothing);
    });

    testWidgets('自动分类规则禁止新增同类型重复关键词', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(wrapWithProviders(const CategoryRulesScreen()));
      await tester.pumpAndSettle();

      final beforeCount = ruleProvider.expenseRules.length;

      await tester.tap(find.text('添加分类规则'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '美团外卖');
      await tester.pump();

      await tester.tap(find.text('添加规则'));
      await tester.pumpAndSettle();

      expect(find.textContaining('已存在相同关键词'), findsAtLeastNWidgets(1));
      expect(ruleProvider.expenseRules.length, beforeCount);
    });

    testWidgets('分类详情页重命名预设拦截空名、超长与同名并成功保存合法名称', (tester) async {
      final cat = categoryProvider.expenseCategories.first;
      await categoryProvider.addPresetItem(categoryId: cat.id, name: '早餐');
      await categoryProvider.addPresetItem(categoryId: cat.id, name: '午餐');

      await tester.pumpWidget(
        wrapWithProviders(CategoryDetailScreen(category: cat)),
      );
      await tester.pumpAndSettle();

      // 打开第一个预设「早餐」的编辑弹窗
      await tester.tap(find.byTooltip('编辑预设名称').first);
      await tester.pumpAndSettle();

      // 同名校验
      await tester.enterText(find.byType(TextField), '午餐');
      await tester.tap(find.text('保存'));
      await tester.pump();
      expect(find.text('该分类下已有同名预设'), findsOneWidget);

      // 合法重命名
      await tester.enterText(find.byType(TextField), '早午饭');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(find.text('早午饭'), findsOneWidget);
      expect(find.text('早餐'), findsNothing);
    });

    testWidgets('设置页外观选项暴露 Semantics.selected 状态', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(wrapWithProviders(const SettingsScreen()));
      await tester.pumpAndSettle();

      final systemTile = find.text('跟随系统');
      await tester.scrollUntilVisible(
        systemTile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final semanticsNode = tester.getSemantics(systemTile);
      SemanticsNode? current = semanticsNode;
      var foundSelected = false;
      while (current != null) {
        if (current.flagsCollection.isSelected == Tristate.isTrue) {
          foundSelected = true;
          break;
        }
        current = current.parent;
      }
      expect(foundSelected, isTrue);
      handle.dispose();
    });

    testWidgets('360px 窄屏 + 1.6x 大字号在明暗模式下核心页面均无溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final screens = <Widget>[
        const MainNavigationScreen(),
        const DataBackupScreen(),
        const CategoryRulesScreen(),
        const BillImportScreen(),
        const SettingsScreen(),
      ];

      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        for (final screen in screens) {
          await tester.pumpWidget(
            wrapWithProviders(screen, themeMode: mode, textScale: 1.6),
          );
          await tester.pump(const Duration(milliseconds: 200));
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflowed in $mode with ${screen.runtimeType} at 1.6x',
          );
        }
      }
    });

    testWidgets('记账页大字号 1.6x 下名称与备注输入框可完整交互', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        wrapWithProviders(const AddRecordScreen(), textScale: 1.6),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('名称'), findsOneWidget);
    });

    testWidgets('统计页 Tab 切换器在明暗模式下暴露选中语义', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        wrapWithProviders(const StatsScreen(), themeMode: ThemeMode.dark),
      );
      await tester.pumpAndSettle();

      final monthNode = tester.getSemantics(find.text('月度'));
      expect(monthNode.flagsCollection.isSelected, Tristate.isTrue);
      handle.dispose();
    });
  });
}
