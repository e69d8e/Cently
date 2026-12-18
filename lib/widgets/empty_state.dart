import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

class EmptyState extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData icon;
  final Widget? action;

  const EmptyState({
    super.key,
    required this.title,
    this.subtitle,
    this.icon = Icons.edit_note_rounded,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final palette = AppColors.of(context);

    // 可用高度不足（横屏手机、桌面端矮窗口、大字号）时允许滚动，
    // 不再把 Column 撑爆；高度充足时内容仍垂直居中。
    return LayoutBuilder(
      builder: (context, constraints) {
        const padding = EdgeInsets.symmetric(horizontal: 32, vertical: 24);
        final minHeight = constraints.hasBoundedHeight
            ? constraints.maxHeight - padding.vertical
            : 0.0;
        return SingleChildScrollView(
          padding: padding,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: palette.surfaceMuted,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 36, color: palette.textTertiary),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: palette.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    subtitle!,
                    style: textTheme.bodyMedium?.copyWith(
                      color: palette.textSecondary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                if (action != null) ...[const SizedBox(height: 20), action!],
              ],
            ),
          ),
        );
      },
    );
  }
}
