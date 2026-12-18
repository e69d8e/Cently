import 'package:cently/data/database_helper.dart';
import 'package:cently/providers/category_provider.dart';
import 'package:cently/providers/category_rule_provider.dart';
import 'package:cently/providers/recurring_rule_provider.dart';
import 'package:cently/providers/settings_provider.dart';
import 'package:cently/providers/transaction_provider.dart';
import 'package:cently/screens/settings/bill_import_screen.dart';
import 'package:cently/screens/settings/category_rules_screen.dart';
import 'package:cently/screens/settings/settings_screen.dart';
import 'package:cently/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 推进 `sqflite_common_ffi` 在 `testWidgets` FakeAsync 环境下的异步 SQLite 回调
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

  group('Bill Import & Auto Category Rules Widget Tests', () {
    late Database db;
    late CategoryProvider catProvider;
    late CategoryRuleProvider ruleProvider;
    late TransactionProvider txProvider;
    late SettingsProvider settingsProvider;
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
      ruleProvider = CategoryRuleProvider();
      txProvider = TransactionProvider();
      settingsProvider = SettingsProvider();
      recurringProvider = RecurringRuleProvider();
      await catProvider.loadData();
      await ruleProvider.loadRules();
      await recurringProvider.loadRules();
      await txProvider.loadCurrentMonth();
    });

    tearDown(() async {
      DatabaseHelper.setDatabaseForTesting(null);
      await db.close();
    });

    Widget wrapWithProviders(Widget home, {ThemeData? theme}) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: catProvider),
          ChangeNotifierProvider.value(value: ruleProvider),
          ChangeNotifierProvider.value(value: recurringProvider),
          ChangeNotifierProvider.value(value: txProvider),
          ChangeNotifierProvider.value(value: settingsProvider),
        ],
        child: MaterialApp(theme: theme ?? AppTheme.lightTheme, home: home),
      );
    }

    testWidgets(
      'SettingsScreen exposes bill import and category rules entries and navigates',
      (tester) async {
        await tester.pumpWidget(wrapWithProviders(const SettingsScreen()));
        await tester.pumpAndSettle();

        expect(find.text('自动分类规则'), findsOneWidget);

        // Tap 自动分类规则 -> opens CategoryRulesScreen
        await tester.tap(find.text('自动分类规则'));
        await tester.pumpAndSettle();
        expect(find.byType(CategoryRulesScreen), findsOneWidget);

        // Back to SettingsScreen
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        // Scroll to 微信 / 支付宝账单导入
        final settingsList = find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(ListView),
            )
            .first;
        await tester.dragUntilVisible(
          find.text('微信 / 支付宝账单导入'),
          settingsList,
          const Offset(0, -200),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('微信 / 支付宝账单导入'));
        await tester.pumpAndSettle();
        expect(find.byType(BillImportScreen), findsOneWidget);
        expect(find.text('选择账单 CSV 文件'), findsOneWidget);
      },
    );

    testWidgets(
      'CategoryRulesScreen supports adding rule and testing match live',
      (tester) async {
        await tester.pumpWidget(wrapWithProviders(const CategoryRulesScreen()));
        await tester.pumpAndSettle();

        expect(find.text('添加分类规则'), findsOneWidget);

        // Open add rule sheet
        await tester.tap(find.text('添加分类规则'));
        await tester.pumpAndSettle();
        expect(find.text('添加自动分类规则'), findsOneWidget);

        // Enter keyword and save
        await tester.enterText(find.byType(TextField).first, '奇妙书屋');
        await tester.tap(find.text('添加规则'));
        await pumpDbAsync(tester);

        expect(find.text('奇妙书屋'), findsOneWidget);

        // Open live rule tester
        await tester.tap(find.byTooltip('测试规则匹配'));
        await tester.pumpAndSettle();
        expect(find.text('测试规则匹配'), findsOneWidget);

        await tester.enterText(find.byType(TextField).first, '奇妙书屋消费');
        await tester.pump();
        expect(find.textContaining('规则「奇妙书屋」'), findsOneWidget);
      },
    );

    testWidgets(
      'BillImportScreen previews CSV, creates rule syncing peer rows, and imports to DB',
      (tester) async {
        tester.view.physicalSize = const Size(780, 1688);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const testCsv = '''交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,交易单号,商户单号,备注
2026-08-15 12:30:00,商户消费,瑞幸咖啡,拿铁,支出,¥18.00,零钱,支付成功,WX_UI_1,M1,"/"
2026-08-16 14:00:00,商户消费,星河未知小铺(一店),手办,支出,¥99.00,零钱,支付成功,WX_UI_2,M2,"/"
2026-08-17 15:00:00,商户消费,星河未知小铺(二店),徽章,支出,¥39.00,零钱,支付成功,WX_UI_3,M3,"/"
2026-08-18 09:00:00,零钱提现,零钱提现,"/",/,¥200.00,零钱,已到账,WX_UI_4,M4,"/"
''';

        await tester.pumpWidget(
          wrapWithProviders(
            const BillImportScreen(
              initialCsvContent: testCsv,
              initialFileName: '微信测试账单.csv',
            ),
            theme: AppTheme.darkTheme,
          ),
        );
        await pumpDbAsync(tester);

        // Verify summary & fallback filter chip
        expect(find.text('微信账单'), findsOneWidget);
        expect(find.text('待确认分类 (2)'), findsOneWidget);
        expect(find.text('一键导入 3 笔'), findsOneWidget);

        // Filter to 待确认分类
        await tester.tap(find.text('待确认分类 (2)'));
        await tester.pumpAndSettle();
        expect(find.text('星河未知小铺(一店)'), findsOneWidget);
        expect(find.text('星河未知小铺(二店)'), findsOneWidget);

        // Open first unmatched item, assign 娱乐 and enable auto rule creation
        await tester.tap(find.text('星河未知小铺(一店)'));
        await tester.pumpAndSettle();
        expect(find.text('核对导入账单'), findsOneWidget);

        await tester.tap(find.text('娱乐'));
        await tester.pump();

        await tester.ensureVisible(find.text('同时创建自动分类规则'));
        await tester.tap(find.text('同时创建自动分类规则'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('保存并创建规则'));
        await pumpDbAsync(tester);

        // Both 星河未知小铺 rows should now be categorized, so 待确认分类 chip disappears!
        expect(find.textContaining('待确认分类'), findsNothing);
        expect(ruleProvider.rules.any((r) => r.keyword == '星河未知小铺'), true);

        // Execute one-click import
        await tester.tap(find.text('一键导入 3 笔'));
        await pumpDbAsync(tester);

        expect(find.text('账单导入完成'), findsOneWidget);
        expect(find.text('• 成功导入：3 笔'), findsOneWidget);

        // Verify persisted in TransactionProvider (auto-jumped to 2026-08)
        expect(txProvider.selectedMonth, DateTime(2026, 8));
        expect(txProvider.monthRecords.length, 3);
        expect(txProvider.totalExpense, 156.0);
      },
    );

    testWidgets('已解析预览时按返回键先确认，未加载文件时不拦截', (tester) async {
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const testCsv = '''交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,交易单号,商户单号,备注
2026-08-15 12:30:00,商户消费,瑞幸咖啡,拿铁,支出,¥18.00,零钱,支付成功,WX_UI_1,M1,"/"
''';

      await tester.pumpWidget(
        wrapWithProviders(
          const BillImportScreen(
            initialCsvContent: testCsv,
            initialFileName: '微信测试账单.csv',
          ),
          theme: AppTheme.lightTheme,
        ),
      );
      await pumpDbAsync(tester);
      expect(find.text('一键导入 1 笔'), findsOneWidget);

      // 有预览时返回：先弹确认，选「继续导入」留在页面。
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('放弃本次导入？'), findsOneWidget);

      await tester.tap(find.text('继续导入'));
      await tester.pumpAndSettle();
      expect(find.text('放弃本次导入？'), findsNothing);
      expect(find.text('一键导入 1 笔'), findsOneWidget);
    });

    testWidgets('未加载账单时返回键不拦截', (tester) async {
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        wrapWithProviders(const BillImportScreen(), theme: AppTheme.lightTheme),
      );
      await pumpDbAsync(tester);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('放弃本次导入？'), findsNothing);
      expect(find.byType(BillImportScreen), findsOneWidget);
    });
  });
}
