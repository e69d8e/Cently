import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/category.dart';
import '../../providers/category_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../theme/app_colors.dart';
import '../../utils/currency_format.dart';
import '../../utils/date_format_helper.dart';
import '../../widgets/category_icon_widget.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/month_picker_dialog.dart';
import '../main_navigation_screen.dart';
import '../record/add_record_screen.dart';

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen>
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

  @override
  Widget build(BuildContext context) {
    final txProvider = Provider.of<TransactionProvider>(context);
    final scope = txProvider.statsScope;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: _buildPeriodTitle(txProvider),
        bottom: TabBar(
          controller: _tabController,
          onTap: (_) => HapticFeedback.selectionClick(),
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
          tabs: const [
            Tab(text: '支出分析'),
            Tab(text: '收入分析'),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: SegmentedButton<StatsScope>(
              showSelectedIcon: false,
              style: const ButtonStyle(
                minimumSize: WidgetStatePropertyAll(Size(0, 44)),
              ),
              segments: const [
                ButtonSegment(
                  value: StatsScope.month,
                  label: Text('月度'),
                  icon: Icon(Icons.calendar_month_rounded, size: 16),
                ),
                ButtonSegment(
                  value: StatsScope.year,
                  label: Text('年度'),
                  icon: Icon(Icons.date_range_rounded, size: 16),
                ),
                ButtonSegment(
                  value: StatsScope.all,
                  label: Text('全部'),
                  icon: Icon(Icons.all_inclusive_rounded, size: 16),
                ),
              ],
              selected: {scope},
              onSelectionChanged: (selection) {
                HapticFeedback.selectionClick();
                txProvider.setStatsScope(selection.first);
              },
            ),
          ),
          if (txProvider.isLoadingStats)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: _StatsOverviewCard(
              scope: scope,
              isCurrentPeriod:
                  scope == StatsScope.all ||
                  (scope == StatsScope.month &&
                      txProvider.selectedMonth.year == DateTime.now().year &&
                      txProvider.selectedMonth.month == DateTime.now().month) ||
                  (scope == StatsScope.year &&
                      txProvider.statsYear == DateTime.now().year),
              totalIncome: txProvider.statsTotalIncome,
              totalExpense: txProvider.statsTotalExpense,
              netBalance: txProvider.statsNetBalance,
              isDark: isDark,
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildStatsView(CategoryType.expense),
                _buildStatsView(CategoryType.income),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPeriodTitle(TransactionProvider txProvider) {
    final scope = txProvider.statsScope;
    if (scope == StatsScope.all) {
      return const Text(
        '全部统计',
        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
      );
    }
    if (scope == StatsScope.year) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '上一年',
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: () {
              HapticFeedback.selectionClick();
              txProvider.previousStatsYear();
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Text(
              '${txProvider.statsYear}年',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
            ),
          ),
          IconButton(
            tooltip: '下一年',
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: () {
              HapticFeedback.selectionClick();
              txProvider.nextStatsYear();
            },
          ),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: '上个月',
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: () {
            HapticFeedback.selectionClick();
            txProvider.previousMonth();
          },
        ),
        InkWell(
          onTap: () async {
            final picked = await MonthPickerDialog.show(
              context,
              txProvider.selectedMonth,
            );
            if (picked != null) {
              await txProvider.setMonth(picked);
            }
          },
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  DateFormatHelper.formatMonth(txProvider.selectedMonth),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: '下个月',
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: () {
            HapticFeedback.selectionClick();
            txProvider.nextMonth();
          },
        ),
      ],
    );
  }

  Widget _buildStatsView(CategoryType type) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final txProvider = Provider.of<TransactionProvider>(context);
    final catProvider = Provider.of<CategoryProvider>(context);

    final scope = txProvider.statsScope;
    final stats = txProvider.getStatsCategoryStats(type);
    final topItems = txProvider.getStatsTopItemStats(type);
    final totalAmount = type == CategoryType.expense
        ? txProvider.statsTotalExpense
        : txProvider.statsTotalIncome;
    final now = DateTime.now();
    final isCurrentPeriod =
        scope == StatsScope.all ||
        (scope == StatsScope.month &&
            txProvider.selectedMonth.year == now.year &&
            txProvider.selectedMonth.month == now.month) ||
        (scope == StatsScope.year && txProvider.statsYear == now.year);

    if (stats.isEmpty || totalAmount <= 0) {
      final String subtitle = switch (scope) {
        StatsScope.month =>
          '${isCurrentPeriod ? '本月' : '当月'}还没有${type.displayName}记录',
        StatsScope.year =>
          '${isCurrentPeriod ? '本年' : '当年'}还没有${type.displayName}记录',
        StatsScope.all => '还没有${type.displayName}记录',
      };
      return EmptyState(
        title: '暂无${type.displayName}数据',
        subtitle: subtitle,
        icon: Icons.pie_chart_outline_rounded,
        action: FilledButton.icon(
          onPressed: () => AddRecordScreen.show(context),
          icon: const Icon(Icons.add),
          label: const Text('记一笔'),
        ),
      );
    }

    final dailyAvg = totalAmount / txProvider.statsDaysInRange;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
      children: [
        // Total summary banner
        _StatsSummaryBanner(
          type: type,
          totalAmount: totalAmount,
          dailyAvg: dailyAvg,
          scope: scope,
          isDark: isDark,
        ),

        const SizedBox(height: 20),

        // Category Breakdown Section
        Text(
          '分类占比排行',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: isDark
                ? AppColors.textPrimaryDark
                : AppColors.of(context).textPrimary,
          ),
        ),
        const SizedBox(height: 10),

        _CategoryBreakdownCard(
          stats: stats,
          catProvider: catProvider,
          totalAmount: totalAmount,
          type: type,
          isDark: isDark,
        ),

        if (topItems.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text(
            '高频项目名称排行',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: isDark
                  ? AppColors.textPrimaryDark
                  : AppColors.of(context).textPrimary,
            ),
          ),
          const SizedBox(height: 10),

          _TopItemsCard(topItems: topItems, isDark: isDark),
        ],
      ],
    );
  }
}

