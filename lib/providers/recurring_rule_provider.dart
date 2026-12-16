import 'package:flutter/foundation.dart' hide Category;
import 'package:uuid/uuid.dart';

import '../data/database_helper.dart';
import '../models/category.dart';
import '../models/recurring_rule.dart';
import '../services/recurring_rule_engine.dart';

/// 自动续费规则状态管理：加载、新增 / 修改、启停与删除。
///
/// 到期自动记账不由本类触发，而是在 TransactionProvider 加载月记录时
/// 调用 [RecurringRuleEngine] 统一处理，保证启动、回前台、增删改规则后都会补记。
class RecurringRuleProvider extends ChangeNotifier {
  final DatabaseHelper _db = DatabaseHelper.instance;
  final Uuid _uuid = const Uuid();

  List<RecurringRule> _rules = [];
  bool _isLoading = true;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  /// 全部规则，按「下次扣款日期」升序排列，已暂停的排在最后。
  List<RecurringRule> get rules => _rules;
  bool get isLoading => _isLoading;
  int get enabledRulesCount => _rules.where((r) => r.isEnabled).length;

  Future<void> loadRules() async {
    _isLoading = true;
    _safeNotify();

    try {
      final rules = await _db.getAllRecurringRules();
      final today = DateTime.now();
      int compare(RecurringRule a, RecurringRule b) {
        if (a.isEnabled != b.isEnabled) return a.isEnabled ? -1 : 1;
        final nextA = RecurringRuleEngine.nextChargeDate(a, today: today);
        final nextB = RecurringRuleEngine.nextChargeDate(b, today: today);
        if (nextA == null && nextB == null) return a.createdAt.compareTo(b.createdAt);
        if (nextA == null) return 1;
        if (nextB == null) return -1;
        final byDate = nextA.compareTo(nextB);
        return byDate != 0 ? byDate : a.createdAt.compareTo(b.createdAt);
      }

      rules.sort(compare);
      _rules = rules;
    } catch (e) {
      debugPrint('Error loading recurring rules: $e');
      _rules = [];
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  /// 保存规则草稿：id 为空视为新增，否则更新已有规则。
  ///
  /// 若修改后生效日期早于原生效日期，则重置扣款游标，
  /// 以便把新增范围内的历史扣款补记出来（已存在的记录不会重复）。
  Future<RecurringRule> saveRule(RecurringRule draft) async {
    final RecurringRule saved;
    if (draft.id.isEmpty) {
      saved = draft.copyWith(id: 'rec_${_uuid.v4()}', createdAt: DateTime.now());
      await _db.insertRecurringRule(saved);
    } else {
      var next = draft;
      RecurringRule? existing;
      for (final rule in _rules) {
        if (rule.id == draft.id) {
          existing = rule;
          break;
        }
      }
      if (existing != null) {
        final newStart = RecurringRuleEngine.dateOnly(draft.startDate);
        final oldStart = RecurringRuleEngine.dateOnly(existing.startDate);
        if (newStart.isBefore(oldStart)) {
          next = draft.copyWith(clearLastChargedAt: true);
        }
      }
      saved = next;
      await _db.updateRecurringRule(saved);
    }
    await loadRules();
    return saved;
  }

  Future<void> toggleRule(String id, bool isEnabled) async {
    for (final rule in _rules) {
      if (rule.id == id) {
        await _db.updateRecurringRule(rule.copyWith(isEnabled: isEnabled));
        await loadRules();
        return;
      }
    }
  }

  Future<void> deleteRule(String id) async {
    await _db.deleteRecurringRule(id);
    await loadRules();
  }

  /// 根据一笔刚保存的记录创建自动续费规则：
  /// 以该记录的日期作为扣款日与生效日期，并把游标设为该日期，
  /// 避免刚记录的这一笔被立刻再自动记一次。
  Future<RecurringRule> addRuleFromRecord({
    required String name,
    required double amount,
    required CategoryType type,
    required String categoryId,
    required String categoryName,
    required RecurringFrequency frequency,
    required DateTime chargeDate,
    String? remark,
  }) async {
    final day = RecurringRuleEngine.dateOnly(chargeDate);
    final rule = RecurringRule(
      id: 'rec_${_uuid.v4()}',
      name: name,
      amount: amount,
      type: type,
      categoryId: categoryId,
      categoryName: categoryName,
      frequency: frequency,
      dayOfMonth: day.day,
      monthOfYear: day.month,
      startDate: day,
      remark: remark,
      lastChargedAt: day,
    );
    await _db.insertRecurringRule(rule);
    await loadRules();
    return rule;
  }
}
