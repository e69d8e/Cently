import 'dart:convert';

import 'package:cently/data/database_helper.dart';
import 'package:cently/models/category.dart';
import 'package:cently/models/transaction_record.dart';
import 'package:cently/providers/transaction_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 备份导入的“合并追加 / 完全覆盖 / 单月覆盖”语义。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late TransactionProvider txProvider;
  final helper = DatabaseHelper.instance;

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 8,
      onCreate: (db, version) => helper.createDBForTesting(db),
    );
    DatabaseHelper.setDatabaseForTesting(db);
    txProvider = TransactionProvider();
    await txProvider.loadCurrentMonth();
  });

  tearDown(() async {
    txProvider.dispose();
    DatabaseHelper.setDatabaseForTesting(null);
    await db.close();
  });

  Future<TransactionRecord> add(String name, double amount, DateTime date) =>
      txProvider.addTransaction(
        amount: amount,
        type: CategoryType.expense,
        categoryId: 'cat_exp_food',
        categoryName: '餐饮',
        name: name,
        dateTime: date,
      );

  TransactionRecord fromBackup(String id, double amount, DateTime date) {
    return TransactionRecord(
      id: id,
      amount: amount,
      type: CategoryType.expense,
      categoryId: 'cat_exp_food',
      categoryName: '餐饮',
      name: '外卖',
      dateTime: date,
      createdAt: date,
    );
  }

  Map<String, dynamic> withExtraRecord(String json, TransactionRecord extra) {
    final decoded = jsonDecode(json) as Map<String, dynamic>;
    (decoded['transactions'] as List).add(extra.toMap());
    return decoded;
  }

  test('合并导入保留本机同 ID 的记录（含回收站里的），只追加备份里本机没有的记录', () async {
    final kept = await add('早餐', 12, DateTime(2026, 3, 2));
    final removed = await add('打车', 30, DateTime(2026, 3, 3));
    final backup = await txProvider.exportAsJson();

    // 备份之后：本机改了金额、把一条移进了回收站，还新增了一条备份里没有的记录。
    await txProvider.updateTransaction(kept.copyWith(amount: 99));
    await txProvider.deleteTransaction(removed.id);
    await add('咖啡', 20, DateTime(2026, 3, 4));

    final data = withExtraRecord(
      backup,
      fromBackup('tx_from_backup', 45, DateTime(2026, 3, 5)),
    );
    final summary = await txProvider.importFromJson(jsonEncode(data));

    expect(summary.isSuccess, isTrue, reason: summary.message);
    expect(summary.transactionsCount, 1);
    expect(summary.skippedTransactionsCount, 2);

    final active = await helper.getAllTransactions();
    expect(active.map((r) => r.name).toSet(), {'早餐', '咖啡', '外卖'});
    expect(active.firstWhere((r) => r.id == kept.id).amount, 99);
    expect(await helper.getDeletedTransactions(), hasLength(1));
    expect((await helper.getDeletedTransactions()).single.id, removed.id);
  });

  test('完全覆盖以备份为准，本机备份之后的修改会被还原', () async {
    final kept = await add('早餐', 12, DateTime(2026, 3, 2));
    final backup = await txProvider.exportAsJson();
    await txProvider.updateTransaction(kept.copyWith(amount: 99));
    await add('咖啡', 20, DateTime(2026, 3, 4));

    final summary = await txProvider.importFromJson(backup, overwrite: true);

    expect(summary.isSuccess, isTrue, reason: summary.message);
    expect(summary.transactionsCount, 1);
    expect(summary.skippedTransactionsCount, 0);
    final active = await helper.getAllTransactions();
    expect(active, hasLength(1));
    expect(active.single.amount, 12);
  });

  test('单月覆盖只替换目标月份的账单，其他月份与分类保留', () async {
    final march = await add('早餐', 12, DateTime(2026, 3, 2));
    final backup = await txProvider.exportAsJson();
    await txProvider.updateTransaction(march.copyWith(amount: 99));
    final april = await add('电影', 60, DateTime(2026, 4, 2));

    final summary = await helper.importBackupData(
      jsonDecode(backup) as Map<String, dynamic>,
      overwrite: true,
      targetMonth: DateTime(2026, 3),
    );

    expect(summary.isSuccess, isTrue, reason: summary.message);
    final active = await helper.getAllTransactions();
    expect(active.map((r) => r.name).toSet(), {'早餐', '电影'});
    expect(active.firstWhere((r) => r.id == march.id).amount, 12);
    expect(active.any((r) => r.id == april.id), isTrue);
  });

  test('单月覆盖保留备份后移到其他月份的同 ID 记录', () async {
    final march = await add('早餐', 12, DateTime(2026, 3, 2));
    final backup = await txProvider.exportAsJson(month: DateTime(2026, 3));
    await txProvider.updateTransaction(
      march.copyWith(amount: 99, dateTime: DateTime(2026, 4, 2)),
    );

    final data = withExtraRecord(
      backup,
      fromBackup('tx_new_march', 45, DateTime(2026, 3, 5)),
    );
    final summary = await helper.importBackupData(
      data,
      overwrite: true,
      targetMonth: DateTime(2026, 3),
    );

    expect(summary.isSuccess, isTrue, reason: summary.message);
    expect(summary.transactionsCount, 1);
    expect(summary.skippedTransactionsCount, 1);
    final active = await helper.getAllTransactions();
    final moved = active.singleWhere((r) => r.id == march.id);
    expect(moved.amount, 99);
    expect(moved.dateTime, DateTime(2026, 4, 2));
    expect(active.singleWhere((r) => r.id == 'tx_new_march').amount, 45);
  });

  test('单月覆盖不会用备份月外旧行替换已移入目标月的本机记录', () async {
    final april = await add('电影', 60, DateTime(2026, 4, 2));
    final backup = await txProvider.exportAsJson();
    await txProvider.updateTransaction(
      april.copyWith(amount: 99, dateTime: DateTime(2026, 3, 5)),
    );

    final data = withExtraRecord(
      backup,
      fromBackup('tx_new_april', 45, DateTime(2026, 4, 5)),
    );
    final summary = await helper.importBackupData(
      data,
      overwrite: true,
      targetMonth: DateTime(2026, 3),
    );

    expect(summary.isSuccess, isTrue, reason: summary.message);
    expect(summary.transactionsCount, 1);
    expect(summary.skippedTransactionsCount, 1);
    final active = await helper.getAllTransactions();
    final moved = active.singleWhere((r) => r.id == april.id);
    expect(moved.amount, 99);
    expect(moved.dateTime, DateTime(2026, 3, 5));
    expect(active.singleWhere((r) => r.id == 'tx_new_april').amount, 45);
  });
}