class _StatsOverviewCard extends StatelessWidget {
  final StatsScope scope;
  final bool isCurrentPeriod;
  final double totalIncome;
  final double totalExpense;
  final double netBalance;
  final bool isDark;

  const _StatsOverviewCard({
    required this.scope,
    required this.isCurrentPeriod,
    required this.totalIncome,
    required this.totalExpense,
    required this.netBalance,
    required this.isDark,
  });

  String get _incomeLabel => switch (scope) {
    StatsScope.month => isCurrentPeriod ? '本月收入' : '当月收入',
    StatsScope.year => isCurrentPeriod ? '年度总收入' : '当年总收入',
    StatsScope.all => '总收入',
  };

  String get _expenseLabel => switch (scope) {
    StatsScope.month => isCurrentPeriod ? '本月支出' : '当月支出',
    StatsScope.year => isCurrentPeriod ? '年度总支出' : '当年总支出',
    StatsScope.all => '总支出',
  };

  String get _netLabel {
    final isSurplus = netBalance >= 0;
    return switch (scope) {
      StatsScope.month =>
        '${isCurrentPeriod ? '本月' : '当月'}${isSurplus ? '盈余' : '净支出'}',
      StatsScope.year =>
        '${isCurrentPeriod ? '年度' : '当年'}总${isSurplus ? '盈余' : '净支出'}',
      StatsScope.all => isSurplus ? '总盈余' : '总净支出',
    };
  }

  Color _labelColor() =>
      isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

  @override
  Widget build(BuildContext context) {
    final incomeColor = isDark
        ? AppColors.incomeTextDark
        : AppColors.incomeText;
    final expenseColor = isDark
        ? AppColors.expenseTextDark
        : AppColors.expenseText;
    final netColor = (netBalance >= 0 ? incomeColor : expenseColor);
    final dividerColor = isDark ? AppColors.borderDark : AppColors.borderLight;

    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: dividerColor, width: 1),
        ),
        child: Row(
          children: [
            Expanded(
              child: _buildMetric(_incomeLabel, totalIncome, incomeColor),
            ),
            Container(width: 1, height: 32, color: dividerColor),
            Expanded(
              child: _buildMetric(_expenseLabel, totalExpense, expenseColor),
            ),
            Container(width: 1, height: 32, color: dividerColor),
            Expanded(
              child: _buildMetric(_netLabel, netBalance.abs(), netColor),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetric(String label, double amount, Color color) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: _labelColor(),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            CurrencyFormat.format(amount),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: color,
            ),
            maxLines: 1,
          ),
        ),
      ],
    );
  }
}

