import 'category.dart';
import 'category_rule.dart';
import 'transaction_record.dart';

/// 第三方账单来源平台
enum BillSource {
  wechat,
  alipay;

  String get displayName => this == BillSource.wechat ? '微信账单' : '支付宝账单';

  String get shortName => this == BillSource.wechat ? '微信' : '支付宝';

  RuleBillSource get asRuleSource =>
      this == BillSource.wechat ? RuleBillSource.wechat : RuleBillSource.alipay;
}

/// 单条待导入账单的状态
enum ImportItemStatus {
  /// 正常可导入
  ready,

  /// 交易单号已存在于本地活跃账单中（或同文件重复）
  duplicateExact,

  /// 同收支类型、同金额、时间差在 2 分钟内，疑似与已有账单重复
  duplicateSuspected,

  /// 账单状态为已全额退款（默认不勾选，允许用户按需勾选）
  fullRefund;

  String get label {
    switch (this) {
      case ImportItemStatus.ready:
        return '待导入';
      case ImportItemStatus.duplicateExact:
        return '已存在（重复）';
      case ImportItemStatus.duplicateSuspected:
        return '疑似重复';
      case ImportItemStatus.fullRefund:
        return '已全额退款';
    }
  }

  bool get isWarning => this != ImportItemStatus.ready;
}

/// CSV 中自动跳过行的记录（用于向用户透明展示跳过统计与明细）
class SkippedBillRow {
  final int lineNumber;
  final String reason;
  final String summary;

  const SkippedBillRow({
    required this.lineNumber,
    required this.reason,
    required this.summary,
  });
}

/// 从微信 / 支付宝 CSV 解析出的一行标准化账单数据
class ParsedBillRow {
  final int lineNumber;
  final BillSource source;
  final DateTime dateTime;
  final CategoryType type;
  final double amount;
  final String counterparty; // 交易对方 / 商户
  final String goods; // 商品 / 商品说明
  final String platformCategory; // 平台原分类（支付宝交易分类 / 微信交易类型）
  final String paymentMethod; // 支付方式 / 收付款方式
  final String statusText; // 当前状态 / 交易状态
  final String externalId; // 标准化唯一标识（用于精准去重）
  final String rawOrderId; // 原始交易单号
  final String rawRemark; // 原始备注
  final bool isFullRefund; // 是否为已全额退款订单

  const ParsedBillRow({
    required this.lineNumber,
    required this.source,
    required this.dateTime,
    required this.type,
    required this.amount,
    required this.counterparty,
    required this.goods,
    required this.platformCategory,
    required this.paymentMethod,
    required this.statusText,
    required this.externalId,
    required this.rawOrderId,
    required this.rawRemark,
    this.isFullRefund = false,
  });

  /// 构建默认展示名称：优先保留有辨识度的商户/商品信息，去除平台占位符 "/"
  String get defaultDisplayName {
    final cleanGoods = _cleanPlaceholder(goods);
    final cleanCounterparty = _cleanPlaceholder(counterparty);
    final cleanPlatformCat = _cleanPlaceholder(platformCategory);

    if (cleanCounterparty.isNotEmpty && cleanGoods.isNotEmpty) {
      // 如果商品名太泛（如"收款方备注:二维码收款"、"商品"、"消费"）直接用商户名
      if (_isGenericGoods(cleanGoods)) {
        return _truncate(cleanCounterparty, 28);
      }
      // 如果商品名已经包含商户名，直接用商品名
      if (cleanGoods.toLowerCase().contains(cleanCounterparty.toLowerCase())) {
        return _truncate(cleanGoods, 28);
      }
      // 如果商户名已经包含商品名，直接用商户名
      if (cleanCounterparty.toLowerCase().contains(cleanGoods.toLowerCase())) {
        return _truncate(cleanCounterparty, 28);
      }
      // 商户名较短且商品名具体时，保留更有辨识度的商户名（或组合）
      return _truncate(cleanCounterparty, 28);
    }
    if (cleanCounterparty.isNotEmpty) return _truncate(cleanCounterparty, 28);
    if (cleanGoods.isNotEmpty) return _truncate(cleanGoods, 28);
    if (cleanPlatformCat.isNotEmpty) return _truncate(cleanPlatformCat, 28);
    return source.displayName;
  }

  /// 构建默认导入备注：保留账单来源、商品名/支付方式与原始备注，方便日后全局搜索
  String buildDefaultRemark(String chosenDisplayName) {
    final parts = <String>[source.displayName];
    final cleanGoods = _cleanPlaceholder(goods);
    final cleanCounterparty = _cleanPlaceholder(counterparty);
    final cleanMethod = _cleanPlaceholder(paymentMethod);
    final cleanRemark = _cleanPlaceholder(rawRemark);

    if (cleanCounterparty.isNotEmpty &&
        !chosenDisplayName.contains(cleanCounterparty)) {
      parts.add(cleanCounterparty);
    }
    if (cleanGoods.isNotEmpty &&
        !_isGenericGoods(cleanGoods) &&
        !chosenDisplayName.contains(cleanGoods)) {
      parts.add(_truncate(cleanGoods, 36));
    }
    if (cleanMethod.isNotEmpty) {
      parts.add(cleanMethod);
    }
    if (cleanRemark.isNotEmpty) {
      parts.add(_truncate(cleanRemark, 40));
    }
    return parts.join(' · ');
  }

