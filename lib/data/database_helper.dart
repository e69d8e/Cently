import 'dart:io';

import 'package:flutter/foundation.dart' hide Category;
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import '../models/category.dart';
import '../models/category_rule.dart';
import '../models/preset_item.dart';
import '../models/recurring_rule.dart';
import '../models/transaction_record.dart';
import 'default_data.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;
  static Future<Database>? _initFuture;

  DatabaseHelper._init();

  @visibleForTesting
  static void setDatabaseForTesting(Database? db) {
    _database = db;
    _initFuture = db != null ? Future.value(db) : null;
  }

  @visibleForTesting
  Future<void> createDBForTesting(Database db) async {
    await _createDB(db, 8);
  }

  @visibleForTesting
  Future<void> upgradeDBForTesting(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    await _onUpgradeDB(db, oldVersion, newVersion);
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    try {
      _initFuture ??= _initDB('cently_bookkeeping.db');
      _database = await _initFuture;
      return _database!;
    } catch (e) {
      _initFuture = null;
      rethrow;
    }
  }

  Future<Database> _initDB(String filePath) async {
    String path;
    if (kIsWeb) {
      databaseFactory = databaseFactoryFfiWeb;
      path = filePath;
    } else {
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
      }
      final dbFolder = await getApplicationDocumentsDirectory();
      path = join(dbFolder.path, filePath);
    }

    return await openDatabase(
      path,
      version: 8,
      onConfigure: _configureDB,
      onCreate: _createDB,
      onUpgrade: _onUpgradeDB,
    );
  }

  Future<void> _configureDB(Database db) async {
    // Enable SQLite foreign key constraint support and high-performance caching pragmas
    await db.execute('PRAGMA foreign_keys = ON;');
    await db.execute('PRAGMA synchronous = NORMAL;');
    await db.execute('PRAGMA temp_store = MEMORY;');
    await db.execute('PRAGMA cache_size = -2000;');
  }

  Future<void> _onUpgradeDB(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute(
        'ALTER TABLE transactions ADD COLUMN deletedAt INTEGER;',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_transactions_deletedAt ON transactions(deletedAt);',
      );
    }
    if (oldVersion < 3) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_transactions_deleted_timestamp ON transactions(deletedAt, timestamp);',
      );
    }
    if (oldVersion < 4) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_transactions_cat_deleted ON transactions(categoryId, deletedAt);',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_transactions_type_deleted ON transactions(type, deletedAt);',
      );
    }
    if (oldVersion < 5) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_transactions_active_order ON transactions(deletedAt, timestamp DESC, createdAt DESC);',
      );
    }
    if (oldVersion < 6) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS app_settings (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL
        )
      ''');
    }
    if (oldVersion < 7) {
      // 1. 为 transactions 追加外部账单单号/指纹列（防重复导入）
      final cols = await db.rawQuery('PRAGMA table_info(transactions)');
      final hasExternalId = cols.any((c) => c['name'] == 'externalId');
      if (!hasExternalId) {
        await db.execute(
          'ALTER TABLE transactions ADD COLUMN externalId TEXT;',
        );
      }
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_transactions_externalId ON transactions(externalId);',
      );

      // 2. 新增自动分类规则表
      await db.execute('''
        CREATE TABLE IF NOT EXISTS category_rules (
          id TEXT PRIMARY KEY,
          keyword TEXT NOT NULL,
          matchField TEXT NOT NULL,
          billSource TEXT NOT NULL,
          type TEXT NOT NULL,
          categoryId TEXT NOT NULL,
          targetName TEXT,
          priority INTEGER NOT NULL,
          isEnabled INTEGER NOT NULL,
          isRegex INTEGER NOT NULL,
          isDefault INTEGER NOT NULL,
          createdAt INTEGER NOT NULL
        )
      ''');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_category_rules_priority ON category_rules(type, isEnabled, priority ASC);',
      );
      await _seedDefaultCategoryRules(db);
    }

    if (oldVersion < 8) {
      // 自动续费规则表（到期自动记账）
      await _createRecurringRulesTable(db);
    }
  }

  Future<void> _createDB(Database db, int version) async {
    // 1. Categories table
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

    // 2. Preset items table
    await db.execute('''
      CREATE TABLE preset_items (
        id TEXT PRIMARY KEY,
        categoryId TEXT NOT NULL,
        name TEXT NOT NULL,
        sortOrder INTEGER NOT NULL,
        isDefault INTEGER NOT NULL,
        FOREIGN KEY (categoryId) REFERENCES categories (id) ON DELETE CASCADE
      )
    ''');

    // 3. Transactions table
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
        deletedAt INTEGER,
        externalId TEXT
      )
    ''');

    // 4. App settings key-value store (theme mode and other lightweight preferences)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    // 5. Auto-categorization rules table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS category_rules (
        id TEXT PRIMARY KEY,
        keyword TEXT NOT NULL,
        matchField TEXT NOT NULL,
        billSource TEXT NOT NULL,
        type TEXT NOT NULL,
        categoryId TEXT NOT NULL,
        targetName TEXT,
        priority INTEGER NOT NULL,
        isEnabled INTEGER NOT NULL,
        isRegex INTEGER NOT NULL,
        isDefault INTEGER NOT NULL,
        createdAt INTEGER NOT NULL
      )
    ''');

    // 6. Recurring rules table (auto-renew, auto-record on due dates)
    await _createRecurringRulesTable(db);

    // 7. Create indices for high-frequency queries
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_transactions_timestamp ON transactions(timestamp);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_transactions_categoryId ON transactions(categoryId);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_transactions_deletedAt ON transactions(deletedAt);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_transactions_deleted_timestamp ON transactions(deletedAt, timestamp);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_transactions_cat_deleted ON transactions(categoryId, deletedAt);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_transactions_type_deleted ON transactions(type, deletedAt);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_transactions_active_order ON transactions(deletedAt, timestamp DESC, createdAt DESC);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_transactions_externalId ON transactions(externalId);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_preset_items_categoryId ON preset_items(categoryId);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_category_rules_priority ON category_rules(type, isEnabled, priority ASC);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_recurring_rules_enabled ON recurring_rules(isEnabled);',
    );

    // Seed default data
    await _seedDefaultData(db);
  }

  /// 自动续费规则表；全新安装与 v7 -> v8 迁移共用。
  Future<void> _createRecurringRulesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS recurring_rules (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        amount REAL NOT NULL,
        type TEXT NOT NULL,
        categoryId TEXT NOT NULL,
        categoryName TEXT NOT NULL,
        frequency TEXT NOT NULL,
        dayOfMonth INTEGER NOT NULL,
        monthOfYear INTEGER NOT NULL,
        startDate INTEGER NOT NULL,
        remark TEXT,
        isEnabled INTEGER NOT NULL,
        lastChargedAt INTEGER,
        createdAt INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_recurring_rules_enabled ON recurring_rules(isEnabled);',
    );
  }

  Future<void> _seedDefaultData(Database db) async {
    final batch = db.batch();
    for (final cat in DefaultData.getDefaultCategories()) {
      batch.insert(
        'categories',
        cat.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    for (final item in DefaultData.getDefaultPresetItems()) {
      batch.insert(
        'preset_items',
        item.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
    await _seedDefaultCategoryRules(db);
  }

  Future<void> _seedDefaultCategoryRules(Database db) async {
    final existingCount = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM category_rules'),
    );
    if (existingCount != null && existingCount > 0) return;

    final batch = db.batch();
    for (final rule in DefaultData.getDefaultCategoryRules()) {
      batch.insert(
        'category_rules',
        rule.toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    await batch.commit(noResult: true);
  }

  // =================== CATEGORIES ===================

  Future<List<Category>> getAllCategories() async {
    final db = await database;
    final result = await db.query('categories', orderBy: 'sortOrder ASC');
    return result.map((map) => Category.fromMap(map)).toList();
  }

  Future<int> insertCategory(Category category) async {
    final db = await database;
    return await db.insert(
      'categories',
      category.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> updateCategory(Category category) async {
    final db = await database;
    return await db.update(
      'categories',
      category.toMap(),
      where: 'id = ?',
      whereArgs: [category.id],
    );
  }

  Future<int> deleteCategory(String categoryId) async {
    final db = await database;
    // Delete associated presets
    await db.delete(
      'preset_items',
      where: 'categoryId = ?',
      whereArgs: [categoryId],
    );
    return await db.delete(
      'categories',
      where: 'id = ?',
      whereArgs: [categoryId],
    );
  }

  // =================== PRESET ITEMS ===================

  Future<List<PresetItem>> getAllPresetItems() async {
    final db = await database;
    final result = await db.query('preset_items', orderBy: 'sortOrder ASC');
    return result.map((map) => PresetItem.fromMap(map)).toList();
  }

  Future<List<PresetItem>> getPresetItemsByCategory(String categoryId) async {
    final db = await database;
    final result = await db.query(
      'preset_items',
      where: 'categoryId = ?',
      whereArgs: [categoryId],
      orderBy: 'sortOrder ASC',
    );
    return result.map((map) => PresetItem.fromMap(map)).toList();
  }

  Future<int> insertPresetItem(PresetItem item) async {
    final db = await database;
    return await db.insert(
      'preset_items',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> insertPresetItemsBatch(List<PresetItem> items) async {
    if (items.isEmpty) return;
    final db = await database;
    final batch = db.batch();
    for (final item in items) {
      batch.insert(
        'preset_items',
        item.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<int> updatePresetItem(PresetItem item) async {
    final db = await database;
    return await db.update(
      'preset_items',
      item.toMap(),
      where: 'id = ?',
      whereArgs: [item.id],
    );
  }

  Future<int> deletePresetItem(String id) async {
    final db = await database;
    return await db.delete('preset_items', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> updatePresetItemsOrder(List<PresetItem> items) async {
    final db = await database;
    final batch = db.batch();
    for (int i = 0; i < items.length; i++) {
      final updated = items[i].copyWith(sortOrder: i);
      batch.update(
        'preset_items',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [updated.id],
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> updateCategoriesOrder(List<Category> categories) async {
    final db = await database;
    final batch = db.batch();
    for (int i = 0; i < categories.length; i++) {
      final updated = categories[i].copyWith(sortOrder: i);
      batch.update(
        'categories',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [updated.id],
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> resetCategoriesAndPresetsToDefault() async {
    final db = await database;
    await db.delete('preset_items');
    await db.delete('categories');
    final batch = db.batch();
    for (final cat in DefaultData.getDefaultCategories()) {
      batch.insert(
        'categories',
        cat.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    for (final item in DefaultData.getDefaultPresetItems()) {
      batch.insert(
        'preset_items',
        item.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  // =================== CATEGORY RULES ===================

  Future<List<CategoryRule>> getAllCategoryRules() async {
    final db = await database;
    final result = await db.query(
      'category_rules',
      orderBy: 'priority ASC, createdAt ASC',
    );
    return result.map((map) => CategoryRule.fromMap(map)).toList();
  }

  Future<int> insertCategoryRule(CategoryRule rule) async {
    final db = await database;
    return await db.insert(
      'category_rules',
      rule.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> updateCategoryRule(CategoryRule rule) async {
    final db = await database;
    return await db.update(
      'category_rules',
      rule.toMap(),
      where: 'id = ?',
      whereArgs: [rule.id],
    );
  }

  Future<int> deleteCategoryRule(String id) async {
    final db = await database;
    return await db.delete('category_rules', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> updateCategoryRulesOrder(List<CategoryRule> rules) async {
    if (rules.isEmpty) return;
    final db = await database;
    final batch = db.batch();
    for (int i = 0; i < rules.length; i++) {
      final updated = rules[i].copyWith(priority: i);
      batch.update(
        'category_rules',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [updated.id],
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> resetCategoryRulesToDefault() async {
    final db = await database;
    await db.delete('category_rules');
    await _seedDefaultCategoryRules(db);
  }

  // =================== RECURRING RULES (自动续费) ===================

  Future<List<RecurringRule>> getAllRecurringRules({
    bool enabledOnly = false,
  }) async {
    final db = await database;
    final result = await db.query(
      'recurring_rules',
      where: enabledOnly ? 'isEnabled = 1' : null,
      orderBy: 'createdAt ASC',
    );
    return result.map((map) => RecurringRule.fromMap(map)).toList();
  }

  Future<int> insertRecurringRule(RecurringRule rule) async {
    final db = await database;
    return db.insert(
      'recurring_rules',
      rule.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> updateRecurringRule(RecurringRule rule) async {
    final db = await database;
    return db.update(
      'recurring_rules',
      rule.toMap(),
      where: 'id = ?',
      whereArgs: [rule.id],
    );
  }

  /// 仅推进「最近已处理扣款日期」游标，避免覆盖其他字段。
  Future<int> updateRecurringRuleLastChargedAt(String id, DateTime date) async {
    final db = await database;
    return db.update(
      'recurring_rules',
      {
        'lastChargedAt': DateTime(
          date.year,
          date.month,
          date.day,
        ).millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> deleteRecurringRule(String id) async {
    final db = await database;
    return db.delete('recurring_rules', where: 'id = ?', whereArgs: [id]);
  }

  /// 是否存在（含回收站中）带有指定外部标识的记录，用于防止自动续费重复记账。
  Future<bool> hasTransactionWithExternalId(String externalId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS count FROM transactions WHERE externalId = ?',
      [externalId],
    );
    return (Sqflite.firstIntValue(result) ?? 0) > 0;
  }

  // =================== TRANSACTIONS ===================

  Future<int> insertTransaction(TransactionRecord record) async {
    final db = await database;
    return await db.insert(
      'transactions',
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 批量写入多笔账单（单事务执行，供微信/支付宝 CSV 一键导入使用）
  Future<void> insertTransactionsBatch(List<TransactionRecord> records) async {
    if (records.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final record in records) {
        batch.insert(
          'transactions',
          record.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  /// 获取所有活跃账单（未删除）的外部单号集合，用于精准去重
  Future<Set<String>> getActiveExternalIds() async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      columns: ['externalId'],
      where: 'deletedAt IS NULL AND externalId IS NOT NULL AND externalId != ?',
      whereArgs: [''],
    );
    return rows
        .map((r) => r['externalId'] as String?)
        .whereType<String>()
        .toSet();
  }

  /// 获取指定时间窗口内的活跃账单（用于疑似重复软检测）
  Future<List<TransactionRecord>> getActiveTransactionsInRange(
    DateTime start,
    DateTime end,
  ) async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      where: 'deletedAt IS NULL AND timestamp >= ? AND timestamp <= ?',
      whereArgs: [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
    );
    return rows.map((map) => TransactionRecord.fromMap(map)).toList();
  }

  Future<int> updateTransaction(TransactionRecord record) async {
    final db = await database;
    return await db.update(
      'transactions',
      record.toMap(),
      where: 'id = ?',
      whereArgs: [record.id],
    );
  }

  /// Soft deletes a transaction and records deletion timestamp for 30-day retention
  Future<int> softDeleteTransaction(String id, {DateTime? deletedAt}) async {
    final db = await database;
    final deleteTime = (deletedAt ?? DateTime.now()).millisecondsSinceEpoch;
    return await db.update(
      'transactions',
      {'deletedAt': deleteTime},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Alias for softDeleteTransaction to ensure safety
  Future<int> deleteTransaction(String id) async {
    return await softDeleteTransaction(id);
  }

  /// Restores a soft-deleted transaction from recycle bin
  Future<int> restoreTransaction(String id) async {
    final db = await database;
    return await db.update(
      'transactions',
      {'deletedAt': null},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Restores all deleted transactions from recycle bin
  Future<int> restoreAllTransactions() async {
    final db = await database;
    return await db.update('transactions', {
      'deletedAt': null,
    }, where: 'deletedAt IS NOT NULL');
  }

  /// Permanently deletes a transaction from SQLite
  Future<int> permanentlyDeleteTransaction(String id) async {
    final db = await database;
    return await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
  }

  /// Clears all transactions in recycle bin permanently
  Future<int> clearRecycleBin() async {
    final db = await database;
    return await db.delete('transactions', where: 'deletedAt IS NOT NULL');
  }

  /// Automatically cleans up transactions deleted more than [retentionDays] (default: 30) days ago
  Future<int> cleanupExpiredDeletedTransactions({
    int retentionDays = 30,
  }) async {
    final db = await database;
    final threshold = DateTime.now()
        .subtract(Duration(days: retentionDays))
        .millisecondsSinceEpoch;
    return await db.delete(
      'transactions',
      where: 'deletedAt IS NOT NULL AND deletedAt < ?',
      whereArgs: [threshold],
    );
  }

  /// Retrieves all deleted transactions sorted by deletion time (latest first)
  Future<List<TransactionRecord>> getDeletedTransactions() async {
    final db = await database;
    final result = await db.query(
      'transactions',
      where: 'deletedAt IS NOT NULL',
      orderBy: 'deletedAt DESC, timestamp DESC',
    );
    return result.map((map) => TransactionRecord.fromMap(map)).toList();
  }

  /// Retrieves the total count of deleted transactions currently in recycle bin
  Future<int> getDeletedTransactionsCount() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM transactions WHERE deletedAt IS NOT NULL',
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<List<TransactionRecord>> getTransactionsByMonth(DateTime month) async {
    final db = await database;
    final startOfMonth = DateTime(month.year, month.month, 1);
    final startOfNextMonth = DateTime(month.year, month.month + 1, 1);

    final result = await db.query(
      'transactions',
      where: 'deletedAt IS NULL AND timestamp >= ? AND timestamp < ?',
      whereArgs: [
        startOfMonth.millisecondsSinceEpoch,
        startOfNextMonth.millisecondsSinceEpoch,
      ],
      orderBy: 'timestamp DESC, createdAt DESC',
    );
    return result.map((map) => TransactionRecord.fromMap(map)).toList();
  }

  Future<List<TransactionRecord>> getTransactionsByYear(int year) async {
    final db = await database;
    final startOfYear = DateTime(year, 1, 1);
    final startOfNextYear = DateTime(year + 1, 1, 1);

    final result = await db.query(
      'transactions',
      where: 'deletedAt IS NULL AND timestamp >= ? AND timestamp < ?',
      whereArgs: [
        startOfYear.millisecondsSinceEpoch,
        startOfNextYear.millisecondsSinceEpoch,
      ],
      orderBy: 'timestamp DESC, createdAt DESC',
    );
    return result.map((map) => TransactionRecord.fromMap(map)).toList();
  }

  Future<List<TransactionRecord>> getAllTransactions() async {
    final db = await database;
    final result = await db.query(
      'transactions',
      where: 'deletedAt IS NULL',
      orderBy: 'timestamp DESC, createdAt DESC',
    );
    return result.map((map) => TransactionRecord.fromMap(map)).toList();
  }

  /// Retrieves total count of active (non-deleted) transactions across all time
  Future<int> getTotalTransactionsCount() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM transactions WHERE deletedAt IS NULL',
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// Retrieves count of active (non-deleted) transactions for a specific month
  Future<int> getTransactionsCountByMonth(DateTime month) async {
    final db = await database;
    final startOfMonth = DateTime(month.year, month.month, 1);
    final startOfNextMonth = DateTime(month.year, month.month + 1, 1);

    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM transactions WHERE deletedAt IS NULL AND timestamp >= ? AND timestamp < ?',
      [
        startOfMonth.millisecondsSinceEpoch,
        startOfNextMonth.millisecondsSinceEpoch,
      ],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<int> countTransactionsByCategory(String categoryId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM transactions WHERE deletedAt IS NULL AND categoryId = ?',
      [categoryId],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// 导入备份。
  ///
  /// - `overwrite = true`（完全覆盖）：清空本机数据后用备份内容替换；若指定了 [targetMonth]，
  ///   只清空并覆盖该月的账单，其他月份、分类、预设与规则保持本机现状，
  ///   仅补齐备份里本机缺失的分类/预设（保证账单的归属分类存在）。
  /// - `overwrite = false`（合并追加）：所有表都只追加本机没有的行，同 ID 的现有数据
  ///   （包括回收站里的记录、备份之后改过的分类）保持不变。
  Future<ImportSummary> importBackupData(
    Map<String, dynamic> data, {
    bool overwrite = false,
    DateTime? targetMonth,
  }) async {
    final db = await database;
    try {
      final isMonthlyOverwrite = overwrite && targetMonth != null;
      // 这些表在同 ID 时保留本机数据，只追加新行。
      final keepExisting = !overwrite || isMonthlyOverwrite;
      final existingIds = await _existingRowIds(db);
      // 备份后，同 ID 的本机流水可能已被移到其他月份。单月覆盖只允许
      // 替换目标月内的现有行，绝不能把这些月外记录按备份日期写回旧月份。
      final existingOutsideMonthIds = <String>{};
      final existingInsideMonthRows = <String, Map<String, Object?>>{};
      final backupOutsideMonthIds = <String>{};
      if (isMonthlyOverwrite) {
        final startOfMonth = DateTime(targetMonth.year, targetMonth.month, 1);
        final startOfNextMonth = DateTime(
          targetMonth.year,
          targetMonth.month + 1,
          1,
        );
        final rows = await db.query(
          'transactions',
          columns: ['id'],
          where: 'timestamp < ? OR timestamp >= ?',
          whereArgs: [
            startOfMonth.millisecondsSinceEpoch,
            startOfNextMonth.millisecondsSinceEpoch,
          ],
        );
        existingOutsideMonthIds.addAll(rows.map((row) => row['id'] as String));
        final targetMonthRows = await db.query(
          'transactions',
          where: 'timestamp >= ? AND timestamp < ?',
          whereArgs: [
            startOfMonth.millisecondsSinceEpoch,
            startOfNextMonth.millisecondsSinceEpoch,
          ],
        );
        for (final row in targetMonthRows) {
          existingInsideMonthRows[row['id'] as String] = row;
        }
        final backupTransactions = data['transactions'];
        if (backupTransactions is List) {
          for (final item in backupTransactions) {
            if (item is! Map) continue;
            final tx = TransactionRecord.fromMap(
              Map<String, dynamic>.from(item),
            );
            final timestamp = tx.dateTime.millisecondsSinceEpoch;
            if (timestamp < startOfMonth.millisecondsSinceEpoch ||
                timestamp >= startOfNextMonth.millisecondsSinceEpoch) {
              backupOutsideMonthIds.add(tx.id);
            }
          }
        }
      }

      final batch = db.batch();

      if (overwrite) {
        if (targetMonth != null) {
          // 单月覆盖：只清掉该月账单，其余数据不动。
          final startOfMonth = DateTime(targetMonth.year, targetMonth.month, 1);
          final startOfNextMonth = DateTime(
            targetMonth.year,
            targetMonth.month + 1,
            1,
          );
          // 若本机目标月记录在备份里已移到月外，该 ID 必须从 DELETE
          // 中排除；否则后面的冲突跳过会把本机修改版一并删掉。
          final protectedTargetMonthIds = existingInsideMonthRows.keys
              .where(backupOutsideMonthIds.contains)
              .toSet();
          if (protectedTargetMonthIds.isEmpty) {
            batch.delete(
              'transactions',
              where: 'timestamp >= ? AND timestamp < ?',
              whereArgs: [
                startOfMonth.millisecondsSinceEpoch,
                startOfNextMonth.millisecondsSinceEpoch,
              ],
            );
          } else {
            for (final id in existingInsideMonthRows.keys) {
              if (!protectedTargetMonthIds.contains(id)) {
                batch.delete('transactions', where: 'id = ?', whereArgs: [id]);
              }
            }
          }
        } else {
          batch.delete('transactions');
          batch.delete('preset_items');
          batch.delete('categories');
          if (data.containsKey('categoryRules') &&
              data['categoryRules'] is List) {
            batch.delete('category_rules');
          }
          if (data.containsKey('recurringRules') &&
              data['recurringRules'] is List) {
            batch.delete('recurring_rules');
          }
        }
      }

      final keepAlgorithm = keepExisting
          ? ConflictAlgorithm.ignore
          : ConflictAlgorithm.replace;

      int catCount = 0;
      if (data.containsKey('categories') && data['categories'] is List) {
        final catList = data['categories'] as List;
        for (final item in catList) {
          if (item is Map) {
            final cat = Category.fromMap(Map<String, dynamic>.from(item));
            batch.insert(
              'categories',
              cat.toMap(),
              conflictAlgorithm: keepAlgorithm,
            );
            if (!keepExisting || !existingIds['categories']!.contains(cat.id)) {
              catCount++;
            }
          }
        }
      }

      int presetCount = 0;
      if (data.containsKey('presetItems') && data['presetItems'] is List) {
        final presetList = data['presetItems'] as List;
        for (final item in presetList) {
          if (item is Map) {
            final preset = PresetItem.fromMap(Map<String, dynamic>.from(item));
            batch.insert(
              'preset_items',
              preset.toMap(),
              conflictAlgorithm: keepAlgorithm,
            );
            if (!keepExisting ||
                !existingIds['preset_items']!.contains(preset.id)) {
              presetCount++;
            }
          }
        }
      }

      int txCount = 0;
      int txSkipped = 0;
      if (data.containsKey('transactions') && data['transactions'] is List) {
        final txList = data['transactions'] as List;
        final startOfMonth = targetMonth == null
            ? null
            : DateTime(
                targetMonth.year,
                targetMonth.month,
                1,
              ).millisecondsSinceEpoch;
        final startOfNextMonth = targetMonth == null
            ? null
            : DateTime(
                targetMonth.year,
                targetMonth.month + 1,
                1,
              ).millisecondsSinceEpoch;
        for (final item in txList) {
          if (item is Map) {
            final tx = TransactionRecord.fromMap(
              Map<String, dynamic>.from(item),
            );
            final inTargetMonth =
                startOfMonth != null &&
                tx.dateTime.millisecondsSinceEpoch >= startOfMonth &&
                tx.dateTime.millisecondsSinceEpoch < startOfNextMonth!;
            // 单月覆盖只替换目标月份的账单，备份里其他月份的账单同样只追加、不覆盖。
            final replaceThis =
                overwrite && (!isMonthlyOverwrite || inTargetMonth);
            final alreadyExists = existingIds['transactions']!.contains(tx.id);
            if (isMonthlyOverwrite &&
                alreadyExists &&
                (!inTargetMonth || existingOutsideMonthIds.contains(tx.id))) {
              // 只有“本机与备份都在目标月”的同 ID 记录才允许替换。
              // 其余冲突都不能依赖 DELETE 后的 INSERT OR IGNORE：
              // 本机目标月行可能已被删，IGNORE 会错误插回备份里的月外旧行。
              txSkipped++;
              continue;
            }
            batch.insert(
              'transactions',
              tx.toMap(),
              conflictAlgorithm: replaceThis
                  ? ConflictAlgorithm.replace
                  : ConflictAlgorithm.ignore,
            );
            if (replaceThis || !alreadyExists) {
              txCount++;
            } else {
              txSkipped++;
            }
          }
        }
      }

      if (data.containsKey('categoryRules') && data['categoryRules'] is List) {
        final ruleList = data['categoryRules'] as List;
        for (final item in ruleList) {
          if (item is Map) {
            final rule = CategoryRule.fromMap(Map<String, dynamic>.from(item));
            batch.insert(
              'category_rules',
              rule.toMap(),
              conflictAlgorithm: keepAlgorithm,
            );
          }
        }
      }

      int recurringCount = 0;
      if (data.containsKey('recurringRules') &&
          data['recurringRules'] is List) {
        final recurringList = data['recurringRules'] as List;
        for (final item in recurringList) {
          if (item is Map) {
            final rule = RecurringRule.fromMap(Map<String, dynamic>.from(item));
            batch.insert(
              'recurring_rules',
              rule.toMap(),
              conflictAlgorithm: keepAlgorithm,
            );
            if (!keepExisting ||
                !existingIds['recurring_rules']!.contains(rule.id)) {
              recurringCount++;
            }
          }
        }
      }

      await batch.commit(noResult: true);

      return ImportSummary(
        categoriesCount: catCount,
        presetsCount: presetCount,
        transactionsCount: txCount,
        skippedTransactionsCount: txSkipped,
        recurringRulesCount: recurringCount,
        isSuccess: true,
      );
    } catch (e) {
      return ImportSummary(
        categoriesCount: 0,
        presetsCount: 0,
        transactionsCount: 0,
        isSuccess: false,
        message: e.toString(),
      );
    }
  }

  /// 读取各业务表现有的主键，导入时用来判断备份里的行是“新增”还是“已存在”。
  Future<Map<String, Set<String>>> _existingRowIds(Database db) async {
    final result = <String, Set<String>>{};
    for (final table in const [
      'categories',
      'preset_items',
      'transactions',
      'category_rules',
      'recurring_rules',
    ]) {
      final rows = await db.query(table, columns: ['id']);
      result[table] = rows.map((row) => row['id'] as String).toSet();
    }
    return result;
  }

  Future<void> clearAllTransactions() async {
    final db = await database;
    await db.delete('transactions');
  }

  Future<void> close() async {
    final db = await database;
    await db.close();
  }

  // =================== APP SETTINGS (Key-Value) ===================

  /// 读取轻量应用偏好设置（如主题模式）；不存在时返回 null
  Future<String?> getSetting(String key) async {
    final db = await database;
    final rows = await db.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  /// 写入轻量应用偏好设置（同 key 覆盖）
  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert('app_settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

class ImportSummary {
  final int categoriesCount;
  final int presetsCount;
  final int transactionsCount;

  /// 合并导入时因本机已存在同 ID 记录而保留现状、未写入的账单数量。
  final int skippedTransactionsCount;
  final int recurringRulesCount;
  final bool isSuccess;
  final String? message;

  ImportSummary({
    required this.categoriesCount,
    required this.presetsCount,
    required this.transactionsCount,
    this.skippedTransactionsCount = 0,
    this.recurringRulesCount = 0,
    required this.isSuccess,
    this.message,
  });
}
