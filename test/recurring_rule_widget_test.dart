import 'package:cently/data/database_helper.dart';
import 'package:cently/models/category.dart';
import 'package:cently/models/recurring_rule.dart';
import 'package:cently/models/transaction_record.dart';
import 'package:cently/providers/category_provider.dart';
import 'package:cently/providers/category_rule_provider.dart';
import 'package:cently/providers/recurring_rule_provider.dart';
import 'package:cently/providers/settings_provider.dart';
import 'package:cently/providers/transaction_provider.dart';
import 'package:cently/screens/record/add_record_screen.dart';
import 'package:cently/screens/settings/recurring_rules_screen.dart';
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

/// 收起输入焦点：焦点留在输入框时，光标「滚动到可见」会把弹窗内容滚回顶部。
Future<void> unfocusAndSettle(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

/// 等待短暂提示（SnackBar 等）自行消失，避免测试结束时残留计时器。
Future<void> drainTransientUi(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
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
  late CategoryRuleProvider ruleProvider;
  late RecurringRuleProvider recurringProvider;
  late TransactionProvider txProvider;
  late SettingsProvider settingsProvider;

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
    recurringProvider = RecurringRuleProvider();
    txProvider = TransactionProvider();
    settingsProvider = SettingsProvider();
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
    'SettingsScreen exposes the recurring entry and opens its screen',
    (tester) async {
      await tester.pumpWidget(wrapWithProviders(const SettingsScreen()));
      await tester.pumpAndSettle();

      final settingsList = find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(ListView),
          )
          .first;
      await tester.dragUntilVisible(
        find.text('自动续费'),
        settingsList,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      expect(find.text('设置每月或每年固定日期自动记账的续费'), findsOneWidget);

      await tester.tap(find.text('自动续费'));
      await tester.pumpAndSettle();

      expect(find.byType(RecurringRulesScreen), findsOneWidget);
      expect(find.text('暂无自动续费'), findsOneWidget);
      expect(find.text('添加自动续费'), findsOneWidget);
      await drainTransientUi(tester);
    },
  );

  testWidgets(
    'recurring rules screen validates input, adds, pauses and deletes a yearly rule',
    (tester) async {
      await tester.pumpWidget(wrapWithProviders(const RecurringRulesScreen()));
      await tester.pumpAndSettle();

      // 打开新增弹窗
      await tester.tap(find.byKey(const ValueKey('recurring_add')));
      await tester.pumpAndSettle();
      // 管理页底部按钮、弹窗标题与弹窗保存按钮文案相同
      expect(find.text('添加自动续费'), findsNWidgets(3));

      // 空表单校验：名称缺失。提示必须内联在弹窗里（底层页面的 SnackBar 会被弹窗遮住）
      Future<void> tapSave() async {
        await tester.ensureVisible(
          find.byKey(const ValueKey('recurring_save')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('recurring_save')));
        await tester.pump();
      }

      expect(find.byType(SnackBar), findsNothing);
      await tapSave();
      expect(find.text('请输入续费名称'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('recurring_form_error')),
          matching: find.text('请输入续费名称'),
        ),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsNothing);

      // 填写名称后提示清除；金额仍为空 → 金额校验
      await tester.enterText(find.widgetWithText(TextField, '续费名称'), '视频会员');
      await unfocusAndSettle(tester);
      expect(find.byKey(const ValueKey('recurring_form_error')), findsNothing);
      await tapSave();
      expect(find.text('请输入大于 0 的金额'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, '金额'), '25');
      await unfocusAndSettle(tester);

      // 选择「每年自动续费」并指定 3 月 15 日
      final yearlySegment = find.text('每年自动续费');
      await tester.ensureVisible(yearlySegment);
      await tester.pumpAndSettle();
      await tester.tap(yearlySegment);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recurring_month_1')), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('recurring_month_1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recurring_month_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('3 月').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recurring_month_3')), findsOneWidget);

      final dayField = find.byKey(const ValueKey('recurring_day_1'));
      await tester.ensureVisible(dayField);
      await tester.pumpAndSettle();
      await tester.tap(dayField);
      await tester.pumpAndSettle();
      // 下拉菜单自身可滚动，15 日在首屏之外
      await tester.scrollUntilVisible(
        find.text('15 日'),
        60,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('15 日').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recurring_day_15')), findsOneWidget);
      expect(find.text('每年 3 月 15 日自动记账'), findsOneWidget);

      final saveButton = find.byKey(const ValueKey('recurring_save'));
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await pumpDbAsync(tester);

      // 列表中出现新规则
      expect(recurringProvider.rules, hasLength(1));
      final saved = recurringProvider.rules.single;
      expect(saved.frequency, RecurringFrequency.yearly);
      expect(saved.monthOfYear, 3);
      expect(saved.dayOfMonth, 15);
      expect(saved.amount, 25);
      expect(find.text('视频会员'), findsOneWidget);
      expect(find.text('每年 3 月 15 日'), findsOneWidget);
      await drainTransientUi(tester);

      // 暂停规则
      await tester.tap(find.byKey(ValueKey('recurring_switch_${saved.id}')));
      await pumpDbAsync(tester);
      expect(recurringProvider.rules.single.isEnabled, isFalse);
      expect(find.text('已暂停'), findsOneWidget);

      // 打开编辑弹窗并删除
      await tester.tap(find.text('视频会员'));
      await tester.pumpAndSettle();
      expect(find.text('编辑自动续费'), findsOneWidget);

      final deleteButton = find.text('删除此条自动续费');
      await tester.ensureVisible(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      expect(find.text('删除此条自动续费？'), findsOneWidget);

      await tester.tap(find.text('确认删除'));
      await pumpDbAsync(tester);

      expect(recurringProvider.rules, isEmpty);
      expect(find.text('暂无自动续费'), findsOneWidget);
      await drainTransientUi(tester);
    },
  );

  testWidgets('recurring rules screen renders in dark theme without overflow', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithProviders(
        const RecurringRulesScreen(),
        theme: AppTheme.darkTheme,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('recurring_add')));
    await tester.pumpAndSettle();
    expect(find.text('添加自动续费'), findsNWidgets(3));
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  });

  group('AddRecordScreen recurring toggle', () {
    Widget wrapRecordScreen(Widget home) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: catProvider),
          ChangeNotifierProvider.value(value: recurringProvider),
          ChangeNotifierProvider.value(value: txProvider),
        ],
        child: MaterialApp(theme: AppTheme.lightTheme, home: home),
      );
    }

    testWidgets(
      'new records offer the toggle and reveal frequency choices when enabled',
      (tester) async {
        await tester.pumpWidget(wrapRecordScreen(const AddRecordScreen()));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('recurring_section')), findsOneWidget);
        expect(find.text('设为自动续费'), findsOneWidget);
        expect(find.text('每月自动续费'), findsNothing);

        await tester.ensureVisible(
          find.byKey(const ValueKey('recurring_toggle')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('recurring_toggle')));
        await tester.pumpAndSettle();

        expect(find.text('每月自动续费'), findsOneWidget);
        expect(find.text('每年自动续费'), findsOneWidget);
        expect(find.textContaining('自动记一笔'), findsOneWidget);

        // 关闭后周期选项收起
        await tester.tap(find.byKey(const ValueKey('recurring_toggle')));
        await tester.pumpAndSettle();
        expect(find.text('每年自动续费'), findsNothing);
      },
    );

    testWidgets('editing an existing record does not offer the toggle', (
      tester,
    ) async {
      final record = TransactionRecord(
        id: 'tx_existing',
        amount: 12,
        type: CategoryType.expense,
        categoryId: catProvider.expenseCategories.first.id,
        categoryName: catProvider.expenseCategories.first.name,
        name: '午餐',
        dateTime: DateTime(2026, 4, 10, 12, 0),
      );

      await tester.pumpWidget(
        wrapRecordScreen(AddRecordScreen(initialRecord: record)),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('recurring_section')), findsNothing);
      expect(find.text('设为自动续费'), findsNothing);
    });
  });
}
