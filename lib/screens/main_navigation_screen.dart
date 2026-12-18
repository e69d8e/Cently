import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../providers/settings_provider.dart';
import '../services/update_service.dart';
import '../theme/app_colors.dart';
import '../widgets/update_available_dialog.dart';
import 'category_manage/category_manage_screen.dart';
import 'home/home_screen.dart';
import 'record/add_record_screen.dart';
import 'settings/settings_screen.dart';
import 'stats/stats_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  /// Allows child widgets to programmatically navigate to a tab
  static void switchToTab(BuildContext context, int index) {
    final state = context.findAncestorStateOfType<_MainNavigationScreenState>();
    if (state != null) {
      state._onTabSelected(index);
    }
  }

  /// Returns the re-select signal notifier of a tab. Incrementing it means the
  /// user tapped the already-active tab again (e.g. scroll current list to top).
  /// Returns null when the screen is displayed outside [MainNavigationScreen].
  static ValueNotifier<int>? tabReselectSignal(
    BuildContext context,
    int index,
  ) {
    final state = context.findAncestorStateOfType<_MainNavigationScreenState>();
    if (state == null ||
        index < 0 ||
        index >= state._tabReselectSignals.length) {
      return null;
    }
    return state._tabReselectSignals[index];
  }

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _currentIndex = 0;
  Timer? _autoCheckTimer;
  DateTime? _lastBackPressAt;

  /// 两次返回键之间的最长间隔，超过则重新计数。
  static const Duration _exitConfirmWindow = Duration(seconds: 2);

  /// Per-tab counters bumped when the user taps the already-active tab.
  final List<ValueNotifier<int>> _tabReselectSignals = List.generate(
    4,
    (_) => ValueNotifier(0),
  );

  final List<Widget> _screens = const [
    HomeScreen(),
    StatsScreen(),
    CategoryManageScreen(),
    SettingsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    // 启动稍作停留后再做自动检查更新，避免与首屏数据加载争抢
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _autoCheckTimer = Timer(const Duration(seconds: 2), () {
        _autoCheckUpdateIfNeeded();
      });
    });
  }

  @override
  void dispose() {
    _autoCheckTimer?.cancel();
    for (final signal in _tabReselectSignals) {
      signal.dispose();
    }
    super.dispose();
  }

  /// 开启了自动检查更新且今天尚未检查过时，静默请求 GitHub 最新 Release；
  /// 有新版本弹窗提示，任何失败仅 debugPrint，不阻塞、不打扰。
  Future<void> _autoCheckUpdateIfNeeded() async {
    if (!mounted) return;
    final settings = context.read<SettingsProvider>();
    if (!settings.shouldAutoCheckToday) return;
    try {
      final info = await UpdateService().checkForUpdate();
      await settings.markUpdateChecked();
      if (info != null && mounted) {
        showUpdateAvailableDialog(context, info);
      }
    } catch (e) {
      debugPrint('Auto update check failed: $e');
    }
  }

  void _onTabSelected(int index) {
    if (_currentIndex == index) {
      // Re-tapping the active tab: notify listeners (e.g. scroll to top)
      _tabReselectSignals[index].value++;
      return;
    }
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      _currentIndex = index;
    });
  }

  /// 根路由上按返回键不直接退出：第一次只提示“再按一次退出”，2 秒内再按一次才退出。
  Future<void> _handleBackAtRoot() async {
    final now = DateTime.now();
    final last = _lastBackPressAt;
    final isConfirming =
        last != null && now.difference(last) < _exitConfirmWindow;
    if (!isConfirming) {
      _lastBackPressAt = now;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('再按一次退出'), duration: _exitConfirmWindow),
        );
      return;
    }
    _lastBackPressAt = null;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    // iOS 的人机界面指南不允许应用自行退出（SystemNavigator.pop 在 iOS 上会被忽略），
    // Web 与桌面端的返回操作由系统/浏览器处理，这里只处理 Android 的物理返回键。
    if (!kIsWeb && Platform.isAndroid) {
      await SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isWide = MediaQuery.sizeOf(context).width >= 1000;
    if (isWide) {
      return _buildWideLayout(context, isDark);
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleBackAtRoot();
      },
      child: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: IndexedStack(index: _currentIndex, children: _screens),
          ),
        ),
        floatingActionButton: _currentIndex == 2
            ? null
            : FloatingActionButton(
                heroTag: 'main_add_record_fab',
                tooltip: '记一笔',
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  AddRecordScreen.show(context);
                },
                backgroundColor: isDark
                    ? AppColors.primaryOnDark
                    : AppColors.primary,
                foregroundColor: isDark
                    ? AppColors.backgroundDark
                    : Colors.white,
                elevation: isDark ? 4 : 3,
                shape: CircleBorder(
                  side: BorderSide(
                    color: isDark ? Colors.white70 : Colors.white24,
                    width: 1.5,
                  ),
                ),
                child: const Icon(Icons.add_rounded, size: 30),
              ),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
        bottomNavigationBar: BottomAppBar(
          shape: _currentIndex == 2 ? null : const CircularNotchedRectangle(),
          notchMargin: 8,
          color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
          elevation: 0,
          clipBehavior: Clip.antiAlias,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: SizedBox(
                height: 60,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _buildNavItem(
                      0,
                      Icons.receipt_long_outlined,
                      Icons.receipt_long_rounded,
                      '明细',
                      isDark,
                    ),
                    _buildNavItem(
                      1,
                      Icons.pie_chart_outline_rounded,
                      Icons.pie_chart_rounded,
                      '统计',
                      isDark,
                    ),
                    if (_currentIndex != 2)
                      const SizedBox(
                        width: 48,
                      ), // Space for centered notched FAB
                    _buildNavItem(
                      2,
                      Icons.category_outlined,
                      Icons.category_rounded,
                      '分类',
                      isDark,
                    ),
                    _buildNavItem(
                      3,
                      Icons.settings_outlined,
                      Icons.settings_rounded,
                      '设置',
                      isDark,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWideLayout(BuildContext context, bool isDark) {
    final selectedColor = isDark
        ? AppColors.textPrimaryDark
        : AppColors.primary;
    final unselectedColor = isDark
        ? AppColors.textTertiaryDark
        : AppColors.of(context).textTertiary;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleBackAtRoot();
      },
      child: Scaffold(
        body: Row(
          children: [
            SafeArea(
              right: false,
              child: NavigationRail(
                selectedIndex: _currentIndex,
                onDestinationSelected: _onTabSelected,
                labelType: NavigationRailLabelType.all,
                groupAlignment: -0.55,
                backgroundColor: isDark
                    ? AppColors.surfaceDark
                    : AppColors.surfaceLight,
                indicatorColor: isDark
                    ? AppColors.surfaceMutedDark
                    : AppColors.surfaceMutedLight,
                selectedIconTheme: IconThemeData(color: selectedColor),
                unselectedIconTheme: IconThemeData(color: unselectedColor),
                selectedLabelTextStyle: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selectedColor,
                ),
                unselectedLabelTextStyle: TextStyle(
                  fontSize: 12,
                  color: unselectedColor,
                ),
                leading: _currentIndex == 2
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(top: 12, bottom: 8),
                        child: FloatingActionButton(
                          heroTag: 'main_add_record_fab_rail',
                          tooltip: '记一笔',
                          onPressed: () {
                            HapticFeedback.mediumImpact();
                            AddRecordScreen.show(context);
                          },
                          backgroundColor: isDark
                              ? AppColors.primaryOnDark
                              : AppColors.primary,
                          foregroundColor: isDark
                              ? AppColors.backgroundDark
                              : Colors.white,
                          elevation: isDark ? 4 : 3,
                          child: const Icon(Icons.add_rounded, size: 26),
                        ),
                      ),
                destinations: const [
                  NavigationRailDestination(
                    icon: Icon(Icons.receipt_long_outlined),
                    selectedIcon: Icon(Icons.receipt_long_rounded),
                    label: Text('明细'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.pie_chart_outline_rounded),
                    selectedIcon: Icon(Icons.pie_chart_rounded),
                    label: Text('统计'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.category_outlined),
                    selectedIcon: Icon(Icons.category_rounded),
                    label: Text('分类'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings_rounded),
                    label: Text('设置'),
                  ),
                ],
              ),
            ),
            VerticalDivider(
              width: 1,
              thickness: 1,
              color: isDark ? AppColors.borderDark : AppColors.borderLight,
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: IndexedStack(index: _currentIndex, children: _screens),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNavItem(
    int index,
    IconData unselectedIcon,
    IconData selectedIcon,
    String label,
    bool isDark,
  ) {
    final isSelected = _currentIndex == index;
    final color = isSelected
        ? (isDark ? AppColors.textPrimaryDark : AppColors.primary)
        : (isDark
              ? AppColors.textTertiaryDark
              : AppColors.of(context).textTertiary);

    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      onTap: () => _onTabSelected(index),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _onTabSelected(index),
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                scale: isSelected ? 1.08 : 1.0,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutBack,
                child: Icon(
                  isSelected ? selectedIcon : unselectedIcon,
                  color: color,
                  size: 22,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
