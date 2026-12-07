import 'category.dart';

/// 规则匹配的账单字段范围
enum RuleMatchField {
  all,
  counterparty,
  goods,
  platformCategory;

  String get displayName {
    switch (this) {
      case RuleMatchField.all:
        return '全部信息';
      case RuleMatchField.counterparty:
        return '交易对方';
      case RuleMatchField.goods:
        return '商品说明';
      case RuleMatchField.platformCategory:
        return '平台原分类';
    }
  }

  static RuleMatchField fromString(String? value) {
    for (final field in RuleMatchField.values) {
      if (field.name == value) return field;
    }
    return RuleMatchField.all;
  }
}

/// 规则适用的账单来源
enum RuleBillSource {
  all,
  wechat,
  alipay;

  String get displayName {
    switch (this) {
      case RuleBillSource.all:
        return '全部账单';
      case RuleBillSource.wechat:
        return '仅微信';
      case RuleBillSource.alipay:
        return '仅支付宝';
    }
  }

  static RuleBillSource fromString(String? value) {
    for (final source in RuleBillSource.values) {
      if (source.name == value) return source;
    }
    return RuleBillSource.all;
  }
}

/// 自动分类规则模型：用于在微信/支付宝账单导入时自动归类（并可选重命名账单项）
class CategoryRule {
  final String id;

  /// 匹配关键词：非正则模式下支持用 `,`、`、`、`｜`、`|`、`，` 分隔多个关键词（任一命中即匹配）
  final String keyword;
  final RuleMatchField matchField;
  final RuleBillSource billSource;
  final CategoryType type;
  final String categoryId;

  /// 命中规则后可选自动规范化的账单名称（为空时保留解析出的默认名称）
  final String? targetName;

  /// 匹配优先级：数值越小越优先
  final int priority;
  final bool isEnabled;
  final bool isRegex;
  final bool isDefault;
  final DateTime createdAt;

  CategoryRule({
    required this.id,
    required this.keyword,
    this.matchField = RuleMatchField.all,
    this.billSource = RuleBillSource.all,
    required this.type,
    required this.categoryId,
    this.targetName,
    this.priority = 0,
    this.isEnabled = true,
    this.isRegex = false,
    this.isDefault = false,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  /// 将非正则模式下的多关键词拆分为去重且非空的列表
  List<String> get keywordTokens {
    if (isRegex) {
      final trimmed = keyword.trim();
      return trimmed.isEmpty ? const [] : [trimmed];
    }
    return keyword
        .split(RegExp(r'[,，、|｜\n]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
  }

  CategoryRule copyWith({
    String? id,
    String? keyword,
    RuleMatchField? matchField,
    RuleBillSource? billSource,
    CategoryType? type,
    String? categoryId,
    String? targetName,
    bool clearTargetName = false,
    int? priority,
    bool? isEnabled,
    bool? isRegex,
    bool? isDefault,
    DateTime? createdAt,
  }) {
    return CategoryRule(
      id: id ?? this.id,
      keyword: keyword ?? this.keyword,
      matchField: matchField ?? this.matchField,
      billSource: billSource ?? this.billSource,
      type: type ?? this.type,
      categoryId: categoryId ?? this.categoryId,
      targetName: clearTargetName ? null : (targetName ?? this.targetName),
      priority: priority ?? this.priority,
      isEnabled: isEnabled ?? this.isEnabled,
      isRegex: isRegex ?? this.isRegex,
      isDefault: isDefault ?? this.isDefault,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'keyword': keyword,
      'matchField': matchField.name,
      'billSource': billSource.name,
      'type': type.name,
      'categoryId': categoryId,
      'targetName': targetName,
      'priority': priority,
      'isEnabled': isEnabled ? 1 : 0,
      'isRegex': isRegex ? 1 : 0,
      'isDefault': isDefault ? 1 : 0,
      'createdAt': createdAt.millisecondsSinceEpoch,
    };
  }

  factory CategoryRule.fromMap(Map<String, dynamic> map) {
    final rawTarget = map['targetName'] as String?;
    return CategoryRule(
      id: map['id'] as String,
      keyword: map['keyword'] as String? ?? '',
      matchField: RuleMatchField.fromString(map['matchField'] as String?),
      billSource: RuleBillSource.fromString(map['billSource'] as String?),
      type: CategoryType.fromString(map['type'] as String? ?? 'expense'),
      categoryId: map['categoryId'] as String,
      targetName: (rawTarget != null && rawTarget.trim().isNotEmpty)
          ? rawTarget.trim()
          : null,
      priority: map['priority'] as int? ?? 0,
      isEnabled: (map['isEnabled'] as int? ?? 1) == 1,
      isRegex: (map['isRegex'] as int? ?? 0) == 1,
      isDefault: (map['isDefault'] as int? ?? 0) == 1,
      createdAt: map['createdAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['createdAt'] as int)
          : DateTime.now(),
    );
  }
}