  static String _cleanPlaceholder(String raw) {
    final s = raw.trim();
    if (s.isEmpty || s == '/' || s == '-' || s == '无') return '';
    return s;
  }

  static bool _isGenericGoods(String s) {
    return s == '二维码收款' ||
        s == '扫二维码付款' ||
        s == '商品' ||
        s == '消费' ||
        s == '转账' ||
        s == '发红包' ||
        s == '收红包' ||
        s.startsWith('收款方备注:');
  }

  static String _truncate(String s, int maxLen) {
    if (s.length <= maxLen) return s;
    return '${s.substring(0, maxLen - 1)}…';
  }
}

/// 分类匹配结果
class RuleMatchOutcome {
  final String categoryId;
  final String categoryName;
  final CategoryRule? matchedRule;
  final String? suggestedName;
  final String reason;
  final bool isFallback;

  const RuleMatchOutcome({
    required this.categoryId,
    required this.categoryName,
    this.matchedRule,
    this.suggestedName,
    required this.reason,
    this.isFallback = false,
  });
}

/// 预览界面中的单条待导入项（结合了原始解析行、自动分类结果、去重状态与用户编辑状态）
class BillImportCandidate {
  final ParsedBillRow row;
  final String categoryId;
  final String categoryName;
  final String displayName;
  final String remark;
  final CategoryRule? matchedRule;
  final String matchReason;
  final bool isFallbackCategory;
  final ImportItemStatus status;
  final bool selected;
  final bool isManuallyEdited;

  const BillImportCandidate({
    required this.row,
    required this.categoryId,
    required this.categoryName,
    required this.displayName,
    required this.remark,
    this.matchedRule,
    required this.matchReason,
    required this.isFallbackCategory,
    required this.status,
    required this.selected,
    this.isManuallyEdited = false,
  });

  BillImportCandidate copyWith({
    String? categoryId,
    String? categoryName,
    String? displayName,
    String? remark,
    CategoryRule? matchedRule,
    bool clearMatchedRule = false,
    String? matchReason,
    bool? isFallbackCategory,
    ImportItemStatus? status,
    bool? selected,
    bool? isManuallyEdited,
  }) {
    return BillImportCandidate(
      row: row,
      categoryId: categoryId ?? this.categoryId,
      categoryName: categoryName ?? this.categoryName,
      displayName: displayName ?? this.displayName,
      remark: remark ?? this.remark,
      matchedRule: clearMatchedRule ? null : (matchedRule ?? this.matchedRule),
      matchReason: matchReason ?? this.matchReason,
      isFallbackCategory: isFallbackCategory ?? this.isFallbackCategory,
      status: status ?? this.status,
      selected: selected ?? this.selected,
      isManuallyEdited: isManuallyEdited ?? this.isManuallyEdited,
    );
  }

  /// 转换为可落库的 TransactionRecord
  TransactionRecord toTransactionRecord(String id) {
    final trimmedName = displayName.trim();
    final trimmedRemark = remark.trim();
    return TransactionRecord(
      id: id,
      amount: row.amount,
      type: row.type,
      categoryId: categoryId,
      categoryName: categoryName,
      name: trimmedName.isEmpty ? categoryName : trimmedName,
      dateTime: row.dateTime,
      remark: trimmedRemark.isEmpty ? null : trimmedRemark,
      externalId: row.externalId,
    );
  }
}

/// CSV 解析总结果
class BillParseResult {
  final bool isSuccess;
  final BillSource? source;
  final String? detectedEncoding;
  final List<ParsedBillRow> rows;
  final List<SkippedBillRow> skippedRows;
  final String? errorMessage;

  const BillParseResult({
    required this.isSuccess,
    this.source,
    this.detectedEncoding,
    this.rows = const [],
    this.skippedRows = const [],
    this.errorMessage,
  });

  factory BillParseResult.error(String message) {
    return BillParseResult(isSuccess: false, errorMessage: message);
  }

  /// 按跳过原因分组统计数量
  Map<String, int> get skippedReasonCounts {
    final counts = <String, int>{};
    for (final s in skippedRows) {
      counts[s.reason] = (counts[s.reason] ?? 0) + 1;
    }
    return counts;
  }
}

/// 批量导入账单执行结果
class BillImportExecutionResult {
  final int importedCount;
  final double totalExpense;
  final double totalIncome;
  final DateTime? latestRecordDate;

  const BillImportExecutionResult({
    required this.importedCount,
    required this.totalExpense,
    required this.totalIncome,
    this.latestRecordDate,
  });
}
