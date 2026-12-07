import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/category.dart';
import '../../models/category_rule.dart';
import '../../providers/category_provider.dart';
import '../../providers/category_rule_provider.dart';
import '../../services/category_rule_engine.dart';
import '../../theme/app_colors.dart';
import '../../widgets/category_icon_widget.dart';

/// 新增或编辑单条自动分类规则的底部弹窗。
/// 返回保存后的 [CategoryRule]（删除或取消返回 null）。
class EditCategoryRuleSheet extends StatefulWidget {
  final CategoryRule? initialRule;
  final CategoryType defaultType;
  final String? initialKeyword;
  final String? initialCategoryId;
  final RuleBillSource initialBillSource;

  const EditCategoryRuleSheet({
    super.key,
    this.initialRule,
    this.defaultType = CategoryType.expense,
    this.initialKeyword,
    this.initialCategoryId,
    this.initialBillSource = RuleBillSource.all,
  });

  static Future<CategoryRule?> show(
    BuildContext context, {
    CategoryRule? initialRule,
    CategoryType defaultType = CategoryType.expense,
    String? initialKeyword,
    String? initialCategoryId,
    RuleBillSource initialBillSource = RuleBillSource.all,
  }) {
    return showModalBottomSheet<CategoryRule>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => EditCategoryRuleSheet(
        initialRule: initialRule,
        defaultType: defaultType,
        initialKeyword: initialKeyword,
        initialCategoryId: initialCategoryId,
        initialBillSource: initialBillSource,
      ),
    );
  }

  @override
  State<EditCategoryRuleSheet> createState() => _EditCategoryRuleSheetState();
}

class _EditCategoryRuleSheetState extends State<EditCategoryRuleSheet> {
  late CategoryType _type;
  late String _selectedCategoryId;
  late RuleMatchField _matchField;
  late RuleBillSource _billSource;
  late bool _isRegex;
  late final TextEditingController _keywordController;
  late final TextEditingController _targetNameController;

  String? _keywordError;
  bool _saving = false;

  bool get _isEditMode => widget.initialRule != null;

  @override
  void initState() {
    super.initState();
    final rule = widget.initialRule;
    _type = rule?.type ?? widget.defaultType;
    _matchField = rule?.matchField ?? RuleMatchField.all;
    _billSource = rule?.billSource ?? widget.initialBillSource;
    _isRegex = rule?.isRegex ?? false;
    _keywordController = TextEditingController(
      text: rule?.keyword ?? widget.initialKeyword ?? '',
    );
    _targetNameController = TextEditingController(text: rule?.targetName ?? '');

    final catProvider = context.read<CategoryProvider>();
    final categories = _categoriesForType(catProvider, _type);
    final preferredCatId = rule?.categoryId ?? widget.initialCategoryId;
    if (preferredCatId != null &&
        categories.any((c) => c.id == preferredCatId)) {
      _selectedCategoryId = preferredCatId;
    } else if (categories.isNotEmpty) {
      _selectedCategoryId = categories.first.id;
    } else {
      _selectedCategoryId = preferredCatId ?? '';
    }
  }

  @override
  void dispose() {
    _keywordController.dispose();
    _targetNameController.dispose();
    super.dispose();
  }

  List<Category> _categoriesForType(
    CategoryProvider catProvider,
    CategoryType type,
  ) {
    return type == CategoryType.expense
        ? catProvider.expenseCategories
        : catProvider.incomeCategories;
  }

  void _onTypeChanged(CategoryType nextType) {
    if (nextType == _type) return;
    final catProvider = context.read<CategoryProvider>();
    final nextCategories = _categoriesForType(catProvider, nextType);
    setState(() {
      _type = nextType;
      if (nextCategories.isNotEmpty &&
          !nextCategories.any((c) => c.id == _selectedCategoryId)) {
        _selectedCategoryId = nextCategories.first.id;
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final keyword = _keywordController.text.trim();
    final error = CategoryRuleEngine.validateKeyword(
      keyword,
      isRegex: _isRegex,
    );
    if (error != null) {
      setState(() => _keywordError = error);
      return;
    }
    if (_selectedCategoryId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先选择一个目标分类')),
      );
      return;
    }

    setState(() {
      _saving = true;
      _keywordError = null;
    });

    final ruleProvider = context.read<CategoryRuleProvider>();
    final targetName = _targetNameController.text.trim();
    CategoryRule savedRule;

    try {
      if (_isEditMode) {
        final updated = widget.initialRule!.copyWith(
          keyword: keyword,
          type: _type,
          categoryId: _selectedCategoryId,
          matchField: _matchField,
          billSource: _billSource,
          targetName: targetName.isNotEmpty ? targetName : null,
          clearTargetName: targetName.isEmpty,
          isRegex: _isRegex,
        );
        await ruleProvider.updateRule(updated);
        savedRule = updated;
      } else {
        savedRule = await ruleProvider.addRule(
          keyword: keyword,
          type: _type,
          categoryId: _selectedCategoryId,
          matchField: _matchField,
          billSource: _billSource,
          targetName: targetName.isNotEmpty ? targetName : null,
          isRegex: _isRegex,
        );
      }
      if (mounted) {
        Navigator.pop(context, savedRule);
      }
    } catch (e) {
      debugPrint('Error saving category rule: $e');
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存规则失败：$e')),
        );
      }
    }
  }