class _StatsSummaryBanner extends StatelessWidget {
  final CategoryType type;
  final double totalAmount;
  final double dailyAvg;
  final StatsScope scope;
  final bool isDark;

  const _StatsSummaryBanner({
    required this.type,
    required this.totalAmount,
    required this.dailyAvg,
    required this.scope,
    required this.isDark,
  });

  String get _totalLabel => switch (scope) {
    StatsScope.month => '本月总${type.displayName}',
    StatsScope.year => '年度总${type.displayName}',
    StatsScope.all => '总${type.displayName}',
  };

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: BoxDecoration(
          color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _totalLabel,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark
                          ? AppColors.textSecondaryDark
                          : AppColors.of(context).textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      CurrencyFormat.format(totalAmount),
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: type == CategoryType.expense
                            ? (isDark
                                  ? AppColors.textPrimaryDark
                                  : AppColors.of(context).textPrimary)
                            : (isDark
                                  ? AppColors.incomeTextDark
                                  : AppColors.incomeText),
                      ),
                      maxLines: 1,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '日均${type.displayName}',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark
                          ? AppColors.textSecondaryDark
                          : AppColors.of(context).textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      CurrencyFormat.format(dailyAvg),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: isDark
                            ? AppColors.textSecondaryDark
                            : AppColors.of(context).textSecondary,
                      ),
                      maxLines: 1,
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

class _CategoryBreakdownCard extends StatefulWidget {
  final List<CategoryStat> stats;
  final CategoryProvider catProvider;
  final double totalAmount;
  final CategoryType type;
  final bool isDark;

  const _CategoryBreakdownCard({
    required this.stats,
    required this.catProvider,
    required this.totalAmount,
    required this.type,
    required this.isDark,
  });

  @override
  State<_CategoryBreakdownCard> createState() => _CategoryBreakdownCardState();
}

class _CategoryBreakdownCardState extends State<_CategoryBreakdownCard> {
  int _touchedIndex = -1;

