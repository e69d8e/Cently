import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_icons.dart';

class CategoryIconWidget extends StatelessWidget {
  final String iconKey;
  final Color color;
  final double size;
  final double iconSize;

  const CategoryIconWidget({
    super.key,
    required this.iconKey,
    required this.color,
    this.size = 40,
    this.iconSize = 20,
  });

  @override
  Widget build(BuildContext context) {
    // 分类色直接作为图标前景时，内置调色板里的石板灰/琥珀在浅色或深色底上对比度不足，
    // 这里按主题换成对比度达标的同色系取值；底色仍用原始色的淡色。
    final ink = AppColors.categoryInk(
      color,
      isDark: Theme.of(context).brightness == Brightness.dark,
    );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Center(
        child: Icon(AppIcons.getIcon(iconKey), color: ink, size: iconSize),
      ),
    );
  }
}
