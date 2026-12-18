import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/category.dart';
import '../../providers/category_provider.dart';
import '../../theme/app_colors.dart';
import '../../widgets/category_icon_widget.dart';
import '../../widgets/empty_state.dart';
import 'category_detail_screen.dart';
import 'edit_category_dialog.dart';

class CategoryManageScreen extends StatefulWidget {
  const CategoryManageScreen({super.key});

  @override
  State<CategoryManageScreen> createState() => _CategoryManageScreenState();
}

class _CategoryManageScreenState extends State<CategoryManageScreen>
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

  void _confirmResetDefaults(BuildContext context, CategoryProvider provider) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('恢复默认分类与预设？'),
        content: const Text(
          '将删除全部分类与预设名称（包括您自己添加的），并恢复为内置默认内容。此操作不可撤销。已有记账记录不会被删除，但引用了自定义分类的记录将失去分类归属。',
        ),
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
                debugPrint('恢复默认分类失败: $e');
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('恢复默认失败，请重试')));
                }
                return;
              }
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('已恢复默认分类与预设')));
              }
            },
            child: const Text('确认恢复'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final catProvider = Provider.of<CategoryProvider>(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('类型与名称管理'),
        actions: [
          IconButton(
            tooltip: '恢复默认预设',
            icon: const Icon(Icons.restart_alt_rounded),
            onPressed: () => _confirmResetDefaults(context, catProvider),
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
          tabs: const [
            Tab(text: '支出分类'),
            Tab(text: '收入分类'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildCategoryList(
            context,
            catProvider,
            catProvider.expenseCategories,
            CategoryType.expense,
            isDark,
          ),
          _buildCategoryList(
            context,
            catProvider,
            catProvider.incomeCategories,
            CategoryType.income,
            isDark,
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
              onPressed: () {
                final currentType = _tabController.index == 0
                    ? CategoryType.expense
                    : CategoryType.income;
                EditCategoryDialog.show(context, defaultType: currentType);
              },
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              icon: const Icon(Icons.add_rounded),
              label: const Text('添加分类'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryList(
    BuildContext context,
    CategoryProvider provider,
    List<Category> categories,
    CategoryType type,
    bool isDark,
  ) {
    if (categories.isEmpty) {
      return EmptyState(
        title: '暂无${type.displayName}分类',
        subtitle: '点击下方按钮添加新分类',
        icon: Icons.category_outlined,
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
              Text(
                '长按分类卡片拖动排序',
                style: TextStyle(
                  fontSize: 11,
                  color: isDark
                      ? AppColors.textTertiaryDark
                      : AppColors.of(context).textTertiary,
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
            itemCount: categories.length,
            onReorderItem: (oldIndex, newIndex) {
              HapticFeedback.selectionClick();
              provider.reorderCategories(type, oldIndex, newIndex);
            },
            itemBuilder: (context, index) {
              final cat = categories[index];
              final presets = provider.getPresetsForCategory(cat.id);

              return ReorderableDelayedDragStartListener(
                key: ValueKey(cat.id),
                index: index,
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
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      leading: CategoryIconWidget(
                        iconKey: cat.iconKey,
                        color: cat.color,
                        size: 42,
                        iconSize: 22,
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              cat.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 16,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.surfaceMutedDark
                                  : AppColors.surfaceMutedLight,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${presets.length} 个预设',
                              style: TextStyle(
                                fontSize: 11,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                                color: isDark
                                    ? AppColors.textSecondaryDark
                                    : AppColors.of(context).textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      subtitle: Text(
                        presets.isEmpty
                            ? '暂无预设名称'
                            : presets.take(3).map((p) => p.name).join('、') +
                                  (presets.length > 3 ? '...' : ''),
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? AppColors.textSecondaryDark
                              : AppColors.of(context).textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        color: isDark
                            ? AppColors.textTertiaryDark
                            : AppColors.of(context).textTertiary,
                      ),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) =>
                                CategoryDetailScreen(category: cat),
                          ),
                        );
                      },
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
}