  @override
  Widget build(BuildContext context) {
    if (_touchedIndex >= widget.stats.length) {
      _touchedIndex = -1;
    }

    final isDark = widget.isDark;

    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
            width: 1,
          ),
        ),
        child: Column(
          children: [
            // Donut Pie Chart with center badge
            SizedBox(
              height: 190,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Semantics(
                    container: true,
                    label:
                        '分类占比：${widget.stats.map((e) => '${e.categoryName} ${(e.percentage * 100).toStringAsFixed(1)}%').join('，')}',
                    child: ExcludeSemantics(
                      child: PieChart(
                        PieChartData(
                          pieTouchData: PieTouchData(
                            touchCallback:
                                (FlTouchEvent event, pieTouchResponse) {
                                  if (!event.isInterestedForInteractions ||
                                      pieTouchResponse == null ||
                                      pieTouchResponse.touchedSection == null) {
                                    return;
                                  }
                                  final index = pieTouchResponse
                                      .touchedSection!
                                      .touchedSectionIndex;
                                  if (index < 0 ||
                                      index >= widget.stats.length) {
                                    return;
                                  }
                                  if (event is FlTapUpEvent) {
                                    HapticFeedback.selectionClick();
                                    setState(() {
                                      if (_touchedIndex == index) {
                                        _touchedIndex = -1;
                                      } else {
                                        _touchedIndex = index;
                                      }
                                    });
                                  }
                                },
                          ),
                          borderData: FlBorderData(show: false),
                          sectionsSpace: widget.stats.length > 1 ? 2.5 : 0,
                          centerSpaceRadius: 52,
                          sections: _buildPieSections(),
                        ),
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeInOut,
                      ),
                    ),
                  ),
                  // Center Data Badge
                  _buildCenterBadge(),
                ],
              ),
            ),

            const SizedBox(height: 12),
            Divider(
              height: 1,
              color: isDark ? AppColors.borderDark : AppColors.borderLight,
            ),
            const SizedBox(height: 8),

            // Breakdown List
            ...List.generate(widget.stats.length, (idx) {
              final item = widget.stats[idx];
              final cat = widget.catProvider.getCategoryById(item.categoryId);
              final color = cat?.color ?? AppColors.primary;
              // 分类色直接作文字时对比度不足，改用主题适配的前景色。
              final ink = AppColors.categoryInk(color, isDark: isDark);
              final percentStr = (item.percentage * 100).toStringAsFixed(1);
              final isSelected = idx == _touchedIndex;

              final rankColor = idx == 0
                  ? (isDark ? AppColors.rankGoldDark : AppColors.rankGold)
                  : (idx == 1
                        ? (isDark
                              ? AppColors.rankSilverDark
                              : AppColors.rankSilver)
                        : (idx == 2
                              ? (isDark
                                    ? AppColors.rankBronzeDark
                                    : AppColors.rankBronze)
                              : Colors.transparent));
              final isTopThree = idx < 3;
              final semanticLabel =
                  '${item.categoryName}，${item.count}笔记录，'
                  '${CurrencyFormat.format(item.amount)}，占比$percentStr%';

              // 点按与读屏激活动作共用同一段逻辑：跳到「明细」并聚焦该分类。
              void openCategoryRecords() {
                HapticFeedback.selectionClick();
                final txProvider = Provider.of<TransactionProvider>(
                  context,
                  listen: false,
                );
                txProvider.focusCategory(item.categoryId);
                MainNavigationScreen.switchToTab(context, 0);
              }

              return Semantics(
                button: true,
                label: semanticLabel,
                onTap: openCategoryRecords,
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Material(
                    color: isSelected
                        ? color.withValues(alpha: isDark ? 0.18 : 0.08)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: openCategoryRecords,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            // Rank Indicator
                            Container(
                              width: 24,
                              alignment: Alignment.center,
                              child: Text(
                                '#${idx + 1}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: isTopThree
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                  color: isTopThree
                                      ? rankColor
                                      : (isDark
                                            ? AppColors.textTertiaryDark
                                            : AppColors.of(context)
                                                  .textTertiary),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            CategoryIconWidget(
                              iconKey: cat?.iconKey ?? 'category',
                              color: color,
                              size: 36,
                              iconSize: 18,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          item.categoryName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: isSelected
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerRight,
                                          child: Text(
                                            CurrencyFormat.format(item.amount),
                                            maxLines: 1,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                              color: isSelected ? ink : null,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        '${item.count} 笔记录',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                          color: isDark
                                              ? AppColors.textTertiaryDark
                                              : AppColors.of(context)
                                                    .textTertiary,
                                        ),
                                      ),
                                      Text(
                                        '$percentStr%',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                          color: ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value: item.percentage.clamp(0.0, 1.0),
                                      // 轨道用分类色的淡色，深浅色下都能与进度条区分。
                                      backgroundColor: color.withValues(
                                        alpha: isDark ? 0.3 : 0.14,
                                      ),
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        ink,
                                      ),
                                      minHeight: 5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 14,
                              color: isDark
                                  ? AppColors.textTertiaryDark
                                  : AppColors.of(context).textTertiary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildCenterBadge() {
    final isDark = widget.isDark;
    Widget content;

    if (_touchedIndex >= 0 && _touchedIndex < widget.stats.length) {
      final selected = widget.stats[_touchedIndex];
      final cat = widget.catProvider.getCategoryById(selected.categoryId);
      final color = cat?.color ?? AppColors.primary;
      // 分类色直接作文字时对比度不足，改用主题适配的前景色。
      final ink = AppColors.categoryInk(color, isDark: isDark);
      final percentStr = (selected.percentage * 100).toStringAsFixed(1);

      content = Column(
        key: ValueKey('selected_${selected.categoryId}'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            selected.categoryName,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isDark
                  ? AppColors.textPrimaryDark
                  : AppColors.of(context).textPrimary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            CurrencyFormat.format(selected.amount),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: ink,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 1),
          Text(
            '$percentStr%',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: isDark
                  ? AppColors.textTertiaryDark
                  : AppColors.of(context).textTertiary,
            ),
          ),
        ],
      );
    } else {
      content = Column(
        key: const ValueKey('total_badge'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '总${widget.type.displayName}',
            style: TextStyle(
              fontSize: 11,
              color: isDark
                  ? AppColors.textSecondaryDark
                  : AppColors.of(context).textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              CurrencyFormat.format(widget.totalAmount),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: isDark
                    ? AppColors.textPrimaryDark
                    : AppColors.of(context).textPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${widget.stats.length} 个分类',
            style: TextStyle(
              fontSize: 10,
              color: isDark
                  ? AppColors.textTertiaryDark
                  : AppColors.of(context).textTertiary,
            ),
          ),
        ],
      );
    }

    return Semantics(
      button: _touchedIndex != -1,
      label: _touchedIndex != -1 ? '取消分类选中' : null,
      onTap: _touchedIndex != -1
          ? () {
              HapticFeedback.selectionClick();
              setState(() {
                _touchedIndex = -1;
              });
            }
          : null,
      child: GestureDetector(
        onTap: _touchedIndex != -1
            ? () {
                HapticFeedback.selectionClick();
                setState(() {
                  _touchedIndex = -1;
                });
              }
            : null,
        child: Container(
          width: 96,
          height: 96,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                blurRadius: 6,
              ),
            ],
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(8),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: FittedBox(fit: BoxFit.scaleDown, child: content),
          ),
        ),
      ),
    );
  }

  List<PieChartSectionData> _buildPieSections() {
    return List.generate(widget.stats.length, (i) {
      final item = widget.stats[i];
      final isTouched = i == _touchedIndex;
      final cat = widget.catProvider.getCategoryById(item.categoryId);
      final color = cat?.color ?? AppColors.primary;
      final radius = isTouched ? 34.0 : 26.0;

      return PieChartSectionData(
        color: AppColors.categoryInk(color, isDark: widget.isDark),
        value: item.amount,
        title: '',
        showTitle: false,
        radius: radius,
      );
    });
  }
}

