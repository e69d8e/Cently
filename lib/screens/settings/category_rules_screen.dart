import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/bill_import_item.dart';
import '../../models/category.dart';
import '../../models/category_rule.dart';
import '../../providers/category_provider.dart';
import '../../providers/category_rule_provider.dart';
import '../../services/category_rule_engine.dart';
import '../../theme/app_colors.dart';
import '../../widgets/category_icon_widget.dart';
import '../../widgets/empty_state.dart';
import 'edit_category_rule_sheet.dart';

/// 自动分类规则管理页面：支持支出/收入分栏查看、启停开关、长按拖拽调优先级、
/// 新增/编辑/删除、即时测试匹配与恢复内置默认规则。
class CategoryRulesScreen extends StatefulWidget {
  const CategoryRulesScreen({super.key});

  static Future<void> show(BuildContext context) {
    return Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CategoryRulesScreen()),
    );
  }

  @override
  State<CategoryRulesScreen> createState() => _CategoryRulesScreenState();
}

class _CategoryRulesScreenState extends State<CategoryRulesScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _confirmResetDefaults(
    BuildContext context,
    CategoryRuleProvider provider,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('恢复默认分类规则？'),
        content: const Text('这将把所有自动分类规则重置为初始内置规则，您自定义的规则会被清除。已导入的历史账单不受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.of(ctx).expenseFill,
              foregroundColor: AppColors.of(ctx).onExpenseFill,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await provider.resetToDefault();
              } catch (e) {
                debugPrint('恢复默认规则失败: $e');
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('恢复默认失败，请重试')));
                }
                return;
              }
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('已恢复默认自动分类规则')));
              }
            },
            child: const Text('确认恢复'),
          ),
        ],
      ),
    );
  }

  void _showTestMatchSheet(BuildContext context) {
    final initialType = _tabController.index == 0
        ? CategoryType.expense
        : CategoryType.income;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _RuleTestMatchSheet(initialType: initialType),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ruleProvider = context.watch<CategoryRuleProvider>();
    final catProvider = context.watch<CategoryProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('自动分类规则'),
        actions: [
          IconButton(
            tooltip: '测试规则匹配',
            icon: const Icon(Icons.science_outlined),
            onPressed: () => _showTestMatchSheet(context),
          ),
          IconButton(
            tooltip: '恢复默认规则',
            icon: const Icon(Icons.restart_alt_rounded),
            onPressed: () => _confirmResetDefaults(context, ruleProvider),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Theme.of(context).colorScheme.primary,
          indicatorSize: TabBarIndicatorSize.tab,
          labelStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
          unselectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.w400,
            fontSize: 15,
          ),
          tabs: [
            Tab(text: '支出规则 (${ruleProvider.expenseRules.length})'),
            Tab(text: '收入规则 (${ruleProvider.incomeRules.length})'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildRuleList(
            context: context,
            ruleProvider: ruleProvider,
            catProvider: catProvider,
            rules: ruleProvider.expenseRules,
            type: CategoryType.expense,
            isDark: isDark,
          ),
          _buildRuleList(
            context: context,
            ruleProvider: ruleProvider,
            catProvider: catProvider,
            rules: ruleProvider.incomeRules,
            type: CategoryType.income,
            isDark: isDark,
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            height: 48,
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () async {
                final currentType = _tabController.index == 0
                    ? CategoryType.expense
                    : CategoryType.income;
                final saved = await EditCategoryRuleSheet.show(
                  context,
                  defaultType: currentType,
                );
                if (saved != null && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('已添加自动分类规则'),
                      duration: Duration(milliseconds: 1400),
                    ),
                  );
                }
              },
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              icon: const Icon(Icons.add_rounded),
              label: const Text('添加分类规则'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRuleList({
    required BuildContext context,
    required CategoryRuleProvider ruleProvider,
    required CategoryProvider catProvider,
    required List<CategoryRule> rules,
    required CategoryType type,
    required bool isDark,
  }) {
    if (rules.isEmpty) {
      return EmptyState(
        title: '暂无${type.displayName}自动分类规则',
        subtitle: '点击下方按钮添加规则，导入微信/支付宝账单时自动归类',
        icon: Icons.auto_fix_high_rounded,
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            children: [
              Icon(
                Icons.drag_indicator_rounded,
                size: 14,
                color: isDark
                    ? AppColors.textTertiaryDark
                    : AppColors.of(context).textTertiary,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  '按从上到下顺序优先匹配 · 长按卡片拖动调整优先级',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark
                        ? AppColors.textTertiaryDark
                        : AppColors.of(context).textTertiary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ReorderableListView.builder(
            buildDefaultDragHandles: false,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            itemCount: rules.length,
            onReorderItem: (oldIndex, newIndex) {
              HapticFeedback.selectionClick();
              ruleProvider.reorderRules(type, oldIndex, newIndex);
            },
            itemBuilder: (context, index) {
              final rule = rules[index];
              final cat = catProvider.getCategoryById(rule.categoryId);

              return ReorderableDelayedDragStartListener(
                key: ValueKey(rule.id),
                index: index,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: rule.isEnabled
                        ? (isDark
                              ? AppColors.surfaceDark
                              : AppColors.surfaceLight)
                        : (isDark
                              ? AppColors.surfaceMutedDark
                              : AppColors.surfaceMutedLight),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: isDark
                            ? AppColors.borderDark
                            : AppColors.borderLight,
                        width: 1,
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => EditCategoryRuleSheet.show(
                        context,
                        initialRule: rule,
                        defaultType: type,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                        child: Row(
                          children: [
                            CategoryIconWidget(
                              iconKey: cat?.iconKey ?? 'category',
                              color:
                                  cat?.color ??
                                  (isDark
                                      ? AppColors.textTertiaryDark
                                      : AppColors.of(context).textTertiary),
                              size: 40,
                              iconSize: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    rule.keyword,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      _buildMetaBadge(
                                        label: cat?.name ?? '原分类已删除',
                                        bgColor: cat != null
                                            ? cat.color.withValues(alpha: 0.12)
                                            : (isDark
                                                  ? AppColors.expenseBgDark
                                                  : AppColors.expenseBg),
                                        textColor: cat != null
                                            ? AppColors.categoryInk(
                                                cat.color,
                                                isDark: isDark,
                                              )
                                            : (isDark
                                                  ? AppColors.expenseTextDark
                                                  : AppColors.expenseText),
                                      ),
                                      if (rule.targetName != null &&
                                          rule.targetName!.isNotEmpty)
                                        _buildMetaBadge(
                                          label: '命名：${rule.targetName}',
                                          bgColor: isDark
                                              ? AppColors.balanceBgDark
                                              : AppColors.balanceBg,
                                          textColor: isDark
                                              ? AppColors.balanceTextDark
                                              : AppColors.of(context).balance,
                                        ),
                                      if (rule.matchField != RuleMatchField.all)
                                        _buildMetaBadge(
                                          label: rule.matchField.displayName,
                                          bgColor: isDark
                                              ? AppColors.surfaceMutedDark
                                              : AppColors.surfaceMutedLight,
                                          textColor: isDark
                                              ? AppColors.textSecondaryDark
                                              : AppColors.of(context)
                                                    .textSecondary,
                                        ),
                                      if (rule.billSource != RuleBillSource.all)
                                        _buildMetaBadge(
                                          label: rule.billSource.displayName,
                                          bgColor: isDark
                                              ? AppColors.surfaceMutedDark
                                              : AppColors.surfaceMutedLight,
                                          textColor: isDark
                                              ? AppColors.textSecondaryDark
                                              : AppColors.of(context)
                                                    .textSecondary,
                                        ),
                                      if (rule.isRegex)
                                        _buildMetaBadge(
                                          label: '正则',
                                          bgColor: isDark
                                              ? AppColors.warningBgDark
                                              : AppColors.warningBg,
                                          textColor: isDark
                                              ? AppColors.warningTextDark
                                              : AppColors.warningText,
                                        ),
                                      if (rule.isDefault)
                                        _buildMetaBadge(
                                          label: '内置',
                                          bgColor: isDark
                                              ? AppColors.surfaceMutedDark
                                              : AppColors.surfaceMutedLight,
                                          textColor: isDark
                                              ? AppColors.textTertiaryDark
                                              : AppColors.of(context)
                                                    .textTertiary,
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Semantics(
                              label: '启用规则「${rule.keyword}」',
                              child: Switch(
                                value: rule.isEnabled,
                                onChanged: (val) async {
                                  HapticFeedback.selectionClick();
                                  try {
                                    await ruleProvider.toggleRule(rule.id, val);
                                  } catch (e) {
                                    debugPrint('切换自动分类规则失败: $e');
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                            const SnackBar(
                                              content: Text('更新规则状态失败，请重试'),
                                            ),
                                          );
                                    }
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMetaBadge({
    required String label,
    required Color bgColor,
    required Color textColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
      ),
    );
  }
}

/// 规则即时测试匹配弹窗：输入任意交易描述，实时查看命中哪条分类规则
class _RuleTestMatchSheet extends StatefulWidget {
  final CategoryType initialType;

  const _RuleTestMatchSheet({required this.initialType});

  @override
  State<_RuleTestMatchSheet> createState() => _RuleTestMatchSheetState();
}

class _RuleTestMatchSheetState extends State<_RuleTestMatchSheet> {
  late CategoryType _type;
  BillSource _source = BillSource.wechat;
  final TextEditingController _sampleController = TextEditingController();
  final TextEditingController _platformCatController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _type = widget.initialType;
  }

  @override
  void dispose() {
    _sampleController.dispose();
    _platformCatController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final ruleProvider = context.watch<CategoryRuleProvider>();
    final catProvider = context.watch<CategoryProvider>();

    final sampleText = _sampleController.text.trim();
    final platformCat = _platformCatController.text.trim();
    final hasInput = sampleText.isNotEmpty || platformCat.isNotEmpty;

    final outcome = hasInput
        ? CategoryRuleEngine.testMatch(
            sampleText: sampleText,
            platformCategory: platformCat,
            type: _type,
            source: _source,
            rules: ruleProvider.rules,
            categories: catProvider.categories,
            presetItemsMap: catProvider.presetItemsMap,
          )
        : null;
    final matchedCat = outcome != null
        ? catProvider.getCategoryById(outcome.categoryId)
        : null;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? AppColors.borderDark : AppColors.borderLight,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '测试规则匹配',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                ChoiceChip(
                  label: const Text('支出'),
                  selected: _type == CategoryType.expense,
                  onSelected: (_) =>
                      setState(() => _type = CategoryType.expense),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('收入'),
                  selected: _type == CategoryType.income,
                  onSelected: (_) =>
                      setState(() => _type = CategoryType.income),
                ),
                const SizedBox(width: 16),
                ChoiceChip(
                  label: const Text('微信'),
                  selected: _source == BillSource.wechat,
                  onSelected: (_) =>
                      setState(() => _source = BillSource.wechat),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('支付宝'),
                  selected: _source == BillSource.alipay,
                  onSelected: (_) =>
                      setState(() => _source = BillSource.alipay),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _sampleController,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: '交易对方 / 商品说明',
                hintText: '输入商户或商品试一试，例如：瑞幸咖啡、滴滴出行',
                filled: true,
                fillColor: isDark
                    ? AppColors.surfaceMutedDark
                    : AppColors.surfaceMutedLight,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _platformCatController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: '平台原分类（选填）',
                hintText: '例如：餐饮美食、交通出行',
                filled: true,
                fillColor: isDark
                    ? AppColors.surfaceMutedDark
                    : AppColors.surfaceMutedLight,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: outcome == null
                    ? (isDark
                          ? AppColors.surfaceMutedDark
                          : AppColors.surfaceMutedLight)
                    : (outcome.isFallback
                          ? (isDark
                                ? AppColors.warningBgDark
                                : AppColors.warningBg)
                          : (isDark
                                ? AppColors.incomeBgDark
                                : AppColors.incomeBg)),
                borderRadius: BorderRadius.circular(14),
              ),
              child: outcome == null
                  ? Text(
                      '输入任意商户或商品名称，即时查看自动归类结果',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark
                            ? AppColors.textSecondaryDark
                            : AppColors.of(context).textSecondary,
                      ),
                    )
                  : Row(
                      children: [
                        CategoryIconWidget(
                          iconKey: matchedCat?.iconKey ?? 'category',
                          color:
                              matchedCat?.color ??
                              (outcome.isFallback
                                  ? AppColors.of(context).warning
                                  : AppColors.of(context).income),
                          size: 40,
                          iconSize: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '命中分类：${outcome.categoryName}',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                outcome.suggestedName != null
                                    ? '${outcome.reason} · 自动命名为「${outcome.suggestedName}」'
                                    : outcome.reason,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: outcome.isFallback
                                      ? (isDark
                                            ? AppColors.warningTextDark
                                            : AppColors.warningText)
                                      : (isDark
                                            ? AppColors.incomeTextDark
                                            : AppColors.incomeText),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
