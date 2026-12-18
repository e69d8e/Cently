import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/category.dart';
import '../../models/recurring_rule.dart';
import '../../providers/category_provider.dart';
import '../../providers/recurring_rule_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../services/recurring_rule_engine.dart';
import '../../theme/app_colors.dart';
import '../../utils/currency_format.dart';
import '../../widgets/category_icon_widget.dart';
import '../../widgets/empty_state.dart';
import 'edit_recurring_rule_sheet.dart';

/// 自动续费管理页面：按年 / 按月设置的续费列表，支持启停、新增、编辑与删除。
/// 到期的扣款会在打开应用时自动记账。
class RecurringRulesScreen extends StatelessWidget {
  const RecurringRulesScreen({super.key});

  static Future<void> show(BuildContext context) {
    return Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const RecurringRulesScreen()),
    );
  }

  /// 规则变更后立即处理到期扣款并刷新月记录。
  Future<void> _refreshTransactions(BuildContext context) async {
    await context.read<TransactionProvider>().loadCurrentMonth();
  }

  Future<void> _openEditor(BuildContext context, {RecurringRule? rule}) async {
    final saved = await EditRecurringRuleSheet.show(context, initialRule: rule);
    if (saved == null || !context.mounted) return;
    await _refreshTransactions(context);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(rule == null ? '已添加自动续费' : '已保存自动续费'),
        duration: const Duration(milliseconds: 1400),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final recurringProvider = context.watch<RecurringRuleProvider>();
    final catProvider = context.watch<CategoryProvider>();
    final rules = recurringProvider.rules;
    final today = RecurringRuleEngine.dateOnly(DateTime.now());
    final hintTextStyle = TextStyle(
      fontSize: 11,
      color: isDark
          ? AppColors.textTertiaryDark
          : AppColors.of(context).textTertiary,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('自动续费'),
        actions: [
          if (rules.isNotEmpty)
            IconButton(
              tooltip: '说明',
              icon: const Icon(Icons.help_outline_rounded),
              onPressed: () => _showHelp(context),
            ),
        ],
      ),
      body: rules.isEmpty
          ? EmptyState(
              title: '暂无自动续费',
              subtitle: '设置每月或每年固定日期的续费，到期后打开应用即自动记账',
              icon: Icons.autorenew_rounded,
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 14,
                        color: isDark
                            ? AppColors.textTertiaryDark
                            : AppColors.of(context).textTertiary,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '到期后打开应用时自动记账，错过的扣款会一并补记',
                          style: hintTextStyle,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    itemCount: rules.length,
                    itemBuilder: (context, index) {
                      final rule = rules[index];
                      final cat = catProvider.getCategoryById(rule.categoryId);
                      final isExpense = rule.type == CategoryType.expense;
                      final nextDate = rule.isEnabled
                          ? RecurringRuleEngine.nextChargeDate(
                              rule,
                              today: today,
                            )
                          : null;
                      final schedule = RecurringRuleEngine.describeSchedule(
                        rule.frequency,
                        rule.dayOfMonth,
                        rule.monthOfYear,
                      );

                      final mutedBg = isDark
                          ? AppColors.surfaceMutedDark
                          : AppColors.surfaceMutedLight;
                      final secondaryText = isDark
                          ? AppColors.textSecondaryDark
                          : AppColors.of(context).textSecondary;

                      return Opacity(
                        key: ValueKey(rule.id),
                        opacity: rule.isEnabled ? 1.0 : 0.56,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: Material(
                            color: isDark
                                ? AppColors.surfaceDark
                                : AppColors.surfaceLight,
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
                              onTap: () => _openEditor(context, rule: rule),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  12,
                                  8,
                                  12,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        CategoryIconWidget(
                                          iconKey: cat?.iconKey ?? 'category',
                                          color:
                                              cat?.color ??
                                              (isExpense
                                                  ? (isDark
                                                        ? AppColors
                                                              .expenseTextDark
                                                        : AppColors.of(context)
                                                              .expense)
                                                  : (isDark
                                                        ? AppColors
                                                              .incomeTextDark
                                                        : AppColors.of(context)
                                                              .income)),
                                          size: 40,
                                          iconSize: 20,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                rule.name,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 14,
                                                ),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                schedule,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: secondaryText,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          '${isExpense ? '-' : '+'}${CurrencyFormat.format(rule.amount)}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                            color: isExpense
                                                ? (isDark
                                                      ? AppColors
                                                            .expenseTextDark
                                                      : AppColors.expenseText)
                                                : (isDark
                                                      ? AppColors.incomeTextDark
                                                      : AppColors.incomeText),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Semantics(
                                          label: '启用自动续费「${rule.name}」',
                                          child: Switch(
                                            key: ValueKey(
                                              'recurring_switch_${rule.id}',
                                            ),
                                            value: rule.isEnabled,
                                            onChanged: (val) async {
                                              try {
                                                await recurringProvider
                                                    .toggleRule(rule.id, val);
                                                if (val && context.mounted) {
                                                  await _refreshTransactions(
                                                    context,
                                                  );
                                                }
                                              } catch (e) {
                                                debugPrint('切换自动续费失败: $e');
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(context)
                                                      .showSnackBar(
                                                        const SnackBar(
                                                          content: Text(
                                                            '更新自动续费状态失败，请重试',
                                                          ),
                                                        ),
                                                      );
                                                }
                                              }
                                            },
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        _buildMetaBadge(
                                          label: cat?.name ?? '原分类已删除',
                                          bgColor: cat != null
                                              ? cat.color.withValues(
                                                  alpha: 0.12,
                                                )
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
                                        _buildMetaBadge(
                                          label: nextDate == null
                                              ? '已暂停'
                                              : '下次：${RecurringRuleEngine.formatDate(nextDate)}',
                                          bgColor: nextDate == null
                                              ? mutedBg
                                              : (isDark
                                                    ? AppColors.balanceBgDark
                                                    : AppColors.balanceBg),
                                          textColor: nextDate == null
                                              ? secondaryText
                                              : (isDark
                                                    ? AppColors.balanceTextDark
                                                    : AppColors.of(context)
                                                          .balance),
                                        ),
                                        if (rule.remark != null &&
                                            rule.remark!.isNotEmpty)
                                          _buildMetaBadge(
                                            label: rule.remark!,
                                            bgColor: mutedBg,
                                            textColor: secondaryText,
                                          ),
                                      ],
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
            ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            height: 48,
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('recurring_add'),
              onPressed: () => _openEditor(context),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              icon: const Icon(Icons.add_rounded),
              label: const Text('添加自动续费'),
            ),
          ),
        ),
      ),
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

  void _showHelp(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('自动续费如何工作'),
        content: const Text(
          '为每个月或每年的固定日期设置续费，例如「每月 1 日」「每年 1 月 1 日」。'
          '到期后打开应用时会自动记一笔账，错过的扣款会在下次打开时一并补记；'
          '如果某次扣款已手动记录或已删除，不会重复记录。'
          '本功能仅用于记账提醒，不会产生任何真实扣款。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }
}
