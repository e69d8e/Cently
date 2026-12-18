import 'package:flutter/foundation.dart' hide Category;
import 'package:uuid/uuid.dart';

import '../data/database_helper.dart';
import '../models/category.dart';
import '../models/category_rule.dart';

/// 自动分类规则状态管理：负责加载、增删改、启停、排序与恢复默认规则
class CategoryRuleProvider extends ChangeNotifier {
  final DatabaseHelper _db = DatabaseHelper.instance;
  final Uuid _uuid = const Uuid();

  List<CategoryRule> _rules = [];
  List<CategoryRule> _expenseRules = [];
  List<CategoryRule> _incomeRules = [];
  bool _isLoading = true;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  List<CategoryRule> get rules => _rules;
  List<CategoryRule> get expenseRules => _expenseRules;
  List<CategoryRule> get incomeRules => _incomeRules;
  bool get isLoading => _isLoading;

  int get enabledRulesCount => _rules.where((r) => r.isEnabled).length;

  void _rebuildCaches() {
    _expenseRules = _rules
        .where((r) => r.type == CategoryType.expense)
        .toList(growable: false);
    _incomeRules = _rules
        .where((r) => r.type == CategoryType.income)
        .toList(growable: false);
  }

  Future<void> loadRules() async {
    _isLoading = true;
    _safeNotify();

    try {
      _rules = await _db.getAllCategoryRules();
      _rebuildCaches();
    } catch (e) {
      debugPrint('Error loading category rules: $e');
      _rules = [];
      _rebuildCaches();
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  /// 新增规则：默认插入同类型顶部（最高优先级），确保用户规则优先于内置默认规则
  Future<CategoryRule> addRule({
    required String keyword,
    required CategoryType type,
    required String categoryId,
    RuleMatchField matchField = RuleMatchField.all,
    RuleBillSource billSource = RuleBillSource.all,
    String? targetName,
    bool isRegex = false,
    bool isEnabled = true,
  }) async {
    final sameTypeRules = _rules.where((r) => r.type == type).toList();
    final minPriority = sameTypeRules.isEmpty
        ? 0
        : sameTypeRules.map((r) => r.priority).reduce((a, b) => a < b ? a : b);

    final cleanedTargetName = targetName?.trim();
    final rule = CategoryRule(
      id: 'rule_${_uuid.v4()}',
      keyword: keyword.trim(),
      matchField: matchField,
      billSource: billSource,
      type: type,
      categoryId: categoryId,
      targetName: (cleanedTargetName != null && cleanedTargetName.isNotEmpty)
          ? cleanedTargetName
          : null,
      priority: minPriority - 1,
      isEnabled: isEnabled,
      isRegex: isRegex,
      isDefault: false,
      createdAt: DateTime.now(),
    );

    await _db.insertCategoryRule(rule);

    // 规范化同类型优先级为 0..N-1，保持新规则在最顶部
    final reindexed = <CategoryRule>[rule, ...sameTypeRules];
    final normalized = <CategoryRule>[
      for (int i = 0; i < reindexed.length; i++)
        reindexed[i].copyWith(priority: i),
    ];
    await _db.updateCategoryRulesOrder(normalized);

    final otherTypeRules = _rules.where((r) => r.type != type).toList();
    _rules = [...normalized, ...otherTypeRules]
      ..sort((a, b) {
        final cmp = a.priority.compareTo(b.priority);
        if (cmp != 0) return cmp;
        return a.createdAt.compareTo(b.createdAt);
      });
    _rebuildCaches();
    notifyListeners();

    return normalized.first;
  }

  Future<void> updateRule(CategoryRule rule) async {
    await _db.updateCategoryRule(rule);
    final index = _rules.indexWhere((r) => r.id == rule.id);
    if (index != -1) {
      _rules[index] = rule;
      _rebuildCaches();
      notifyListeners();
    } else {
      await loadRules();
    }
  }

  Future<void> toggleRule(String id, bool isEnabled) async {
    final index = _rules.indexWhere((r) => r.id == id);
    if (index == -1) return;
    final updated = _rules[index].copyWith(isEnabled: isEnabled);
    await updateRule(updated);
  }

  Future<void> deleteRule(String id) async {
    await _db.deleteCategoryRule(id);
    _rules.removeWhere((r) => r.id == id);
    _rebuildCaches();
    notifyListeners();
  }

  /// 调整同类型规则优先级排序（适配 Flutter 3.41+ ReorderableListView.onReorderItem，
  /// 其中 [newIndex] 已是移除 [oldIndex] 后的最终插入索引）。
  Future<void> reorderRules(
    CategoryType type,
    int oldIndex,
    int newIndex,
  ) async {
    final list = _rules.where((r) => r.type == type).toList();
    if (oldIndex < 0 || oldIndex >= list.length) return;
    if (newIndex < 0 || newIndex >= list.length || oldIndex == newIndex) return;

    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);

    final updatedList = <CategoryRule>[
      for (int i = 0; i < list.length; i++) list[i].copyWith(priority: i),
    ];

    await _db.updateCategoryRulesOrder(updatedList);

    final otherTypeRules = _rules.where((r) => r.type != type).toList();
    _rules = [...otherTypeRules, ...updatedList]
      ..sort((a, b) {
        final cmp = a.priority.compareTo(b.priority);
        if (cmp != 0) return cmp;
        return a.createdAt.compareTo(b.createdAt);
      });
    _rebuildCaches();
    notifyListeners();
  }

  Future<void> resetToDefault() async {
    _isLoading = true;
    notifyListeners();
    try {
      await _db.resetCategoryRulesToDefault();
      _rules = await _db.getAllCategoryRules();
      _rebuildCaches();
    } catch (e) {
      debugPrint('Error resetting category rules: $e');
      // 交由调用方提示失败，避免出错时仍显示「已恢复默认」。
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
