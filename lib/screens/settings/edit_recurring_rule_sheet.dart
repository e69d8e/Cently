import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/category.dart';
import '../../models/recurring_rule.dart';
import '../../providers/category_provider.dart';
import '../../providers/recurring_rule_provider.dart';
import '../../services/recurring_rule_engine.dart';
import '../../theme/app_colors.dart';
import '../../utils/decimal_input_formatter.dart';
import '../../widgets/category_icon_widget.dart';

/// 新增或编辑单条自动续费规则的底部弹窗。
/// 返回保存后的 [RecurringRule]（删除或取消返回 null）。
class EditRecurringRuleSheet extends StatefulWidget {
  final RecurringRule? initialRule;

  const EditRecurringRuleSheet({super.key, this.initialRule});

  static Future<RecurringRule?> show(
    BuildContext context, {
    RecurringRule? initialRule,
  }) {
    return showModalBottomSheet<RecurringRule>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => EditRecurringRuleSheet(initialRule: initialRule),
    );
  }

  @override
  State<EditRecurringRuleSheet> createState() => _EditRecurringRuleSheetState();
}

class _EditRecurringRuleSheetState extends State<EditRecurringRuleSheet> {
  late CategoryType _type;
  late String _selectedCategoryId;
  late RecurringFrequency _frequency;
  late int _dayOfMonth;
  late int _monthOfYear;
  late DateTime _startDate;
  late final TextEditingController _nameController;
  late final TextEditingController _amountController;
  late final TextEditingController _remarkController;

  bool _saving = false;
  bool _deleting = false;
  bool _allowClose = false;

  late final CategoryType _initialType;
  late final String _initialCategoryId;
  late final RecurringFrequency _initialFrequency;
  late final int _initialDayOfMonth;
  late final int _initialMonthOfYear;
  late final DateTime _initialStartDate;
  late final String _initialName;
  late final String _initialAmountText;
  late final String _initialRemark;

  /// 表单校验/保存失败的提示。弹窗打开期间底层页面的 SnackBar 会被弹窗遮住，
  /// 且不会自动消失（Flutter 只在当前路由显示时才启动倒计时），所以提示必须内联在弹窗里。
  String? _formError;

  bool get _isEditMode => widget.initialRule != null;

  @override
  void initState() {
    super.initState();
    final rule = widget.initialRule;
    _type = rule?.type ?? CategoryType.expense;
    _frequency = rule?.frequency ?? RecurringFrequency.monthly;
    _dayOfMonth = rule?.dayOfMonth ?? 1;
    _monthOfYear = rule?.monthOfYear ?? 1;
    _startDate =
        rule?.startDate ?? RecurringRuleEngine.dateOnly(DateTime.now());
    _nameController = TextEditingController(text: rule?.name ?? '');
    _amountController = TextEditingController(
      text: rule == null ? '' : _amountToText(rule.amount),
    );
    _remarkController = TextEditingController(text: rule?.remark ?? '');

    final catProvider = context.read<CategoryProvider>();
    final categories = _categoriesForType(catProvider, _type);
    final preferredCatId = rule?.categoryId;
    if (preferredCatId != null &&
        categories.any((c) => c.id == preferredCatId)) {
      _selectedCategoryId = preferredCatId;
    } else if (categories.isNotEmpty) {
      _selectedCategoryId = categories.first.id;
    } else {
      _selectedCategoryId = preferredCatId ?? '';
    }
    _initialType = _type;
    _initialCategoryId = _selectedCategoryId;
    _initialFrequency = _frequency;
    _initialDayOfMonth = _dayOfMonth;
    _initialMonthOfYear = _monthOfYear;
    _initialStartDate = _startDate;
    _initialName = _nameController.text.trim();
    _initialAmountText = _amountController.text.trim();
    _initialRemark = _remarkController.text.trim();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _amountController.dispose();
    _remarkController.dispose();
    super.dispose();
  }

  static String _amountToText(double amount) {
    return amount == amount.roundToDouble()
        ? amount.toInt().toString()
        : amount.toString();
  }

  List<Category> _categoriesForType(
    CategoryProvider catProvider,
    CategoryType type,
  ) {
    return type == CategoryType.expense
        ? catProvider.expenseCategories
        : catProvider.incomeCategories;
  }

  /// 扣款日可选上限：每月按 31 日（超出当月天数时取月末），每年按所选月份的最大天数。
  int get _maxDay => _frequency == RecurringFrequency.yearly
      ? RecurringRuleEngine.daysInMonth(2024, _monthOfYear)
      : 31;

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

