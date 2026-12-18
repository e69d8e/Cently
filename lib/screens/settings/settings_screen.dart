import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/category_provider.dart';
import '../../providers/category_rule_provider.dart';
import '../../providers/recurring_rule_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../services/update_service.dart';
import '../../theme/app_colors.dart';
import '../../widgets/update_available_dialog.dart';
import '../category_manage/category_manage_screen.dart';
import 'bill_import_screen.dart';
import 'category_rules_screen.dart';
import 'data_backup_screen.dart';
import 'recurring_rules_screen.dart';
import 'recycle_bin_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  void _confirmClearData(BuildContext context, TransactionProvider txProvider) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空所有记账记录？'),
        content: const Text(
          '此操作将永久清空本地全部账单流水，包括回收站中尚未恢复的记录（回收站会一并清空），清空后无法找回。分类、预设名称与规则不会被删除。',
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
                await txProvider.clearAll();
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('已清空所有记账记录')));
                }
              } catch (e) {
                debugPrint('清空记账记录失败: $e');
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('清空失败，请重试')));
                }
              }
            },
            child: const Text('确认清空'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final catProvider = Provider.of<CategoryProvider>(context);
    final ruleProvider = Provider.of<CategoryRuleProvider>(context);
    final recurringProvider = Provider.of<RecurringRuleProvider>(context);
    final txProvider = Provider.of<TransactionProvider>(context);
    final settingsProvider = Provider.of<SettingsProvider>(context);

    return Scaffold(
      appBar: AppBar(title: const Text('设置与管理')),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          // App Logo / Philosophy Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
            decoration: BoxDecoration(
              color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isDark ? AppColors.borderDark : AppColors.borderLight,
                width: 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.primaryOnDark : AppColors.primary,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Center(
                    child: Text(
                      '厘',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: isDark ? AppColors.backgroundDark : Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Cently · 分厘',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '无后端 · 纯本地 · 极简记账',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? AppColors.textSecondaryDark
                              : AppColors.of(context).textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.income.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '离线安全',
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark
                          ? AppColors.incomeTextDark
                          : AppColors.incomeText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Core Management Section
          _buildSectionHeader('管理配置', isDark),
          _buildCard(
            isDark,
            children: [
              ListTile(
                leading: const Icon(Icons.category_outlined),
                title: const Text('类型与名称管理'),
                subtitle: Text(
                  '共 ${catProvider.categories.length} 个分类，管理分类与专属预设名称',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const CategoryManageScreen(),
                    ),
                  );
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.auto_fix_high_outlined),
                title: const Text('自动分类规则'),
                subtitle: Text(
                  '共 ${ruleProvider.enabledRulesCount} 条启用规则，账单导入时自动归类',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => CategoryRulesScreen.show(context),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.autorenew_rounded),
                title: const Text('自动续费'),
                subtitle: Text(
                  recurringProvider.rules.isEmpty
                      ? '设置每月或每年固定日期自动记账的续费'
                      : '共 ${recurringProvider.rules.length} 个自动续费，'
                            '${recurringProvider.enabledRulesCount} 个启用，到期自动记账',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => RecurringRulesScreen.show(context),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // Appearance Section
          _buildSectionHeader('外观', isDark),
          _buildCard(
            isDark,
            children: [
              _buildThemeModeTile(
                context,
                title: '跟随系统',
                subtitle: '自动适配系统的深浅色模式',
                icon: Icons.brightness_auto_outlined,
                mode: ThemeMode.system,
                current: settingsProvider.themeMode,
                isDark: isDark,
              ),
              const Divider(),
              _buildThemeModeTile(
                context,
                title: '浅色模式',
                subtitle: '始终使用浅色主题',
                icon: Icons.light_mode_outlined,
                mode: ThemeMode.light,
                current: settingsProvider.themeMode,
                isDark: isDark,
              ),
              const Divider(),
              _buildThemeModeTile(
                context,
                title: '深色模式',
                subtitle: '始终使用深色主题',
                icon: Icons.dark_mode_outlined,
                mode: ThemeMode.dark,
                current: settingsProvider.themeMode,
                isDark: isDark,
              ),
            ],
          ),

          const SizedBox(height: 20),

          // Data Management Section
          _buildSectionHeader('数据管理与备份', isDark),
          _buildCard(
            isDark,
            children: [
              ListTile(
                leading: const Icon(Icons.auto_delete_outlined),
                title: const Text('账单回收站'),
                subtitle: Text(
                  txProvider.deletedCount > 0
                      ? '共 ${txProvider.deletedCount} 笔已删除账单 · 30天内可找回'
                      : '30天内已删除记录可找回',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (txProvider.deletedCount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: AppColors.income.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${txProvider.deletedCount}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.of(context).income,
                          ),
                        ),
                      ),
                    const Icon(Icons.chevron_right_rounded),
                  ],
                ),
                onTap: () => RecycleBinScreen.show(context),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.receipt_long_outlined),
                title: const Text('微信 / 支付宝账单导入'),
                subtitle: const Text('一键导入 CSV 账单，自动去重与规则分类'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => BillImportScreen.show(context),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.cloud_upload_outlined),
                title: const Text('数据导出与备份'),
                subtitle: const Text('导出完整 JSON 备份或 Excel CSV 明细'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => DataBackupScreen.show(context, initialTabIndex: 0),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.cloud_download_outlined),
                title: const Text('数据导入与恢复'),
                subtitle: const Text('支持合并导入或覆盖还原数据'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => DataBackupScreen.show(context, initialTabIndex: 1),
              ),
              const Divider(),
              ListTile(
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: AppColors.of(context).expense,
                ),
                title: Text(
                  '清空所有记账记录',
                  style: TextStyle(color: AppColors.of(context).expense),
                ),
                subtitle: const Text('重置账单流水，保留分类与预设配置'),
                onTap: () => _confirmClearData(context, txProvider),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // About Section
          _buildSectionHeader('关于应用', isDark),
          const _AboutSectionCard(),

          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _buildThemeModeTile(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required ThemeMode mode,
    required ThemeMode current,
    required bool isDark,
  }) {
    final isSelected = current == mode;
    return Semantics(
      container: true,
      selected: isSelected,
      child: ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: isSelected
            ? Icon(
                Icons.check_circle_rounded,
                size: 20,
                color: isDark ? AppColors.textPrimaryDark : AppColors.primary,
              )
            : null,
        onTap: () {
          Provider.of<SettingsProvider>(
            context,
            listen: false,
          ).setThemeMode(mode);
        },
      ),
    );
  }

  Widget _buildSectionHeader(String title, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: isDark ? AppColors.textSecondaryDark : AppColors.textSecondary,
        ),
      ),
    );
  }

  Widget _buildCard(bool isDark, {required List<Widget> children}) {
    return Card(child: Column(children: children));
  }
}

