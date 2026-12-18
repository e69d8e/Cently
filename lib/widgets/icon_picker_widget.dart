import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_icons.dart';

/// 图标选择器：分类筛选 chip 44 高、图标格带中文名称与选中状态，
/// 选中态配色随主题切换（深色下不再用浅色主题的 primary）。
class IconPickerWidget extends StatefulWidget {
  final String selectedIconKey;
  final ValueChanged<String> onSelected;

  const IconPickerWidget({
    super.key,
    required this.selectedIconKey,
    required this.onSelected,
  });

  @override
  State<IconPickerWidget> createState() => _IconPickerWidgetState();
}

class _IconPickerWidgetState extends State<IconPickerWidget> {
  String _selectedCategory = '全部';

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final categories = AppIcons.iconCategories.keys.toList();
    final icons = _selectedCategory == '全部'
        ? AppIcons.getAllIconKeys()
        : (AppIcons.iconCategories[_selectedCategory] ??
              AppIcons.getAllIconKeys());

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Category filter chips
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: categories.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (context, index) {
              final cat = categories[index];
              final isCatSelected = cat == _selectedCategory;
              return Semantics(
                button: true,
                selected: isCatSelected,
                label: '$cat${isCatSelected ? '，已选中' : ''}',
                onTap: () => setState(() => _selectedCategory = cat),
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _selectedCategory = cat),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isCatSelected
                          ? palette.primary.withValues(
                              alpha: palette.isDark ? 0.25 : 0.12,
                            )
                          : palette.surfaceMuted,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isCatSelected
                            ? palette.primary.withValues(alpha: 0.8)
                            : Colors.transparent,
                        width: 1,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        cat,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: isCatSelected
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: isCatSelected
                              ? palette.primary
                              : palette.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),

        // Icons grid
        SizedBox(
          height: 180,
          child: GridView.builder(
            key: ValueKey(_selectedCategory),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 6,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: icons.length,
            itemBuilder: (context, index) {
              final iconKey = icons[index];
              final isSelected = iconKey == widget.selectedIconKey;
              final iconName = AppIcons.displayName(iconKey);
              return Semantics(
                button: true,
                selected: isSelected,
                label: '图标 $iconName${isSelected ? '，已选中' : ''}',
                onTap: () => widget.onSelected(iconKey),
                excludeSemantics: true,
                child: Tooltip(
                  message: iconName,
                  child: InkWell(
                    onTap: () => widget.onSelected(iconKey),
                    borderRadius: BorderRadius.circular(12),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? palette.primary
                            : palette.surfaceMuted,
                        borderRadius: BorderRadius.circular(12),
                        border: isSelected
                            ? Border.all(color: palette.primary, width: 1.5)
                            : null,
                        boxShadow: isSelected
                            ? [
                                BoxShadow(
                                  color: palette.primary.withValues(
                                    alpha: 0.35,
                                  ),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: Icon(
                        AppIcons.getIcon(iconKey),
                        size: 22,
                        color: isSelected
                            ? palette.onPrimary
                            : palette.textPrimary,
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
}