class _TopItemsCard extends StatelessWidget {
  final List<ItemStat> topItems;
  final bool isDark;

  const _TopItemsCard({required this.topItems, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
            width: 1,
          ),
        ),
        child: Column(
          children: [
            for (int idx = 0; idx < topItems.length; idx++) ...[
              if (idx > 0) const Divider(),
              _buildTopItemRow(context, topItems[idx], idx),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTopItemRow(BuildContext context, ItemStat item, int idx) {
    final rankBg = idx == 0
        ? (isDark ? AppColors.rankGoldDark : AppColors.rankGold)
        : (idx == 1
              ? (isDark ? AppColors.rankSilverDark : AppColors.rankSilver)
              : (idx == 2
                    ? (isDark ? AppColors.rankBronzeDark : AppColors.rankBronze)
                    : (isDark
                          ? AppColors.surfaceMutedDark
                          : AppColors.surfaceMutedLight)));
    final rankTextCol = idx < 3
        ? (isDark ? Colors.black87 : Colors.white)
        : (isDark
              ? AppColors.textTertiaryDark
              : AppColors.of(context).textTertiary);
    final semanticLabel =
        '${item.name}，${item.categoryName}，共${item.count}次，'
        '${CurrencyFormat.format(item.amount)}';

    // 点按与读屏激活动作共用同一段逻辑：跳到「明细」并按项目名称搜索。
    void openItemRecords() {
      HapticFeedback.selectionClick();
      final txProvider = Provider.of<TransactionProvider>(
        context,
        listen: false,
      );
      txProvider.focusSearch(item.name);
      MainNavigationScreen.switchToTab(context, 0);
    }

    return Semantics(
      button: true,
      label: semanticLabel,
      onTap: openItemRecords,
      excludeSemantics: true,
      child: InkWell(
        onTap: openItemRecords,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: rankBg,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(
                    '${idx + 1}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: rankTextCol,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      '${item.categoryName} · 共 ${item.count} 次',
                      style: TextStyle(
                        fontSize: 11,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: isDark
                            ? AppColors.textTertiaryDark
                            : AppColors.of(context).textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                CurrencyFormat.format(item.amount),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: isDark
                    ? AppColors.textTertiaryDark
                    : AppColors.of(context).textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
