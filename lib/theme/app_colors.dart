import 'package:flutter/material.dart';

class AppColors {
  // Brand & Core
  static const Color primary = Color(0xFF1E293B); // Slate dark ink
  static const Color primaryLight = Color(0xFF334155);

  /// 深色模式下的主按钮/主色：浅色底 + 深色文字，保证在深色 surface 上可见。
  static const Color primaryOnDark = Color(0xFFE2E8F0);

  // Backgrounds
  static const Color backgroundLight = Color(
    0xFFF8FAFC,
  ); // Clean paper off-white
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color surfaceMutedLight = Color(0xFFF1F5F9);
  static const Color borderLight = Color(0xFFE2E8F0);

  static const Color backgroundDark = Color(0xFF0F172A);
  static const Color surfaceDark = Color(0xFF1E293B);
  static const Color surfaceMutedDark = Color(0xFF334155);
  static const Color borderDark = Color(0xFF334155);

  // Financial Accents (Refined & Muted)
  static const Color expense = Color(0xFFE11D48); // Rose / Terracotta (支出)

  /// 作为前景文字/金额时的红色。
  static const Color expenseText = Color(0xFFBE123C);
  static const Color expenseTextDark = Color(0xFFFB7185);
  static const Color expenseBg = Color(0xFFFFF1F2);
  static const Color expenseBgDark = Color(0xFF2E1318);
  static const Color income = Color(0xFF059669); // Emerald / Sage (收入)

  /// 作为前景文字/金额时的绿色（浅色底与深色底各自满足 WCAG AA）。
  static const Color incomeText = Color(0xFF047857);
  static const Color incomeTextDark = Color(0xFF34D399);
  static const Color incomeBg = Color(0xFFECFDF5);
  static const Color incomeBgDark = Color(0xFF082B20);
  static const Color balance = Color(0xFF2563EB); // Royal Blue
  static const Color balanceBg = Color(0xFFEFF6FF);
  static const Color balanceBgDark = Color(0xFF0E223D);
  static const Color balanceTextDark = Color(0xFF60A5FA);

  // Warning / Pending confirmation accents (AA-safe on light/dark surfaces)
  static const Color warning = Color(0xFFD97706); // Amber
  static const Color warningText = Color(0xFFB45309);
  static const Color warningTextDark = Color(0xFFFBBF24);
  static const Color warningBg = Color(0xFFFFFBEB);
  static const Color warningBgDark = Color(0xFF2E2208);

  // Ranking accents (AA-safe on light/dark surfaces)
  static const Color rankGold = Color(0xFFB45309);
  static const Color rankGoldDark = Color(0xFFFBBF24);
  static const Color rankSilver = Color(0xFF64748B);
  static const Color rankSilverDark = Color(0xFFCBD5E1);
  static const Color rankBronze = Color(0xFF9A3412);
  static const Color rankBronzeDark = Color(0xFFFB923C);

  // Search keyword highlight (applied to matched text in result lists)
  static const Color searchHighlight = Color(0xFF2563EB); // Royal Blue
  static const Color searchHighlightDark = Color(
    0xFF7CB0FF,
  ); // Softer blue for dark surfaces

