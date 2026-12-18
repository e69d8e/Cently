import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// 分类调色板：每个色块是 44×44 的触控目标，带读屏标签与选中状态。
class ColorPickerWidget extends StatelessWidget {
  final int selectedColorValue;
  final ValueChanged<int> onSelected;

  const ColorPickerWidget({
    super.key,
    required this.selectedColorValue,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: AppColors.categoryPalette.asMap().entries.map((entry) {
        final index = entry.key;
        final color = entry.value;
        final isSelected = color.toARGB32() == selectedColorValue;
        return Semantics(
          button: true,
          selected: isSelected,
          label: '颜色 ${index + 1}${isSelected ? '，已选中' : ''}',
          onTap: () => onSelected(color.toARGB32()),
          excludeSemantics: true,
          child: InkResponse(
            onTap: () => onSelected(color.toARGB32()),
            radius: 26,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: isSelected
                        ? Border.all(color: palette.primary, width: 3)
                        : null,
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: color.withValues(alpha: 0.4),
                              blurRadius: 8,
                              spreadRadius: 2,
                            ),
                          ]
                        : null,
                  ),
                  child: isSelected
                      ? Icon(
                          Icons.check,
                          size: 20,
                          color: AppColors.categoryInk(
                            color,
                            isDark: palette.isDark,
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}
