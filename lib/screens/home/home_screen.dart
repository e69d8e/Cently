import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/category.dart';
import '../../models/recurring_rule.dart';
import '../../models/transaction_record.dart';
import '../../providers/category_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../theme/app_colors.dart';
import '../../utils/currency_format.dart';
import '../../utils/date_format_helper.dart';
import '../../widgets/category_icon_widget.dart';
import '../../widgets/date_or_month_picker_sheet.dart';
import '../../widgets/empty_state.dart';
import '../main_navigation_screen.dart';
import '../record/add_record_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  bool _isSearching = false;
  bool _searchAutofocus = true;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _listController = ScrollController();
  ValueNotifier<int>? _tabReselectSignal;
  TransactionProvider? _txProvider;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 监听底部导航「再次点击当前 Tab」信号：平滑滚回列表顶部
      _tabReselectSignal = MainNavigationScreen.tabReselectSignal(context, 0);
      _tabReselectSignal?.addListener(_handleTabReselected);
      // 监听自动续费记账提示：有补记时在首页提示一次
      _txProvider = context.read<TransactionProvider>();
      _txProvider?.addListener(_handleRecurringNotice);
    });
  }

  void _handleRecurringNotice() {
    if (!mounted) return;
    final notice = _txProvider?.recurringNotice;
    if (notice == null) return;
    _txProvider?.clearRecurringNotice();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(notice), duration: const Duration(seconds: 3)),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 回到前台时重新处理到期的自动续费并刷新当月记录
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<TransactionProvider>().loadCurrentMonth();
    }
  }

  void _handleTabReselected() {
    if (!_listController.hasClients) return;
    _listController.animateTo(
      0,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabReselectSignal?.removeListener(_handleTabReselected);
    _txProvider?.removeListener(_handleRecurringNotice);
    _listController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<bool?> _showDeleteConfirmDialog(
    BuildContext context,
    TransactionRecord record,
  ) {
    return showDialog<bool>(
      context: context,
      builder: (confirmCtx) => AlertDialog(
        title: const Text('删除此笔记录？'),
        content: Text(
          '确认删除「${record.name}」${CurrencyFormat.format(record.amount)} 的记账记录？删除后可在 30 天内从回收站恢复。',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(confirmCtx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.of(confirmCtx).expenseFill,
              foregroundColor: AppColors.of(confirmCtx).onExpenseFill,
            ),
            onPressed: () => Navigator.pop(confirmCtx, true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
  }

  void _showTransactionDetails(BuildContext context, TransactionRecord record) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final catProvider = Provider.of<CategoryProvider>(context, listen: false);
    final txProvider = Provider.of<TransactionProvider>(context, listen: false);
    final category = catProvider.getCategoryById(record.categoryId);
    final isExpense = record.type == CategoryType.expense;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        decoration: BoxDecoration(
          color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.black12,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                CategoryIconWidget(
                  iconKey: category?.iconKey ?? 'category',
                  color:
                      category?.color ??
                      (isExpense
                          ? AppColors.of(context).expense
                          : AppColors.of(context).income),
                  size: 52,
                  iconSize: 26,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        record.name,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${record.type.displayName} · ${record.categoryName}',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                Text(
                  '${isExpense ? '-' : '+'}${CurrencyFormat.format(record.amount)}',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: isExpense
                        ? AppColors.of(context).expense
                        : AppColors.of(context).income,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const Divider(),
            const SizedBox(height: 14),

            _buildDetailRow(
              '记录时间',
              '${DateFormatHelper.formatDayHeader(record.dateTime)} ${DateFormatHelper.formatTime(record.dateTime)}',
              isDark,
            ),
            if (record.remark != null && record.remark!.isNotEmpty) ...[
              const SizedBox(height: 10),
              _buildDetailRow('备注信息', record.remark!, isDark),
            ],
            if (RecurringRule.isAutoGeneratedExternalId(record.externalId)) ...[
              const SizedBox(height: 10),
              _buildDetailRow('自动续费', '本条由自动续费到期自动记录，可在「设置 → 自动续费」中管理', isDark),
            ],

            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.of(context).expense,
                      side: BorderSide(color: AppColors.of(context).expense),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('删除'),
                    onPressed: () async {
                      final confirmed = await _showDeleteConfirmDialog(
                        context,
                        record,
                      );

                      if (confirmed == true && context.mounted) {
                        Navigator.pop(ctx);
                        await txProvider.deleteTransaction(record.id);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).hideCurrentSnackBar();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: const Text('已移至回收站（30 天内可在回收站恢复）'),
                              duration: const Duration(milliseconds: 4000),
                              persist: false,
                              behavior: SnackBarBehavior.floating,
                              margin: const EdgeInsets.fromLTRB(16, 0, 16, 80),
                              dismissDirection: DismissDirection.horizontal,
                              action: SnackBarAction(
                                label: '撤销',
                                textColor: AppColors.incomeTextDark,
                                onPressed: () {
                                  ScaffoldMessenger.of(context)
                                      .hideCurrentSnackBar();
                                  txProvider.restoreTransaction(record.id);
                                },
                              ),
                            ),
                          );
                        }
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isDark
                          ? AppColors.textPrimaryDark
                          : AppColors.primary,
                      side: BorderSide(
                        color: isDark
                            ? AppColors.borderDark
                            : AppColors.borderLight,
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('再记一笔'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      AddRecordScreen.show(
                        context,
                        initialCategory: category,
                        initialName: record.name,
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('编辑'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      AddRecordScreen.show(context, initialRecord: record);
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value, bool isDark) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 70,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: isDark
                  ? AppColors.textSecondaryDark
                  : AppColors.of(context).textSecondary,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: isDark
                  ? AppColors.textPrimaryDark
                  : AppColors.of(context).textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final txProvider = Provider.of<TransactionProvider>(context);
    final catProvider = Provider.of<CategoryProvider>(context);

    // 搜索词由其他页面设置时（如统计页高频项目跳转），自动展开搜索栏且不弹出键盘
    if (!_isSearching && txProvider.searchQuery.isNotEmpty) {
      _isSearching = true;
      _searchAutofocus = false;
      _searchController.text = txProvider.searchQuery;
    } else if (_isSearching &&
        _searchController.text != txProvider.searchQuery) {
      // 搜索栏已展开但搜索词被外部更新（统计页跳转），同步输入框内容
      _searchController.text = txProvider.searchQuery;
    }

    final sortedGroups = txProvider.sortedDailyGroups;

    final now = DateTime.now();
    final isCurrentPeriod =
        (!txProvider.isDayMode &&
            txProvider.selectedMonth.year == now.year &&
            txProvider.selectedMonth.month == now.month) ||
        (txProvider.isDayMode &&
            txProvider.selectedDay != null &&
            txProvider.selectedDay!.year == now.year &&
            txProvider.selectedDay!.month == now.month &&
            txProvider.selectedDay!.day == now.day);

    return Scaffold(
      appBar: AppBar(
        title: InkWell(
          onTap: () async {
            final result = await DateOrMonthPickerSheet.show(
              context,
              initialMonth: txProvider.selectedMonth,
              initialDay: txProvider.selectedDay,
              recordedDays: txProvider.recordedDaysInMonth,
            );
            if (result != null) {
              if (result.isDayMode) {
                await txProvider.selectDay(result.selectedDate);
              } else {
                await txProvider.setMonth(result.selectedDate);
              }
            }
          },
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    txProvider.isDayMode
                        ? DateFormatHelper.formatDayHeader(
                            txProvider.selectedDay!,
                          )
                        : DateFormatHelper.formatMonth(
                            txProvider.selectedMonth,
                          ),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 17,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
              ],
            ),
          ),
        ),
        actions: [
          if (!isCurrentPeriod)
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  minimumSize: const Size(44, 44),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  if (txProvider.isDayMode) {
                    txProvider.selectDay(now);
                  } else {
                    txProvider.setMonth(DateTime(now.year, now.month));
                  }
                },
                child: Semantics(
                  button: true,
                  label: txProvider.isDayMode ? '回到今天' : '回到本月',
                  excludeSemantics: true,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    if (txProvider.isDayMode) {
                      txProvider.selectDay(now);
                    } else {
                      txProvider.setMonth(DateTime(now.year, now.month));
                    }
                  },
                  child: Tooltip(
                    message: txProvider.isDayMode ? '回到今天' : '回到本月',
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary
                            .withValues(alpha: isDark ? 0.25 : 0.08),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.primary
                              .withValues(alpha: isDark ? 0.4 : 0.2),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        '今',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? AppColors.textPrimaryDark
                              : AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          IconButton(
            tooltip: _isSearching ? '关闭搜索' : '搜索记录',
            icon: Icon(_isSearching ? Icons.close : Icons.search_rounded),
            onPressed: () {
              HapticFeedback.selectionClick();
              setState(() {
                _isSearching = !_isSearching;
                _searchAutofocus = _isSearching;
                if (!_isSearching) {
                  _searchController.clear();
                  txProvider.setSearchQuery('');
                }
              });
            },
          ),
          IconButton(
            tooltip: txProvider.isDayMode ? '前一天' : '上个月',
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: () {
              HapticFeedback.selectionClick();
              txProvider.previousPeriod();
            },
          ),
          IconButton(
            tooltip: txProvider.isDayMode ? '后一天' : '下个月',
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: () {
              HapticFeedback.selectionClick();
              txProvider.nextPeriod();
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          // Search Input Bar (if open)
          if (_isSearching)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _searchController,
                    autofocus: _searchAutofocus,
                    onChanged: (val) => txProvider.setSearchQuery(val),
                    decoration: InputDecoration(
                      hintText: '搜索本月分类、名称或备注...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                txProvider.setSearchQuery('');
                              },
                            )
                          : null,
                      isDense: true,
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
                  if (txProvider.searchQuery.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        '本月共匹配到 ${sortedGroups.fold<int>(0, (sum, g) => sum + g.records.length)} 笔记录',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: isDark
                              ? AppColors.textSecondaryDark
                              : AppColors.of(context).textSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

          // Day Mode Filter Banner (if filtered to specific day)
          if (txProvider.isDayMode)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.surfaceMutedDark
                    : AppColors.surfaceMutedLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.event_note_rounded,
                        size: 16,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '当前单日视图：${DateFormatHelper.formatDayHeader(txProvider.selectedDay!)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  InkWell(
                    onTap: () => txProvider.clearSelectedDay(),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      // 触控区补到 44 高，视觉上仍是小标签。
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 11,
                      ),
                      child: Row(
                        children: [
                          Text(
                            '查看整月',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Monthly / Daily Summary Card
          _buildMonthlySummaryCard(txProvider, isDark),

          // Category Quick Filter Bar (if filtered)
          if (txProvider.filterCategoryId != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              color: isDark
                  ? AppColors.surfaceDark
                  : AppColors.surfaceMutedLight,
              child: Row(
                children: [
                  const Text('已筛选分类', style: TextStyle(fontSize: 12)),
                  const SizedBox(width: 8),
                  Chip(
                    label: Text(
                      catProvider
                              .getCategoryById(txProvider.filterCategoryId!)
                              ?.name ??
                          '分类',
                      style: const TextStyle(fontSize: 11),
                    ),
                    onDeleted: () => txProvider.setFilterCategory(null),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),

          // Daily Grouped Transaction Records
          Expanded(
            child: txProvider.isLoading
                ? const Center(child: CircularProgressIndicator())
                : sortedGroups.isEmpty
                ? (txProvider.searchQuery.isNotEmpty ||
                          txProvider.filterCategoryId != null)
                      ? EmptyState(
                          title: '未找到匹配的记账记录',
                          subtitle: '可以尝试清空搜索关键字或分类筛选',
                          icon: Icons.search_off_rounded,
                          action: OutlinedButton.icon(
                            onPressed: () {
                              _searchController.clear();
                              txProvider.setSearchQuery('');
                              txProvider.setFilterCategory(null);
                              setState(() {
                                _isSearching = false;
                              });
                            },
                            icon: const Icon(Icons.clear_all_rounded, size: 18),
                            label: const Text('清空筛选条件'),
                          ),
                        )
                      : EmptyState(
                          title: txProvider.isDayMode
                              ? '${DateFormatHelper.formatDayHeader(txProvider.selectedDay!)} 暂无记账'
                              : '${DateFormatHelper.formatMonth(txProvider.selectedMonth)} 暂无记账记录',
                          subtitle: '点击下方「记一笔」开启极简记账',
                          icon: Icons.receipt_long_outlined,
                          action: FilledButton.icon(
                            onPressed: () => AddRecordScreen.show(context),
                            icon: const Icon(Icons.add),
                            label: const Text('记一笔'),
                          ),
                        )
                : ListView.builder(
                    controller: _listController,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
                    itemCount: sortedGroups.length,
                    itemBuilder: (context, dateIndex) {
                      final group = sortedGroups[dateIndex];

                      return _DayGroupCard(
                        key: ValueKey(group.date.millisecondsSinceEpoch),
                        group: group,
                        isDark: isDark,
                        catProvider: catProvider,
                        searchQuery: txProvider.searchQuery,
                        onTapRecord: (record) =>
                            _showTransactionDetails(context, record),
                        onDeleteRecord: (record) async {
                          final confirmed = await _showDeleteConfirmDialog(
                            context,
                            record,
                          );
                          if (confirmed == true) {
                            await txProvider.deleteTransaction(record.id);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context)
                                  .hideCurrentSnackBar();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: const Text('已移至回收站（30 天内可在回收站恢复）'),
                                  duration: const Duration(milliseconds: 4000),
                                  persist: false,
                                  behavior: SnackBarBehavior.floating,
                                  margin: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    80,
                                  ),
                                  dismissDirection: DismissDirection.horizontal,
                                  action: SnackBarAction(
                                    label: '撤销',
                                    textColor: AppColors.incomeTextDark,
                                    onPressed: () {
                                      ScaffoldMessenger.of(context)
                                          .hideCurrentSnackBar();
                                      txProvider.restoreTransaction(record.id);
                                    },
                                  ),
                                ),
                              );
                            }
                            return true;
                          }
                          return false;
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthlySummaryCard(TransactionProvider txProvider, bool isDark) {
    final isDay = txProvider.isDayMode;
    final expense = txProvider.currentViewExpense;
    final income = txProvider.currentViewIncome;
    final balance = txProvider.currentViewBalance;
    final totalCount = txProvider.sortedDailyGroups.fold<int>(
      0,
      (sum, g) => sum + g.records.length,
    );

    final balanceColor = balance > 0
        ? AppColors.of(context).income
        : (balance < 0
              ? AppColors.of(context).expense
              : (isDark
                    ? AppColors.textPrimaryDark
                    : AppColors.of(context).textPrimary));

    final summaryLabel =
        '${isDay ? '当日' : '本月'}收支结余 ${CurrencyFormat.format(balance)}，'
        '总支出 ${CurrencyFormat.format(expense)}，'
        '总收入 ${CurrencyFormat.format(income)}，共 $totalCount 笔';

    return Semantics(
      button: true,
      label: summaryLabel,
      onTap: () => MainNavigationScreen.switchToTab(context, 1),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (details) {
          final velocity = details.primaryVelocity ?? 0;
          if (velocity < -260) {
            HapticFeedback.selectionClick();
            txProvider.nextPeriod();
          } else if (velocity > 260) {
            HapticFeedback.selectionClick();
            txProvider.previousPeriod();
          }
        },
        child: RepaintBoundary(
          child: Tooltip(
            message: '查看本月统计图表（左右滑动切换周期）',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => MainNavigationScreen.switchToTab(context, 1),
                child: Container(
                  margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.surfaceDark
                        : AppColors.surfaceLight,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isDark
                          ? AppColors.borderDark
                          : AppColors.borderLight,
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: isDark
                            ? Colors.black.withValues(alpha: 0.25)
                            : AppColors.primary.withValues(alpha: 0.03),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Top Row: Header & Period Badge
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: balance >= 0
                                      ? AppColors.of(context).income
                                      : AppColors.of(context).expense,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                isDay ? '当日收支结余' : '收支结余',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: isDark
                                      ? AppColors.textSecondaryDark
                                      : AppColors.of(context).textSecondary,
                                ),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.surfaceMutedDark
                                  : AppColors.surfaceMutedLight,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              isDay ? '共 $totalCount 笔流水' : '本月 $totalCount 笔',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: isDark
                                    ? AppColors.textSecondaryDark
                                    : AppColors.of(context).textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      // Hero Balance Amount
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        transitionBuilder: (child, animation) =>
                            FadeTransition(opacity: animation, child: child),
                        child: Row(
                          key: ValueKey('${isDay}_$balance'),
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              '¥',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                color: balanceColor,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const SizedBox(width: 4),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                CurrencyFormat.format(
                                  balance,
                                  showSymbol: false,
                                ),
                                style: TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.5,
                                  color: balanceColor,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 14),

                      // Bottom Two Sub-Cards: Expense & Income
                      Row(
                        children: [
                          // Expense Pill Card
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? AppColors.expenseBgDark
                                    : AppColors.expenseBg,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.arrow_outward_rounded,
                                        size: 14,
                                        color: AppColors.of(context).expense,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        isDay ? '当日支出' : '总支出',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w500,
                                          color: isDark
                                              ? AppColors.textSecondaryDark
                                              : AppColors.of(context)
                                                    .textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 250),
                                    child: Text(
                                      CurrencyFormat.format(expense),
                                      key: ValueKey('${isDay}_$expense'),
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.of(context).expense,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),

                          // Income Pill Card
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? AppColors.incomeBgDark
                                    : AppColors.incomeBg,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.arrow_downward_rounded,
                                        size: 14,
                                        color: AppColors.of(context).income,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        isDay ? '当日收入' : '总收入',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w500,
                                          color: isDark
                                              ? AppColors.textSecondaryDark
                                              : AppColors.of(context)
                                                    .textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 250),
                                    child: Text(
                                      CurrencyFormat.format(income),
                                      key: ValueKey('${isDay}_$income'),
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.of(context).income,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DayGroupCard extends StatelessWidget {
  final DailyTransactionGroup group;
  final bool isDark;
  final CategoryProvider catProvider;
  final String searchQuery;
  final ValueChanged<TransactionRecord> onTapRecord;
  final Future<bool> Function(TransactionRecord) onDeleteRecord;

  const _DayGroupCard({
    super.key,
    required this.group,
    required this.isDark,
    required this.catProvider,
    required this.searchQuery,
    required this.onTapRecord,
    required this.onDeleteRecord,
  });

  @override
  Widget build(BuildContext context) {
    final date = group.date;
    final dayRecords = group.records;
    final dayExpense = group.totalExpense;
    final dayIncome = group.totalIncome;

    return RepaintBoundary(
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
            width: 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Day Header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    DateFormatHelper.formatDayHeader(date),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? AppColors.textSecondaryDark
                          : AppColors.of(context).textSecondary,
                    ),
                  ),
                  Row(
                    children: [
                      if (dayExpense > 0) ...[
                        Text(
                          '支 ${CurrencyFormat.format(dayExpense)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: isDark
                                ? AppColors.textSecondaryDark
                                : AppColors.of(context).textSecondary,
                          ),
                        ),
                        if (dayIncome > 0) const SizedBox(width: 8),
                      ],
                      if (dayIncome > 0)
                        Text(
                          '收 ${CurrencyFormat.format(dayIncome)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: isDark
                                ? AppColors.incomeTextDark
                                : AppColors.incomeText,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(),

            // List of records for this day
            ...dayRecords.map((record) {
              final cat = catProvider.getCategoryById(record.categoryId);
              return _TransactionRecordTile(
                key: ValueKey(record.id),
                record: record,
                category: cat,
                isDark: isDark,
                searchQuery: searchQuery,
                onTap: () => onTapRecord(record),
                onDelete: () => onDeleteRecord(record),
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _TransactionRecordTile extends StatelessWidget {
  final TransactionRecord record;
  final Category? category;
  final bool isDark;
  final String searchQuery;
  final VoidCallback onTap;
  final Future<bool> Function() onDelete;

  const _TransactionRecordTile({
    super.key,
    required this.record,
    required this.category,
    required this.isDark,
    required this.searchQuery,
    required this.onTap,
    required this.onDelete,
  });

  Color get _highlightColor =>
      isDark ? AppColors.searchHighlightDark : AppColors.searchHighlight;

  @override
  Widget build(BuildContext context) {
    final isExpense = record.type == CategoryType.expense;

    return Dismissible(
      key: ValueKey(record.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: AppColors.of(context).expense,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.delete_outline_rounded, color: Colors.white, size: 20),
            SizedBox(width: 4),
            Text(
              '删除',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
      confirmDismiss: (direction) async {
        HapticFeedback.mediumImpact();
        return await onDelete();
      },
      child: Semantics(
        button: true,
        child: MergeSemantics(
          child: InkWell(
            onTap: onTap,
            onLongPress: () {
              HapticFeedback.mediumImpact();
              onTap();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  CategoryIconWidget(
                    iconKey: category?.iconKey ?? 'category',
                    color:
                        category?.color ??
                        (isExpense
                            ? AppColors.of(context).expense
                            : AppColors.of(context).income),
                    size: 38,
                    iconSize: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _HighlightedText(
                                text: record.name,
                                query: searchQuery,
                                highlightColor: _highlightColor,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (record.categoryName.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 72),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? AppColors.surfaceMutedDark
                                        : AppColors.surfaceMutedLight,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: _HighlightedText(
                                    text: record.categoryName,
                                    query: searchQuery,
                                    highlightColor: _highlightColor,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: isDark
                                          ? AppColors.textSecondaryDark
                                          : AppColors.of(context).textSecondary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (record.remark != null &&
                            record.remark!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          _HighlightedText(
                            text: record.remark!,
                            query: searchQuery,
                            highlightColor: _highlightColor,
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark
                                  ? AppColors.textTertiaryDark
                                  : AppColors.of(context).textTertiary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _HighlightedText(
                        text:
                            '${isExpense ? '-' : '+'}${CurrencyFormat.format(record.amount)}',
                        query: searchQuery,
                        highlightColor: _highlightColor,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: isExpense
                              ? (isDark
                                    ? AppColors.textPrimaryDark
                                    : AppColors.of(context).textPrimary)
                              : (isDark
                                    ? AppColors.incomeTextDark
                                    : AppColors.incomeText),
                        ),
                      ),
                      Text(
                        DateFormatHelper.formatTime(record.dateTime),
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark
                              ? AppColors.textTertiaryDark
                              : AppColors.of(context).textTertiary,
                        ),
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
  }
}

/// 命中搜索关键词的文本组件：将匹配片段以主题高亮色加粗展示，其余保持原样式。
class _HighlightedText extends StatelessWidget {
  final String text;
  final String query;
  final TextStyle? style;
  final Color highlightColor;
  final int? maxLines;
  final TextOverflow? overflow;

  const _HighlightedText({
    required this.text,
    required this.query,
    required this.highlightColor,
    this.style,
    this.maxLines,
    this.overflow,
  });

  @override
  Widget build(BuildContext context) {
    final baseStyle = style ?? const TextStyle();
    final normalizedQuery = query.trim().toLowerCase();
    if (normalizedQuery.isEmpty) {
      return Text(
        text,
        style: baseStyle,
        maxLines: maxLines,
        overflow: overflow,
      );
    }

    final lowerText = text.toLowerCase();
    final spans = <TextSpan>[];
    int cursor = 0;
    while (true) {
      final index = lowerText.indexOf(normalizedQuery, cursor);
      if (index < 0) {
        if (cursor < text.length) {
          spans.add(TextSpan(text: text.substring(cursor)));
        }
        break;
      }
      if (index > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, index)));
      }
      spans.add(
        TextSpan(
          text: text.substring(index, index + normalizedQuery.length),
          style: TextStyle(color: highlightColor, fontWeight: FontWeight.w700),
        ),
      );
      cursor = index + normalizedQuery.length;
    }

    return Text.rich(
      TextSpan(style: baseStyle, children: spans),
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}