  void _onFrequencyChanged(RecurringFrequency next) {
    if (next == _frequency) return;
    setState(() {
      _frequency = next;
      if (_dayOfMonth > _maxDay) _dayOfMonth = _maxDay;
    });
  }

  void _onMonthChanged(int nextMonth) {
    if (nextMonth == _monthOfYear) return;
    setState(() {
      _monthOfYear = nextMonth;
      if (_dayOfMonth > _maxDay) _dayOfMonth = _maxDay;
    });
  }

  Future<void> _pickStartDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _startDate = RecurringRuleEngine.dateOnly(picked));
    }
  }

  double? get _amount => double.tryParse(_amountController.text.trim());

  bool get _isDirty =>
      _type != _initialType ||
      _selectedCategoryId != _initialCategoryId ||
      _frequency != _initialFrequency ||
      _dayOfMonth != _initialDayOfMonth ||
      _monthOfYear != _initialMonthOfYear ||
      _startDate != _initialStartDate ||
      _nameController.text.trim() != _initialName ||
      _amountController.text.trim() != _initialAmountText ||
      _remarkController.text.trim() != _initialRemark;

  Future<void> _handleClose() async {
    if (_saving || _deleting) return;
    if (!_isDirty) {
      Navigator.pop(context);
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('放弃未保存的修改？'),
        content: const Text('当前自动续费规则尚未保存，关闭后填写的内容将丢失。'),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('继续编辑'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: AppColors.of(ctx).expense,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('放弃'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) {
      setState(() => _allowClose = true);
      Navigator.pop(context);
    }
  }

  RecurringRule _buildDraft() {
    final rule = widget.initialRule;
    final name = _nameController.text.trim();
    final amount = _amount ?? 0;
    final remark = _remarkController.text.trim();
    final categoryName = context
        .read<CategoryProvider>()
        .getCategoryById(_selectedCategoryId)
        ?.name;
    if (rule != null) {
      return rule.copyWith(
        name: name,
        amount: amount,
        type: _type,
        categoryId: _selectedCategoryId,
        categoryName: categoryName ?? rule.categoryName,
        frequency: _frequency,
        dayOfMonth: _dayOfMonth,
        monthOfYear: _monthOfYear,
        startDate: _startDate,
        remark: remark.isNotEmpty ? remark : null,
        clearRemark: remark.isEmpty,
      );
    }
    return RecurringRule(
      id: '',
      name: name,
      amount: amount,
      type: _type,
      categoryId: _selectedCategoryId,
      categoryName: categoryName ?? '',
      frequency: _frequency,
      dayOfMonth: _dayOfMonth,
      monthOfYear: _monthOfYear,
      startDate: _startDate,
      remark: remark.isNotEmpty ? remark : null,
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _nameController.text.trim();
    final amount = _amount;
    if (name.isEmpty) {
      setState(() => _formError = '请输入续费名称');
      return;
    }
    if (amount == null || amount <= 0) {
      setState(() => _formError = '请输入大于 0 的金额');
      return;
    }
    if (_selectedCategoryId.isEmpty) {
      setState(() => _formError = '请先选择一个分类');
      return;
    }

    setState(() {
      _formError = null;
      _saving = true;
    });

    try {
      final savedRule = context.read<RecurringRuleProvider>();
      final saved = await savedRule.saveRule(_buildDraft());
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      debugPrint('Error saving recurring rule: $e');
      if (mounted) {
        setState(() {
          _saving = false;
          _formError = '保存规则失败：$e';
        });
      }
    }
  }

  Future<void> _confirmDelete() async {
    if (_saving || _deleting) return;
    final rule = widget.initialRule;
    if (rule == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除此条自动续费？'),
        content: Text('确定删除「${rule.name}」的自动续费？已自动记录的历史账单不会被删除。'),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.of(ctx).expenseFill,
              foregroundColor: AppColors.of(ctx).onExpenseFill,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _deleting = true;
      _formError = null;
    });
    try {
      await context.read<RecurringRuleProvider>().deleteRule(rule.id);
      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        setState(() => _allowClose = true);
        Navigator.pop(context, null);
        messenger.showSnackBar(
          const SnackBar(
            content: Text('已删除自动续费'),
            duration: Duration(milliseconds: 1400),
          ),
        );
      }
    } catch (e) {
      debugPrint('Error deleting recurring rule: $e');
      if (mounted) {
        setState(() {
          _deleting = false;
          _formError = '删除规则失败，请重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final catProvider = context.watch<CategoryProvider>();
    final categories = _categoriesForType(catProvider, _type);
    final selectedCategory = catProvider.getCategoryById(_selectedCategoryId);
    final mutedColor = isDark
        ? AppColors.surfaceMutedDark
        : AppColors.surfaceMutedLight;
    final hintColor = isDark
        ? AppColors.textTertiaryDark
        : AppColors.of(context).textTertiary;
    final scheduleText = RecurringRuleEngine.describeSchedule(
      _frequency,
      _dayOfMonth,
      _monthOfYear,
    );

    final previewRule = RecurringRule(
      id: 'preview',
      name: _nameController.text.trim().isEmpty
          ? '续费'
          : _nameController.text.trim(),
      amount: _amount ?? 0,
      type: _type,
      categoryId: _selectedCategoryId,
      categoryName: selectedCategory?.name ?? '',
      frequency: _frequency,
      dayOfMonth: _dayOfMonth,
      monthOfYear: _monthOfYear,
      startDate: _startDate,
    );
    final nextDate = RecurringRuleEngine.nextChargeDate(
      previewRule,
      today: RecurringRuleEngine.dateOnly(DateTime.now()),
    );
    final previewText = nextDate == null
        ? '尚未到生效日期，生效后按$scheduleText自动记账'
        : '下次扣款：${RecurringRuleEngine.formatDate(nextDate)}';

    final inputDecoration = InputDecoration(
      filled: true,
      fillColor: mutedColor,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    );

    final sectionTitleStyle = const TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
    );
    final hintStyle = TextStyle(fontSize: 11, color: hintColor);

    final categoryChips = categories.map((cat) {
      final isSelected = cat.id == _selectedCategoryId;
      return Semantics(
        button: true,
        selected: isSelected,
        label: cat.name,
        excludeSemantics: true,
        onTap: () => setState(() => _selectedCategoryId = cat.id),
        child: InkWell(
          key: ValueKey('recurring_category_${cat.id}'),
          onTap: () => setState(() => _selectedCategoryId = cat.id),
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: isSelected
                    ? (isDark ? AppColors.surfaceDark : AppColors.surfaceLight)
                    : mutedColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected
                      ? (isDark ? AppColors.borderDark : AppColors.borderLight)
                      : Colors.transparent,
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CategoryIconWidget(
                    iconKey: cat.iconKey,
                    color: cat.color,
                    size: 24,
                    iconSize: 13,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    cat.name,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isSelected
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                  if (isSelected) ...[
                    const SizedBox(width: 4),
                    Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: AppColors.categoryInk(cat.color, isDark: isDark),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }).toList();

    return PopScope(
      canPop: !_isDirty || _allowClose,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleClose();
      },
      child: Padding(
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
                            _isEditMode ? '编辑自动续费' : '添加自动续费',
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                        IconButton(
                          tooltip: '关闭',
                          onPressed: (_saving || _deleting)
                              ? null
                              : _handleClose,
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
                      // 1. 名称与金额
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: _nameController,
                              textInputAction: TextInputAction.next,
                              onTapOutside: (_) =>
                                  FocusScope.of(context).unfocus(),
                              onChanged: (_) =>
                                  setState(() => _formError = null),
                              decoration: inputDecoration.copyWith(
                                labelText: '续费名称',
                                hintText: '例如：视频会员、云存储',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _amountController,
                              onTapOutside: (_) =>
                                  FocusScope.of(context).unfocus(),
                              onChanged: (_) =>
                                  setState(() => _formError = null),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: const [DecimalInputFormatter()],
                              decoration: inputDecoration.copyWith(
                                labelText: '金额',
                                hintText: '0.00',
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 18),

                      // 2. 收支类型
                      Text('收支类型', style: sectionTitleStyle),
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
                              label: Text('支出'),
                              icon: Icon(Icons.arrow_upward_rounded, size: 16),
                            ),
                            ButtonSegment(
                              value: CategoryType.income,
                              label: Text('收入'),
                              icon: Icon(
                                Icons.arrow_downward_rounded,
                                size: 16,
                              ),
                            ),
                          ],
                          selected: {_type},
                          onSelectionChanged: (set) =>
                              _onTypeChanged(set.first),
                        ),
                      ),

                      const SizedBox(height: 18),

                      // 3. 归类到分类
                      Text('归类到分类', style: sectionTitleStyle),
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
                          children: categoryChips,
                        ),

                      const SizedBox(height: 18),

                      // 4. 续费周期与扣款日
                      Text('续费周期', style: sectionTitleStyle),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<RecurringFrequency>(
                          style: const ButtonStyle(
                            minimumSize: WidgetStatePropertyAll(Size(0, 44)),
                          ),
                          segments: const [
                            ButtonSegment(
                              value: RecurringFrequency.monthly,
                              label: Text('每月自动续费'),
                            ),
                            ButtonSegment(
                              value: RecurringFrequency.yearly,
                              label: Text('每年自动续费'),
                            ),
                          ],
                          selected: {_frequency},
                          onSelectionChanged: (set) =>
                              _onFrequencyChanged(set.first),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          if (_frequency == RecurringFrequency.yearly) ...[
                            Expanded(
                              child: DropdownButtonFormField<int>(
                                key: ValueKey('recurring_month_$_monthOfYear'),
                                initialValue: _monthOfYear,
                                decoration: inputDecoration.copyWith(
                                  labelText: '扣款月份',
                                ),
                                items: List.generate(12, (i) {
                                  final m = i + 1;
                                  return DropdownMenuItem(
                                    value: m,
                                    child: Text('$m 月'),
                                  );
                                }),
                                onChanged: (value) {
                                  if (value != null) _onMonthChanged(value);
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: DropdownButtonFormField<int>(
                              key: ValueKey('recurring_day_$_dayOfMonth'),
                              initialValue: _dayOfMonth,
                              decoration: inputDecoration.copyWith(
                                labelText: '扣款日',
                              ),
                              items: List.generate(_maxDay, (i) {
                                final d = i + 1;
                                final label =
                                    _frequency == RecurringFrequency.monthly &&
                                        d == 31
                                    ? '31 日（月末）'
                                    : '$d 日';
                                return DropdownMenuItem(
                                  value: d,
                                  child: Text(label),
                                );
                              }),
                              onChanged: (value) {
                                if (value != null) {
                                  setState(() => _dayOfMonth = value);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _frequency == RecurringFrequency.monthly
                            ? '每月 $_dayOfMonth 日自动记账；当月天数不足时按最后一天记'
                            : '每年 $_monthOfYear 月 $_dayOfMonth 日自动记账',
                        style: hintStyle,
                      ),

                      const SizedBox(height: 18),

                      // 5. 生效日期
                      Text('生效日期', style: sectionTitleStyle),
                      const SizedBox(height: 8),
                      Material(
                        color: mutedColor,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          key: const ValueKey('recurring_start_date'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: _pickStartDate,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 14,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '从 ${RecurringRuleEngine.formatDate(_startDate)} 起',
                                    style: const TextStyle(fontSize: 14),
                                  ),
                                ),
                                Icon(
                                  Icons.edit_calendar_outlined,
                                  size: 18,
                                  color: hintColor,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text('生效日期之前的扣款不会自动记账；改为更早的日期可补记错过的扣款', style: hintStyle),

                      const SizedBox(height: 18),

                      // 6. 备注
                      TextField(
                        controller: _remarkController,
                        onTapOutside: (_) => FocusScope.of(context).unfocus(),
                        decoration: inputDecoration.copyWith(
                          labelText: '备注（选填）',
                          hintText: '自动记录时写入备注，例如：连续包月',
                        ),
                      ),

                      const SizedBox(height: 18),

                      // 7. 下次扣款预览
                      Container(
                        key: const ValueKey('recurring_preview'),
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.incomeBgDark
                              : AppColors.incomeBg,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          previewText,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? AppColors.incomeTextDark
                                : AppColors.incomeText,
                          ),
                        ),
                      ),

                      const SizedBox(height: 18),

                      // 删除按钮（仅编辑模式）
                      if (_isEditMode) ...[
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: (_saving || _deleting)
                                ? null
                                : _confirmDelete,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.of(context).expense,
                              side: BorderSide(
                                color: AppColors.of(context).expense,
                              ),
                            ),
                            icon: const Icon(Icons.delete_outline_rounded),
                            label: const Text('删除此条自动续费'),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],

                      // 表单提示（校验失败 / 保存失败），显示在保存按钮正上方
                      if (_formError != null) ...[
                        Container(
                          key: const ValueKey('recurring_form_error'),
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.expense.withValues(alpha: 0.18)
                                : AppColors.expense.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.error_outline_rounded,
                                size: 18,
                                color: isDark
                                    ? AppColors.expenseTextDark
                                    : AppColors.of(context).expense,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _formError!,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: isDark
                                        ? AppColors.expenseTextDark
                                        : AppColors.of(context).expense,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],

                      // 保存按钮
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton.icon(
                          key: const ValueKey('recurring_save'),
                          onPressed: _saving ? null : _save,
                          style: FilledButton.styleFrom(
                            backgroundColor: theme.colorScheme.primary,
                            foregroundColor: theme.colorScheme.onPrimary,
                          ),
                          icon: const Icon(Icons.check_rounded),
                          label: Text(_isEditMode ? '保存修改' : '添加自动续费'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
