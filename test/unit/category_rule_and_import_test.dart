import 'dart:convert';

import 'package:cently/data/database_helper.dart';
import 'package:cently/data/default_data.dart';
import 'package:cently/models/bill_import_item.dart';
import 'package:cently/models/category.dart';
import 'package:cently/models/category_rule.dart';
import 'package:cently/models/preset_item.dart';
import 'package:cently/models/transaction_record.dart';
import 'package:cently/providers/category_provider.dart';
import 'package:cently/providers/category_rule_provider.dart';
import 'package:cently/providers/transaction_provider.dart';
import 'package:cently/services/bill_csv_parser.dart';
import 'package:cently/services/category_rule_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Database v6 -> v7 Migration', () {
    test('upgrades cleanly without losing existing data and seeds default rules', () async {
      final db = await openDatabase(
        inMemoryDatabasePath,
        version: 6,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE categories (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              type TEXT NOT NULL,
              iconKey TEXT NOT NULL,
              colorValue INTEGER NOT NULL,
              sortOrder INTEGER NOT NULL,
              isDefault INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE preset_items (
              id TEXT PRIMARY KEY,
              categoryId TEXT NOT NULL,
              name TEXT NOT NULL,
              sortOrder INTEGER NOT NULL,
              isDefault INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE transactions (
              id TEXT PRIMARY KEY,
              amount REAL NOT NULL,
              type TEXT NOT NULL,
              categoryId TEXT NOT NULL,
              categoryName TEXT NOT NULL,
              name TEXT NOT NULL,
              timestamp INTEGER NOT NULL,
              remark TEXT,
              createdAt INTEGER NOT NULL,
              deletedAt INTEGER
            )
          ''');
          await db.execute('''
            CREATE TABLE app_settings (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL
            )
          ''');
          await db.insert('transactions', {
            'id': 'legacy_tx_1',
            'amount': 42.0,
            'type': 'expense',
            'categoryId': 'cat_exp_food',
            'categoryName': '餐饮',
            'name': '老账单',
            'timestamp': DateTime(2026, 7, 10, 12, 0).millisecondsSinceEpoch,
            'remark': '升级前记录',
            'createdAt': DateTime(2026, 7, 10, 12, 0).millisecondsSinceEpoch,
            'deletedAt': null,
          });
          await db.insert('app_settings', {'key': 'themeMode', 'value': 'dark'});
        },
      );

      // Run v6 -> v7 upgrade
      await DatabaseHelper.instance.upgradeDBForTesting(db, 6, 7);

      // 1. Existing records and settings preserved
      final txs = await db.query('transactions');
      expect(txs.length, 1);
      expect(txs.first['id'], 'legacy_tx_1');
      expect(txs.first['externalId'], isNull);

      final settings = await db.query('app_settings');
      expect(settings.first['value'], 'dark');

      // 2. externalId column accepts writes now
      await db.insert(
        'transactions',
        TransactionRecord(
          id: 'new_tx_ext',
          amount: 15.0,
          type: CategoryType.expense,
          categoryId: 'cat_exp_food',
          categoryName: '餐饮',
          name: '新导入',
          dateTime: DateTime(2026, 8, 1),
          externalId: 'wechat:999',
        ).toMap(),
      );
      final extRow = await db.query(
        'transactions',
        where: 'externalId = ?',
        whereArgs: ['wechat:999'],
      );
      expect(extRow.length, 1);

      // 3. category_rules table created and seeded
      final rules = await db.query('category_rules');
      expect(rules.length, DefaultData.getDefaultCategoryRules().length);

      await db.close();
    });
  });

  group('CategoryRuleEngine Tests', () {
    final categories = DefaultData.getDefaultCategories();
    final defaultRules = DefaultData.getDefaultCategoryRules();

    ParsedBillRow makeRow({
      BillSource source = BillSource.wechat,
      CategoryType type = CategoryType.expense,
      String counterparty = '',
      String goods = '',
      String platformCategory = '',
      double amount = 20.0,
      String externalId = 'wechat:1',
    }) {
      return ParsedBillRow(
        lineNumber: 1,
        source: source,
        dateTime: DateTime(2026, 8, 15, 12, 0),
        type: type,
        amount: amount,
        counterparty: counterparty,
        goods: goods,
        platformCategory: platformCategory,
        paymentMethod: '零钱',
        statusText: '支付成功',
        externalId: externalId,
        rawOrderId: '1',
        rawRemark: '',
      );
    }

    test('matches built-in rules accurately for common Chinese merchants and Alipay categories', () {
      final coffee = CategoryRuleEngine.matchRow(
        row: makeRow(counterparty: '瑞幸咖啡(中关村店)', goods: '生椰拿铁'),
        rules: defaultRules,
        categories: categories,
      );
      expect(coffee.categoryId, 'cat_exp_food');
      expect(coffee.isFallback, false);

      // 美团单车 should match transport, not food
      final bike = CategoryRuleEngine.matchRow(
        row: makeRow(counterparty: '美团单车', goods: '骑行卡'),
        rules: defaultRules,
        categories: categories,
      );
      expect(bike.categoryId, 'cat_exp_transport');

      // Alipay platformCategory fallback when merchant is unknown
      final alipayMedical = CategoryRuleEngine.matchRow(
        row: makeRow(
          source: BillSource.alipay,
          counterparty: '未知健康中心',
          goods: '服务费',
          platformCategory: '医疗健康',
        ),
        rules: defaultRules,
        categories: categories,
      );
      expect(alipayMedical.categoryId, 'cat_exp_medical');
      expect(alipayMedical.isFallback, false);

      // Income rule isolation
      final salary = CategoryRuleEngine.matchRow(
        row: makeRow(
          type: CategoryType.income,
          counterparty: '某某科技有限公司',
          goods: '八月工资代发',
        ),
        rules: defaultRules,
        categories: categories,
      );
      expect(salary.categoryId, 'cat_inc_salary');
      expect(salary.isFallback, false);
    });

    test('respects priority order, enabled flag, billSource, matchField, regex, and targetName', () {
      final customRules = [
        CategoryRule(
          id: 'r_disabled',
          keyword: '星巴克',
          type: CategoryType.expense,
          categoryId: 'cat_exp_entertainment',
          priority: 0,
          isEnabled: false,
        ),
        CategoryRule(
          id: 'r_alipay_only',
          keyword: '星巴克',
          billSource: RuleBillSource.alipay,
          type: CategoryType.expense,
          categoryId: 'cat_exp_gift',
          targetName: '请客咖啡',
          priority: 1,
        ),
        CategoryRule(
          id: 'r_regex',
          keyword: r'^星巴克.*拿铁$',
          matchField: RuleMatchField.goods,
          type: CategoryType.expense,
          categoryId: 'cat_exp_food',
          targetName: '每日拿铁',
          priority: 2,
          isRegex: true,
        ),
        CategoryRule(
          id: 'r_bad_regex',
          keyword: '[unclosed(',
          type: CategoryType.expense,
          categoryId: 'cat_exp_shopping',
          priority: 0,
          isRegex: true,
        ),
      ];

      // Alipay hits r_alipay_only (disabled & invalid regex safely skipped)
      final alipayRes = CategoryRuleEngine.matchRow(
        row: makeRow(
          source: BillSource.alipay,
          counterparty: '星巴克',
          goods: '星巴克冰拿铁',
        ),
        rules: customRules,
        categories: categories,
      );
      expect(alipayRes.categoryId, 'cat_exp_gift');
      expect(alipayRes.suggestedName, '请客咖啡');

      // WeChat skips r_alipay_only and hits r_regex on goods
      final wechatRes = CategoryRuleEngine.matchRow(
        row: makeRow(
          source: BillSource.wechat,
          counterparty: '门店A',
          goods: '星巴克冰拿铁',
        ),
        rules: customRules,
        categories: categories,
      );
      expect(wechatRes.categoryId, 'cat_exp_food');
      expect(wechatRes.suggestedName, '每日拿铁');
    });

    test('falls back to user preset items and finally default other category', () {
      final customCat = Category(
        id: 'cat_custom_pet',
        name: '宠物',
        type: CategoryType.expense,
        iconKey: 'pets',
        colorValue: 0xFFEA580C,
      );
      final allCats = [...categories, customCat];
      final presets = {
        'cat_custom_pet': [
          PresetItem(id: 'p1', categoryId: 'cat_custom_pet', name: '冻干猫粮'),
        ],
      };

      final presetHit = CategoryRuleEngine.matchRow(
        row: makeRow(counterparty: '萌宠小店', goods: '买冻干猫粮一袋'),
        rules: const [],
        categories: allCats,
        presetItemsMap: presets,
      );
      expect(presetHit.categoryId, 'cat_custom_pet');
      expect(presetHit.isFallback, false);
      expect(presetHit.reason, contains('预设'));

      final fallback = CategoryRuleEngine.matchRow(
        row: makeRow(counterparty: '完全未知商户XYZ', goods: '杂项'),
        rules: const [],
        categories: allCats,
        presetItemsMap: presets,
      );
      expect(fallback.categoryId, 'cat_exp_other');
      expect(fallback.isFallback, true);
    });

    test('extractSuggestedKeyword strips store branch parentheses and prefixes', () {
      expect(
        CategoryRuleEngine.extractSuggestedKeyword(
          makeRow(counterparty: '瑞幸咖啡(北京中关村店)'),
        ),
        '瑞幸咖啡',
      );
      expect(
        CategoryRuleEngine.extractSuggestedKeyword(
          makeRow(counterparty: '微信支付商户-山姆会员商店（亦庄店）'),
        ),
        '山姆会员商店',
      );
    });

    test('validateKeyword checks empty and regex syntax', () {
      expect(CategoryRuleEngine.validateKeyword('', isRegex: false), isNotNull);
      expect(
        CategoryRuleEngine.validateKeyword('瑞幸,星巴克', isRegex: false),
        isNull,
      );
      expect(
        CategoryRuleEngine.validateKeyword('[invalid(', isRegex: true),
        isNotNull,
      );
      expect(
        CategoryRuleEngine.validateKeyword(r'^(瑞幸|星巴克)', isRegex: true),
        isNull,
      );
    });
  });

  group('CategoryRuleProvider & End-to-End Import Integration', () {
    late Database db;
    late CategoryProvider catProvider;
    late CategoryRuleProvider ruleProvider;
    late TransactionProvider txProvider;

    setUp(() async {
      db = await openDatabase(
        inMemoryDatabasePath,
        version: 7,
        onCreate: (db, version) async {
          await DatabaseHelper.instance.createDBForTesting(db);
        },
      );
      DatabaseHelper.setDatabaseForTesting(db);

      catProvider = CategoryProvider();
      ruleProvider = CategoryRuleProvider();
      txProvider = TransactionProvider();
      await catProvider.loadData();
      await ruleProvider.loadRules();
      await txProvider.loadCurrentMonth();
    });

    tearDown(() async {
      DatabaseHelper.setDatabaseForTesting(null);
      await db.close();
    });

    test('CategoryRuleProvider supports add (at top), toggle, reorder, update, delete, reset', () async {
      final initialCount = ruleProvider.expenseRules.length;
      expect(initialCount > 0, true);

      // Add new custom rule -> placed at top (priority 0)
      final added = await ruleProvider.addRule(
        keyword: '专属咖啡店',
        type: CategoryType.expense,
        categoryId: 'cat_exp_food',
        targetName: '手冲咖啡',
      );
      expect(ruleProvider.expenseRules.length, initialCount + 1);
      expect(ruleProvider.expenseRules.first.id, added.id);

      // Toggle off
      await ruleProvider.toggleRule(added.id, false);
      expect(ruleProvider.expenseRules.first.isEnabled, false);

      // Reorder: move index 0 to index 1
      final secondId = ruleProvider.expenseRules[1].id;
      await ruleProvider.reorderRules(CategoryType.expense, 0, 1);
      expect(ruleProvider.expenseRules[0].id, secondId);
      expect(ruleProvider.expenseRules[1].id, added.id);

      // Update
      await ruleProvider.updateRule(
        ruleProvider.expenseRules[1].copyWith(keyword: '精品咖啡店'),
      );
      expect(ruleProvider.expenseRules[1].keyword, '精品咖啡店');

      // Delete
      await ruleProvider.deleteRule(added.id);
      expect(ruleProvider.expenseRules.length, initialCount);

      // Reset restores built-in defaults cleanly
      await ruleProvider.addRule(
        keyword: '临时测试规则',
        type: CategoryType.income,
        categoryId: 'cat_inc_other',
      );
      await ruleProvider.resetToDefault();
      expect(ruleProvider.rules.any((r) => r.keyword == '临时测试规则'), false);
      expect(ruleProvider.rules.length, DefaultData.getDefaultCategoryRules().length);
    });

    test('deduplication catches exact externalId, suspected manual match, and allows re-import after soft delete', () async {
      // Seed a manual transaction at 2026-08-15 12:31:00 for ¥28.50 (no externalId)
      await txProvider.addTransaction(
        amount: 28.50,
        type: CategoryType.expense,
        categoryId: 'cat_exp_food',
        categoryName: '餐饮',
        name: '手工记的午餐',
        dateTime: DateTime(2026, 8, 15, 12, 31, 0),
      );

      const csv = '''交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,交易单号,商户单号,备注
2026-08-15 12:30:22,商户消费,美团外卖,黄焖鸡米饭,支出,¥28.50,零钱,支付成功,WX_DEDUPE_1,M1,"/"
2026-08-16 08:30:00,商户消费,地铁出行,地铁票,支出,¥5.00,零钱,支付成功,WX_DEDUPE_2,M2,"/"
2026-08-16 08:30:00,商户消费,地铁出行,地铁票,支出,¥5.00,零钱,支付成功,WX_DEDUPE_2,M2,"/"
''';
      final parsed = BillCsvParser.parseContent(csv);
      expect(parsed.isSuccess, true);

      final ctx1 = await txProvider.loadImportDedupeContext(parsed.rows);
      final candidates1 = CategoryRuleEngine.buildCandidates(
        rows: parsed.rows,
        rules: ruleProvider.rules,
        categories: catProvider.categories,
        presetItemsMap: catProvider.presetItemsMap,
        dedupeContext: ctx1,
      );

      // Row 0 matches manual record within 2 minutes -> suspected duplicate (unselected)
      expect(candidates1[0].status, ImportItemStatus.duplicateSuspected);
      expect(candidates1[0].selected, false);

      // Row 1 is fresh -> ready (selected)
      expect(candidates1[1].status, ImportItemStatus.ready);
      expect(candidates1[1].selected, true);

      // Row 2 has same externalId as Row 1 inside same CSV -> duplicateExact (unselected)
      expect(candidates1[2].status, ImportItemStatus.duplicateExact);
      expect(candidates1[2].selected, false);

      // Import selected (only Row 1)
      final exec = await txProvider.importBillCandidates(candidates1);
      expect(exec.importedCount, 1);
      expect(exec.totalExpense, 5.0);
      expect(txProvider.selectedMonth, DateTime(2026, 8));

      // Re-parsing same CSV now marks Row 1 as duplicateExact too
      final ctx2 = await txProvider.loadImportDedupeContext(parsed.rows);
      final candidates2 = CategoryRuleEngine.buildCandidates(
        rows: parsed.rows,
        rules: ruleProvider.rules,
        categories: catProvider.categories,
        presetItemsMap: catProvider.presetItemsMap,
        dedupeContext: ctx2,
      );
      expect(candidates2[1].status, ImportItemStatus.duplicateExact);
      expect(candidates2[1].selected, false);

      // Soft-delete the imported transaction -> should become re-importable
      final importedRecord = txProvider.monthRecords.firstWhere(
        (r) => r.externalId == 'wechat:WX_DEDUPE_2',
      );
      await txProvider.deleteTransaction(importedRecord.id);

      final ctx3 = await txProvider.loadImportDedupeContext([parsed.rows[1]]);
      final candidates3 = CategoryRuleEngine.buildCandidates(
        rows: [parsed.rows[1]],
        rules: ruleProvider.rules,
        categories: catProvider.categories,
        presetItemsMap: catProvider.presetItemsMap,
        dedupeContext: ctx3,
      );
      expect(candidates3.first.status, ImportItemStatus.ready);
      expect(candidates3.first.selected, true);
    });

    test('JSON backup export and restore preserves custom category rules', () async {
      await ruleProvider.addRule(
        keyword: '我的专属测试商户',
        type: CategoryType.expense,
        categoryId: 'cat_exp_entertainment',
        targetName: '周末娱乐',
      );

      final jsonStr = await txProvider.exportAsJson();
      final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
      expect(decoded['categoryRules'], isA<List>());
      expect(
        (decoded['categoryRules'] as List).any(
          (r) => (r as Map)['keyword'] == '我的专属测试商户',
        ),
        true,
      );

      // Reset rules and import JSON backup back
      await ruleProvider.resetToDefault();
      expect(ruleProvider.rules.any((r) => r.keyword == '我的专属测试商户'), false);

      final summary = await txProvider.importFromJson(jsonStr, overwrite: true);
      expect(summary.isSuccess, true);
      await ruleProvider.loadRules();
      expect(ruleProvider.rules.any((r) => r.keyword == '我的专属测试商户'), true);
    });
  });
}