  // Text
  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF475569);
  static const Color textTertiary = Color(0xFF5B6B80);

  static const Color textPrimaryDark = Color(0xFFF8FAFC);
  static const Color textSecondaryDark = Color(0xFF94A3B8);
  static const Color textTertiaryDark = Color(0xFFA8B5C6);

  // Preset Colors for Categories
  static const List<Color> categoryPalette = [
    Color(0xFFE11D48), // Rose
    Color(0xFFEA580C), // Orange
    Color(0xFFD97706), // Amber
    Color(0xFF059669), // Emerald
    Color(0xFF0D9488), // Teal
    Color(0xFF0284C7), // Sky
    Color(0xFF2563EB), // Blue
    Color(0xFF7C3AED), // Violet
    Color(0xFFDB2777), // Pink
    Color(0xFF475569), // Slate
  ];

  /// 浅色模式下分类色作为文字/图标前景时的取值（与 [categoryPalette] 一一对应）。
  /// 原始调色板里橙/琥珀/翠绿/青在白底上不足 4.5:1，只适合做底色或大号数字。
  static const List<Color> categoryPaletteInk = [
    Color(0xFFBE123C), // Rose
    Color(0xFFC2410C), // Orange
    Color(0xFFB45309), // Amber
    Color(0xFF047857), // Emerald
    Color(0xFF0F766E), // Teal
    Color(0xFF0369A1), // Sky
    Color(0xFF1D4ED8), // Blue
    Color(0xFF6D28D9), // Violet
    Color(0xFFBE185D), // Pink
    Color(0xFF475569), // Slate
  ];

  /// 深色模式下分类色作为文字/图标前景时的取值（与 [categoryPalette] 一一对应）。
  static const List<Color> categoryPaletteDark = [
    Color(0xFFFB7185), // Rose
    Color(0xFFFB923C), // Orange
    Color(0xFFFBBF24), // Amber
    Color(0xFF34D399), // Emerald
    Color(0xFF2DD4BF), // Teal
    Color(0xFF38BDF8), // Sky
    Color(0xFF60A5FA), // Blue
    Color(0xFFA78BFA), // Violet
    Color(0xFFF472B6), // Pink
    Color(0xFF94A3B8), // Slate
  ];

  /// 分类色作为前景（图标/文字）时按主题取色：内置调色板会映射到对比度达标的同名色，
  /// 用户自定义的颜色在浅色下原样返回，深色下若过暗则退回到深色模式的次级文字色。
  static Color categoryInk(Color color, {required bool isDark}) {
    final index = categoryPalette.indexOf(color);
    if (index >= 0) {
      return isDark ? categoryPaletteDark[index] : categoryPaletteInk[index];
    }
    if (!isDark) return color;
    return color.computeLuminance() < 0.18 ? textSecondaryDark : color;
  }

  /// 浅色文字/图标用的强调色（浅色底上满足 WCAG AA）。
  static const Color balanceText = Color(0xFF1D4ED8);

  /// 深色模式下作为前景文字/图标使用的强调色（深色底上满足 WCAG AA）。
  static const Color expenseDark = Color(0xFFFB7185);
  static const Color incomeDark = Color(0xFF34D399);
  static const Color balanceDark = Color(0xFF60A5FA);
  static const Color warningDark = Color(0xFFFBBF24);

  /// 深色模式下 [primaryLight] 的对应色：同为“比主文字弱一级的墨色”。
  static const Color primaryLightDark = Color(0xFFCBD5E1);

  /// 按当前主题取色：`final palette = AppColors.of(context);`
  static AppPalette of(BuildContext context) {
    return AppPalette(Theme.of(context).brightness == Brightness.dark);
  }
}

/// 按主题解析后的语义色。
///
/// 页面不再写 `isDark ? AppColors.xDark : AppColors.x`，而是：
/// - 文字、图标等前景用 `palette.expense` / `palette.income` / `palette.textSecondary` …；
/// - 实心按钮、选中态等填充用 `palette.expenseFill` 作底色、`palette.onExpenseFill` 作其上的文字色。
///
/// 所有取值在对应主题的 surface / background / muted 三种底色上均满足 WCAG AA（≥4.5:1）。
class AppPalette {
  const AppPalette(this.isDark);

  final bool isDark;

  Color get primary => isDark ? AppColors.primaryOnDark : AppColors.primary;
  Color get primaryLight =>
      isDark ? AppColors.primaryLightDark : AppColors.primaryLight;
  Color get onPrimary => isDark ? AppColors.backgroundDark : Colors.white;
  Color get textPrimary =>
      isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
  Color get textSecondary =>
      isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
  Color get textTertiary =>
      isDark ? AppColors.textTertiaryDark : AppColors.textTertiary;
  Color get border => isDark ? AppColors.borderDark : AppColors.borderLight;
  Color get surface => isDark ? AppColors.surfaceDark : AppColors.surfaceLight;
  Color get surfaceMuted =>
      isDark ? AppColors.surfaceMutedDark : AppColors.surfaceMutedLight;
  Color get background =>
      isDark ? AppColors.backgroundDark : AppColors.backgroundLight;

  /// 作为前景文字/图标使用的支出色。
  Color get expense => isDark ? AppColors.expenseDark : AppColors.expenseText;

  /// 作为前景文字/图标使用的收入色。
  Color get income => isDark ? AppColors.incomeDark : AppColors.incomeText;

  /// 作为前景文字/图标使用的结余色。
  Color get balance => isDark ? AppColors.balanceDark : AppColors.balanceText;

  /// 作为前景文字/图标使用的提醒色。
  Color get warning => isDark ? AppColors.warningDark : AppColors.warningText;

  /// 实心支出按钮/选中态的底色。
  Color get expenseFill => expense;

  /// [expenseFill] 之上的文字/图标色。
  Color get onExpenseFill => isDark ? AppColors.backgroundDark : Colors.white;

  /// 实心收入按钮/选中态的底色。
  Color get incomeFill => income;

  /// [incomeFill] 之上的文字/图标色。
  Color get onIncomeFill => isDark ? AppColors.backgroundDark : Colors.white;

  /// 实心结余按钮/选中态的底色。
  Color get balanceFill => balance;

  /// [balanceFill] 之上的文字/图标色。
  Color get onBalanceFill => isDark ? AppColors.backgroundDark : Colors.white;

  /// 实心提醒按钮/选中态的底色。
  Color get warningFill => warning;

  /// [warningFill] 之上的文字/图标色。
  Color get onWarningFill => isDark ? AppColors.backgroundDark : Colors.white;

  /// 分类色作为前景时的主题适配，见 [AppColors.categoryInk]。
  Color categoryInk(Color color) =>
      AppColors.categoryInk(color, isDark: isDark);
}