  Future<void> _confirmDelete() async {
    final rule = widget.initialRule;
    if (rule == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除此条规则？'),
        content: Text('确定删除关键词「${rule.keyword}」的自动分类规则？已导入的历史账单不受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.expense),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await context.read<CategoryRuleProvider>().deleteRule(rule.id);
    if (mounted) {
      Navigator.pop(context, null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已删除自动分类规则'),
          duration: Duration(milliseconds: 1400),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final catProvider = context.watch<CategoryProvider>();
    final categories = _categoriesForType(catProvider, _type);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 顶部拖拽条与标题栏
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
              child: Column(
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppColors.borderDark
                          : AppColors.borderLight,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _isEditMode ? '编辑自动分类规则' : '添加自动分类规则',
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(),

            // 可滚动表单主体
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. 适用收支类型
                    const Text(
                      '收支类型',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<CategoryType>(
                        style: const ButtonStyle(
                          minimumSize: WidgetStatePropertyAll(Size(0, 44)),
                        ),
                        segments: const [
                          ButtonSegment(
                            value: CategoryType.expense,
                            label: Text('支出规则'),
                            icon: Icon(Icons.arrow_upward_rounded, size: 16),
                          ),
                          ButtonSegment(
                            value: CategoryType.income,
                            label: Text('收入规则'),
                            icon: Icon(Icons.arrow_downward_rounded, size: 16),
                          ),
                        ],
                        selected: {_type},
                        onSelectionChanged: (set) => _onTypeChanged(set.first),
                      ),
                    ),

                    const SizedBox(height: 18),

                    // 2. 匹配关键词
                    Text(
                      _isRegex ? '正则表达式' : '匹配关键词',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _keywordController,
                      maxLines: 2,
                      minLines: 1,
                      onChanged: (_) {
                        if (_keywordError != null) {
                          setState(() => _keywordError = null);
                        }
                      },
                      decoration: InputDecoration(
                        hintText: _isRegex
                            ? '例如：^(瑞幸|星巴克).*咖啡'
                            : '多个关键词用逗号分隔，例如：瑞幸,星巴克,Manner',
                        errorText: _keywordError,
                        filled: true,
                        fillColor: isDark
                            ? AppColors.surfaceMutedDark
                            : AppColors.surfaceMutedLight,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _isRegex
                          ? '忽略大小写；只要目标文本匹配该正则即命中规则'
                          : '忽略大小写；使用逗号、顿号或 | 分隔多个词，任一命中即自动归类',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark
                            ? AppColors.textTertiaryDark
                            : AppColors.textTertiary,
                      ),
                    ),

                    const SizedBox(height: 18),

                    // 3. 目标分类
                    const Text(
                      '归类到目标分类',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (categories.isEmpty)
                      Text(
                        '当前类型下暂无可用分类，请先前往「分类」页创建',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? AppColors.expenseTextDark
                              : AppColors.expenseText,
                        ),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: categories.map((cat) {
                          final isSelected = cat.id == _selectedCategoryId;
                          return InkWell(
                            onTap: () =>
                                setState(() => _selectedCategoryId = cat.id),
                            borderRadius: BorderRadius.circular(12),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? cat.color.withValues(alpha: 0.14)
                                    : (isDark
                                          ? AppColors.surfaceMutedDark
                                          : AppColors.surfaceMutedLight),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSelected
                                      ? cat.color
                                      : Colors.transparent,
                                  width: 1.5,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CategoryIconWidget(
                                    iconKey: cat.iconKey,
                                    color: cat.color,
                                    size: 24,
                                    iconSize: 14,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    cat.name,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: isSelected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),

                    const SizedBox(height: 18),

                    // 4. 可选规范化账单名称
                    const Text(
                      '匹配后自动命名为（选填）',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _targetNameController,
                      decoration: InputDecoration(
                        hintText: '留空则保留账单原商户/商品名称，例如填「咖啡」',
                        filled: true,
                        fillColor: isDark
                            ? AppColors.surfaceMutedDark
                            : AppColors.surfaceMutedLight,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                    ),

                    const SizedBox(height: 18),

                    // 5. 匹配字段范围
                    const Text(
                      '匹配字段范围',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: RuleMatchField.values.map((field) {
                        final selected = _matchField == field;
                        return ChoiceChip(
                          label: Text(field.displayName),
                          selected: selected,
                          onSelected: (_) =>
                              setState(() => _matchField = field),
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 16),

                    // 6. 适用账单来源
                    const Text(
                      '适用账单来源',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: RuleBillSource.values.map((src) {
                        final selected = _billSource == src;
                        return ChoiceChip(
                          label: Text(src.displayName),
                          selected: selected,
                          onSelected: (_) => setState(() => _billSource = src),
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 12),

                    // 7. 高级开关：正则模式
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        '正则表达式模式',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        '开启后按 Dart 正则语法精确匹配，适合进阶规则',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _isRegex,
                      onChanged: (v) => setState(() {
                        _isRegex = v;
                        _keywordError = null;
                      }),
                    ),
                  ],
                ),
              ),
            ),

            const Divider(),

            // 底部按钮栏
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: Row(
                  children: [
                    if (_isEditMode) ...[
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.expense,
                          side: const BorderSide(color: AppColors.expense),
                          minimumSize: const Size(0, 46),
                        ),
                        onPressed: _saving ? null : _confirmDelete,
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        label: const Text('删除'),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: theme.colorScheme.primary,
                            foregroundColor: theme.colorScheme.onPrimary,
                          ),
                          onPressed: _saving ? null : _save,
                          child: Text(
                            _saving
                                ? '保存中...'
                                : (_isEditMode ? '保存修改' : '添加规则'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
