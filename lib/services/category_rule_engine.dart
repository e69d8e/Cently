import '../models/bill_import_item.dart';
import '../models/category.dart';
import '../models/category_rule.dart';
import '../models/preset_item.dart';
import '../models/transaction_record.dart';

/// 导入去重上下文（由 TransactionProvider 从本地数据库加载）
class ImportDedupeContext {
  final Set<String> activeExternalIds;
  final List<TransactionRecord> nearbyActiveRecords;

  const ImportDedupeContext({
    this.activeExternalIds = const {},
    this.nearbyActiveRecords = const [],
  });
}

/// 自动分类规则引擎：按优先级执行规则匹配、预设兜底与重复账单判定
class CategoryRuleEngine {
  /// 验证规则表达式是否合法；返回 null 表示合法，否则返回中文错误说明
  static String? validateKeyword(String keyword, {required bool isRegex}) {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return '请输入匹配关键词';
    if (isRegex) {
      try {
        RegExp(trimmed, caseSensitive: false);
      } catch (e) {
        return '正则表达式语法无效：$e';
      }
    } else {
      final tokens = trimmed
          .split(RegExp(r'[,，、|｜\n]+'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      if (tokens.isEmpty) return '请至少输入一个有效关键词';
    }
    return null;
  }

  /// 对单条解析账单执行自动分类匹配
  static RuleMatchOutcome matchRow({
    required ParsedBillRow row,
    required List<CategoryRule> rules,
    required List<Category> categories,
    Map<String, List<PresetItem>> presetItemsMap = const {},
  }) {
    final categoryMap = {for (final c in categories) c.id: c};

    // 按优先级升序排序（数值越小越优先）
    final sortedRules =
        rules.where((r) => r.isEnabled && r.type == row.type).toList()
          ..sort((a, b) {
            final cmp = a.priority.compareTo(b.priority);
            if (cmp != 0) return cmp;
            return a.createdAt.compareTo(b.createdAt);
          });

    // 1. 逐条匹配启用中的自动分类规则
    for (final rule in sortedRules) {
      if (!_sourceMatches(rule.billSource, row.source)) continue;
      final targetCategory = categoryMap[rule.categoryId];
      // 跳过目标分类已不存在或收支类型不匹配的规则
      if (targetCategory == null || targetCategory.type != row.type) continue;

      final matchedToken = _matchRuleAgainstRow(rule, row);
      if (matchedToken != null) {
        final reasonPrefix = rule.matchField == RuleMatchField.platformCategory
            ? '原分类'
            : (rule.isRegex ? '正则' : '规则');
        return RuleMatchOutcome(
          categoryId: targetCategory.id,
          categoryName: targetCategory.name,
          matchedRule: rule,
          suggestedName: rule.targetName,
          reason: '$reasonPrefix「$matchedToken」',
          isFallback: false,
        );
      }
    }

    // 2. 动态匹配用户自定义的分类名称与预设名称（无需手动建规则也能识别）
    final combinedText = _buildSearchText(row, RuleMatchField.all).toLowerCase();
    final typedCategories = categories.where((c) => c.type == row.type).toList();

    // 2.1 先匹配预设项名称（更具体，优先较长关键词避免单字误命中）
    final List<({Category category, String presetName})> presetCandidates = [];
    for (final cat in typedCategories) {
      final presets = presetItemsMap[cat.id];
      if (presets == null) continue;
      for (final preset in presets) {
        final name = preset.name.trim();
        if (name.length >= 2) {
          presetCandidates.add((category: cat, presetName: name));
        }
      }
    }
    presetCandidates.sort(
      (a, b) => b.presetName.length.compareTo(a.presetName.length),
    );
    for (final candidate in presetCandidates) {
      if (combinedText.contains(candidate.presetName.toLowerCase())) {
        return RuleMatchOutcome(
          categoryId: candidate.category.id,
          categoryName: candidate.category.name,
          reason: '预设「${candidate.presetName}」',
          isFallback: false,
        );
      }
    }

    // 2.2 再尝试匹配分类名本身（排除“其他”等过于宽泛的名称）
    for (final cat in typedCategories) {
      final catName = cat.name.trim();
      if (catName.length >= 2 &&
          catName != '其他' &&
          catName != '其他收入' &&
          combinedText.contains(catName.toLowerCase())) {
        return RuleMatchOutcome(
          categoryId: cat.id,
          categoryName: cat.name,
          reason: '分类名「$catName」',
          isFallback: false,
        );
      }
    }

    // 3. 最终兜底到默认「其他 / 其他收入」或同类型首个分类
    final fallbackCategory = _resolveFallbackCategory(row.type, typedCategories);
    return RuleMatchOutcome(
      categoryId: fallbackCategory?.id ??
          (row.type == CategoryType.expense ? 'cat_exp_other' : 'cat_inc_other'),
      categoryName: fallbackCategory?.name ??
          (row.type == CategoryType.expense ? '其他' : '其他收入'),
      reason: '未匹配 · 默认分类',
      isFallback: true,
    );
  }

  /// 规则测试工具：给定模拟输入，测试会命中哪条规则
  static RuleMatchOutcome testMatch({
    required String sampleText,
    required CategoryType type,
    required BillSource source,
    required List<CategoryRule> rules,
    required List<Category> categories,
    Map<String, List<PresetItem>> presetItemsMap = const {},
    String platformCategory = '',
  }) {
    final mockRow = ParsedBillRow(
      lineNumber: 1,
      source: source,
      dateTime: DateTime.now(),
      type: type,
      amount: 1.0,
      counterparty: sampleText,
      goods: sampleText,
      platformCategory: platformCategory,
      paymentMethod: '',
      statusText: '支付成功',
      externalId: 'test_mock',
      rawOrderId: '',
      rawRemark: '',
    );
    return matchRow(
      row: mockRow,
      rules: rules,
      categories: categories,
      presetItemsMap: presetItemsMap,
    );
  }

  /// 批量将解析出的账单行转换为预览候选项（同时执行自动分类 + 精准/疑似去重）
  static List<BillImportCandidate> buildCandidates({
    required List<ParsedBillRow> rows,
    required List<CategoryRule> rules,
    required List<Category> categories,
    required Map<String, List<PresetItem>> presetItemsMap,
    required ImportDedupeContext dedupeContext,
  }) {
    final Set<String> seenInFile = {};
    final List<BillImportCandidate> candidates = [];

    for (final row in rows) {
      final outcome = matchRow(
        row: row,
        rules: rules,
        categories: categories,
        presetItemsMap: presetItemsMap,
      );

      final displayName = (outcome.suggestedName != null &&
              outcome.suggestedName!.trim().isNotEmpty)
          ? outcome.suggestedName!.trim()
          : row.defaultDisplayName;
      final remark = row.buildDefaultRemark(displayName);

      // 去重与异常状态判定
      final ImportItemStatus status;
      if (dedupeContext.activeExternalIds.contains(row.externalId) ||
          seenInFile.contains(row.externalId)) {
        status = ImportItemStatus.duplicateExact;
      } else if (row.isFullRefund) {
        status = ImportItemStatus.fullRefund;
      } else if (_hasSuspectedDuplicate(row, dedupeContext.nearbyActiveRecords)) {
        status = ImportItemStatus.duplicateSuspected;
      } else {
        status = ImportItemStatus.ready;
      }
      seenInFile.add(row.externalId);

      candidates.add(
        BillImportCandidate(
          row: row,
          categoryId: outcome.categoryId,
          categoryName: outcome.categoryName,
          displayName: displayName,
          remark: remark,
          matchedRule: outcome.matchedRule,
          matchReason: outcome.reason,
          isFallbackCategory: outcome.isFallback,
          status: status,
          // 仅正常项默认勾选；重复项和全额退款项默认取消勾选，用户可随时手动勾上
          selected: status == ImportItemStatus.ready,
        ),
      );
    }

    return candidates;
  }

  /// 规则变更后重新运行自动分类：保留用户已手动编辑过的项，同步刷新其余候选项
  static ({List<BillImportCandidate> candidates, int updatedCount}) reapplyRules({
    required List<BillImportCandidate> currentCandidates,
    required List<CategoryRule> rules,
    required List<Category> categories,
    required Map<String, List<PresetItem>> presetItemsMap,
  }) {
    int updatedCount = 0;
    final List<BillImportCandidate> nextList = [];

    for (final candidate in currentCandidates) {
      if (candidate.isManuallyEdited) {
        nextList.add(candidate);
        continue;
      }

      final outcome = matchRow(
        row: candidate.row,
        rules: rules,
        categories: categories,
        presetItemsMap: presetItemsMap,
      );

      final nextDisplayName = (outcome.suggestedName != null &&
              outcome.suggestedName!.trim().isNotEmpty)
          ? outcome.suggestedName!.trim()
          : candidate.row.defaultDisplayName;

      final changed = candidate.categoryId != outcome.categoryId ||
          candidate.displayName != nextDisplayName ||
          candidate.matchReason != outcome.reason;
      if (changed) updatedCount++;

      nextList.add(
        candidate.copyWith(
          categoryId: outcome.categoryId,
          categoryName: outcome.categoryName,
          displayName: nextDisplayName,
          remark: candidate.row.buildDefaultRemark(nextDisplayName),
          matchedRule: outcome.matchedRule,
          clearMatchedRule: outcome.matchedRule == null,
          matchReason: outcome.reason,
          isFallbackCategory: outcome.isFallback,
        ),
      );
    }

    return (candidates: nextList, updatedCount: updatedCount);
  }

  /// 从一条账单中智能提炼适合创建规则的关键词（去除冗余前缀、括号门店号等）
  static String extractSuggestedKeyword(ParsedBillRow row) {
    String candidate = _cleanPlaceholder(row.counterparty);
    if (candidate.isEmpty) {
      candidate = _cleanPlaceholder(row.goods);
    }
    if (candidate.isEmpty) {
      candidate = _cleanPlaceholder(row.platformCategory);
    }
    if (candidate.isEmpty) return '';

    // 去掉常见的括号分店后缀，例如 "瑞幸咖啡(中关村店)" -> "瑞幸咖啡"
    final strippedParen = candidate
        .replaceAll(RegExp(r'[\(（][^\)）]*[\)）]'), '')
        .trim();
    if (strippedParen.length >= 2) {
      candidate = strippedParen;
    }

    // 去掉常见订单号前缀
    candidate = candidate
        .replaceFirst(RegExp(r'^(美团订单-|外卖订单-|微信支付商户-)'), '')
        .trim();

    if (candidate.length > 20) {
      candidate = candidate.substring(0, 20);
    }
    return candidate;
  }

  static bool _sourceMatches(RuleBillSource ruleSource, BillSource rowSource) {
    switch (ruleSource) {
      case RuleBillSource.all:
        return true;
      case RuleBillSource.wechat:
        return rowSource == BillSource.wechat;
      case RuleBillSource.alipay:
        return rowSource == BillSource.alipay;
    }
  }

  static String _buildSearchText(ParsedBillRow row, RuleMatchField field) {
    switch (field) {
      case RuleMatchField.counterparty:
        return row.counterparty;
      case RuleMatchField.goods:
        return row.goods;
      case RuleMatchField.platformCategory:
        return row.platformCategory;
      case RuleMatchField.all:
        return [
          row.counterparty,
          row.goods,
          row.platformCategory,
          row.rawRemark,
        ].where((s) => s.isNotEmpty && s != '/').join(' ');
    }
  }

  static String? _matchRuleAgainstRow(CategoryRule rule, ParsedBillRow row) {
    final targetText = _buildSearchText(row, rule.matchField);
    if (targetText.trim().isEmpty) return null;

    if (rule.isRegex) {
      final pattern = rule.keyword.trim();
      if (pattern.isEmpty) return null;
      try {
        final reg = RegExp(pattern, caseSensitive: false);
        if (reg.hasMatch(targetText)) {
          return pattern;
        }
      } catch (_) {
        return null;
      }
      return null;
    }

    final lowerTarget = targetText.toLowerCase();
    for (final token in rule.keywordTokens) {
      if (lowerTarget.contains(token.toLowerCase())) {
        return token;
      }
    }
    return null;
  }

  static bool _hasSuspectedDuplicate(
    ParsedBillRow row,
    List<TransactionRecord> existingRecords,
  ) {
    const int twoMinutesMs = 2 * 60 * 1000;
    final rowMs = row.dateTime.millisecondsSinceEpoch;
    for (final rec in existingRecords) {
      if (rec.type != row.type) continue;
      if ((rec.amount - row.amount).abs() >= 0.005) continue;
      final diff = (rec.dateTime.millisecondsSinceEpoch - rowMs).abs();
      if (diff <= twoMinutesMs) {
        return true;
      }
    }
    return false;
  }

  static Category? _resolveFallbackCategory(
    CategoryType type,
    List<Category> typedCategories,
  ) {
    if (typedCategories.isEmpty) return null;
    final preferredId =
        type == CategoryType.expense ? 'cat_exp_other' : 'cat_inc_other';
    for (final cat in typedCategories) {
      if (cat.id == preferredId) return cat;
    }
    for (final cat in typedCategories) {
      if (cat.name.contains('其他')) return cat;
    }
    return typedCategories.last;
  }

  static String _cleanPlaceholder(String raw) {
    final s = raw.trim();
    if (s.isEmpty || s == '/' || s == '-') return '';
    return s;
  }
}