/// 「关于应用」分组卡片：应用信息、自动检查更新开关与手动检查入口。
///
/// 持有手动检查中的加载状态与当前版本号（PackageInfo 异步读取，
/// 失败时显示占位符，不阻塞页面）。
class _AboutSectionCard extends StatefulWidget {
  const _AboutSectionCard();

  @override
  State<_AboutSectionCard> createState() => _AboutSectionCardState();
}

class _AboutSectionCardState extends State<_AboutSectionCard> {
  String? _appVersion;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    UpdateService.loadAppVersion().then((version) {
      if (mounted) setState(() => _appVersion = version);
    });
  }

  Future<void> _showAboutDialog() async {
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.spa_rounded, color: AppColors.primary),
            SizedBox(width: 8),
            Text('关于 分厘'),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '「分厘」取意自“差之毫厘，失之千里”与“积少成多”。\n\n'
              '分厘 是一款专注于极简、纯粹与高效的无后端本地记账应用。\n\n'
              '• 100% 本地安全：数据纯本地离线保存，零云端上传，零隐私泄露。\n'
              '• 预设与自由并存：内置丰富的日常分类与项目预设，支持一键点选与自由输入。\n'
              '• 极速计算键盘：让每一笔记录都轻快自然。',
              style: TextStyle(fontSize: 13, height: 1.6),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('好的'),
          ),
        ],
      ),
    );
  }

  /// 手动检查更新：不受开关与每日节流限制，结果即时反馈。
  Future<void> _checkForUpdate() async {
    if (_checking) return;
    setState(() => _checking = true);
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    try {
      final info = await UpdateService().checkForUpdate();
      if (!mounted) return;
      await settings.markUpdateChecked();
      if (!mounted) return;
      if (info != null) {
        await showUpdateAvailableDialog(
          context,
          info,
          currentVersion: _appVersion,
        );
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('当前已是最新版本')));
      }
    } catch (e) {
      debugPrint('Manual update check failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('检查更新失败，请检查网络连接')));
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<SettingsProvider>(context);
    final versionLabel = _appVersion ?? '…';

    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.info_outline_rounded),
            title: const Text('关于 分厘'),
            subtitle: Text('版本 $versionLabel · 本地安全存储'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _showAboutDialog,
          ),
          const Divider(),
          SwitchListTile(
            secondary: const Icon(Icons.autorenew_outlined),
            title: const Text('自动检查更新'),
            subtitle: const Text('启动时联网检查新版本，仅连接 GitHub，不上传任何数据'),
            value: settings.autoCheckUpdate,
            onChanged: (value) => settings.setAutoCheckUpdate(value),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.system_update_outlined),
            title: const Text('检查更新'),
            subtitle: const Text('手动检查 GitHub 最新发布版本'),
            trailing: _checking
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chevron_right_rounded),
            onTap: _checkForUpdate,
          ),
        ],
      ),
    );
  }
}
