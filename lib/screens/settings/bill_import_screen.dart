import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/bill_import_item.dart';
import '../../models/category.dart';
import '../../models/category_rule.dart';
import '../../providers/category_provider.dart';
import '../../providers/category_rule_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../services/bill_csv_parser.dart';
import '../../services/category_rule_engine.dart';
import '../../theme/app_colors.dart';
import '../../utils/currency_format.dart';
import '../../utils/date_format_helper.dart';
import '../../widgets/category_icon_widget.dart';
import '../../widgets/empty_state.dart';
import '../main_navigation_screen.dart';
import 'category_rules_screen.dart';

enum _ImportPreviewFilter { all, selected, fallback, expense, income, warning }

/// 微信 / 支付宝账单 CSV 一键导入页面。
///
/// 支持文件选择（自动兼容 UTF-8 / UTF-16 / GBK）与剪贴板粘贴，
/// 自动去重、应用自动分类规则、按状态筛选、单笔核对修改并一键创建规则联动同类账单。
class BillImportScreen extends StatefulWidget {
  /// 可选预置 CSV 文本（用于快捷入口或自动化测试）
  final String? initialCsvContent;
  final String? initialFileName;

  const BillImportScreen({
    super.key,
    this.initialCsvContent,
    this.initialFileName,
  });

  static Future<void> show(BuildContext context) {
    return Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const BillImportScreen()),
    );
  }

  @override
  State<BillImportScreen> createState() => _BillImportScreenState();
}

class _BillImportScreenState extends State<BillImportScreen> {
  String? _fileName;
  BillParseResult? _parseResult;
  List<BillImportCandidate> _candidates = [];
  _ImportPreviewFilter _filter = _ImportPreviewFilter.all;
  bool _isParsing = false;
  bool _isImporting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialCsvContent != null &&
        widget.initialCsvContent!.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _processParsedResult(
          BillCsvParser.parseContent(widget.initialCsvContent!),
          fileName: widget.initialFileName ?? '已载入账单.csv',
        );
      });
    }
  }

  Future<void> _pickCsvFile() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['csv', 'txt'],
      );
      if (file == null) return;

      setState(() {
        _isParsing = true;
        _errorMessage = null;
      });

      final Uint8List bytes = await file.readAsBytes();
      final result = BillCsvParser.parseBytes(bytes);
      await _processParsedResult(result, fileName: file.name);
    } catch (e) {
      debugPrint('Error picking CSV file: $e');
      if (mounted) {
        setState(() {
          _isParsing = false;
          _errorMessage = '读取文件失败：$e';
        });
      }
    }
  }

  Future<void> _pasteFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text;
      if (text == null || text.trim().isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('剪贴板中没有文本内容')));
        }
        return;
      }

      setState(() {
        _isParsing = true;
        _errorMessage = null;
      });

      final result = BillCsvParser.parseContent(text, detectedEncoding: '剪贴板');
      await _processParsedResult(result, fileName: '剪贴板账单数据');
    } catch (e) {
      debugPrint('Error reading clipboard CSV: $e');
      if (mounted) {
        setState(() {
          _isParsing = false;
          _errorMessage = '读取剪贴板失败：$e';
        });
      }
    }
  }

  Future<void> _processParsedResult(
    BillParseResult result, {
    required String fileName,
  }) async {
    if (!result.isSuccess) {
      if (mounted) {
        setState(() {
          _isParsing = false;
          _parseResult = null;
          _candidates = [];
          _fileName = null;
          _errorMessage = result.errorMessage ?? '账单解析失败';
        });
      }
      return;
    }

    final txProvider = context.read<TransactionProvider>();
    final catProvider = context.read<CategoryProvider>();
    final ruleProvider = context.read<CategoryRuleProvider>();

    if (catProvider.categories.isEmpty) {
      await catProvider.loadData();
    }
    if (ruleProvider.rules.isEmpty) {
      await ruleProvider.loadRules();
    }

    final dedupeContext = await txProvider.loadImportDedupeContext(result.rows);
    final candidates = CategoryRuleEngine.buildCandidates(
      rows: result.rows,
      rules: ruleProvider.rules,
      categories: catProvider.categories,
      presetItemsMap: catProvider.presetItemsMap,
      dedupeContext: dedupeContext,
    );

    if (!mounted) return;
    setState(() {
      _isParsing = false;
      _fileName = fileName;
      _parseResult = result;
      _candidates = candidates;
      _filter = _ImportPreviewFilter.all;
      _errorMessage = null;
    });
  }

  void _reapplyRules({String? feedbackPrefix}) {
    if (_candidates.isEmpty) return;
    final catProvider = context.read<CategoryProvider>();
    final ruleProvider = context.read<CategoryRuleProvider>();

    final res = CategoryRuleEngine.reapplyRules(
      currentCandidates: _candidates,
      rules: ruleProvider.rules,
      categories: catProvider.categories,
      presetItemsMap: catProvider.presetItemsMap,
    );

    setState(() {
      _candidates = res.candidates;
    });

    if (feedbackPrefix != null && mounted) {
      final msg = res.updatedCount > 0
          ? '$feedbackPrefix，已同步更新 ${res.updatedCount} 笔同类账单'
          : feedbackPrefix;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(milliseconds: 2000),
        ),
      );
    }
  }

  Future<void> _openRulesScreen() async {
    await CategoryRulesScreen.show(context);
    if (!mounted) return;
    if (_candidates.isNotEmpty) {
      _reapplyRules(feedbackPrefix: '已按最新规则重新分类');
    }
  }

  void _toggleSelectItem(int originalIndex, bool? selected) {
    if (selected == null) return;
    setState(() {
      _candidates[originalIndex] = _candidates[originalIndex].copyWith(
        selected: selected,
      );
    });
  }

  void _toggleSelectAllVisible(List<int> visibleIndices) {
    if (visibleIndices.isEmpty) return;
    final anySelected = visibleIndices.any((i) => _candidates[i].selected);
    setState(() {
      if (anySelected) {
        for (final idx in visibleIndices) {
          _candidates[idx] = _candidates[idx].copyWith(selected: false);
        }
      } else {
        // 优先仅全选正常待导入项；如果当前筛选的就是“重复/异常”，则允许全选可见项
        final includeWarnings = _filter == _ImportPreviewFilter.warning;
        for (final idx in visibleIndices) {
          final item = _candidates[idx];
          if (includeWarnings || item.status == ImportItemStatus.ready) {
            _candidates[idx] = item.copyWith(selected: true);
          }
        }
      }
    });
  }

  Future<void> _openEditCandidateSheet(int index) async {
    final candidate = _candidates[index];
    final result = await showModalBottomSheet<_EditCandidateOutcome>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _EditImportCandidateSheet(candidate: candidate),
    );
    if (result == null || !mounted) return;

    setState(() {
      _candidates[index] = result.updatedCandidate;
    });

    if (result.createdRule != null) {
      _reapplyRules(feedbackPrefix: '已新增自动分类规则');
    }
  }

  Future<void> _executeImport() async {
    if (_isImporting) return;
    final selectedCount = _candidates.where((c) => c.selected).length;
    if (selectedCount == 0) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请至少勾选一笔要导入的账单')));
      return;
    }

    setState(() => _isImporting = true);
    try {
      final txProvider = context.read<TransactionProvider>();
      final result = await txProvider.importBillCandidates(_candidates);
      if (!mounted) return;
      setState(() => _isImporting = false);

      final skippedTotal =
          (_candidates.length - result.importedCount) +
          (_parseResult?.skippedRows.length ?? 0);

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              Icon(
                Icons.check_circle_rounded,
                color: AppColors.of(context).income,
              ),
              SizedBox(width: 8),
              Text('账单导入完成'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('• 成功导入：${result.importedCount} 笔'),
              if (result.totalExpense > 0)
                Text('• 导入支出：${CurrencyFormat.format(result.totalExpense)}'),
              if (result.totalIncome > 0)
                Text('• 导入收入：${CurrencyFormat.format(result.totalIncome)}'),
              if (skippedTotal > 0) Text('• 未导入/跳过：$skippedTotal 笔'),
              if (result.latestRecordDate != null) ...[
                const SizedBox(height: 8),
                Text(
                  '已自动定位至 ${DateFormatHelper.formatMonth(result.latestRecordDate!)} 账期。',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                setState(() {
                  _parseResult = null;
                  _candidates = [];
                  _fileName = null;
                });
              },
              child: const Text('继续导入'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.pop(context);
                MainNavigationScreen.switchToTab(context, 0);
              },
              child: const Text('查看账单明细'),
            ),
          ],
        ),
      );
    } catch (e) {
      debugPrint('Error importing CSV bills: $e');
      if (mounted) {
        setState(() => _isImporting = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('导入账单失败：$e')));
      }
    }
  }

  void _showSkippedRowsDialog(List<SkippedBillRow> skippedRows) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('已自动跳过 ${skippedRows.length} 条记录'),
        content: SizedBox(
          width: double.maxFinite,
          height: 300,
          child: ListView.separated(
            itemCount: skippedRows.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, idx) {
              final item = skippedRows[idx];
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  item.summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
                subtitle: Text(
                  '第 ${item.lineNumber} 行 · ${item.reason}',
                  style: const TextStyle(fontSize: 11),
                ),
              );
            },
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  List<int> _computeVisibleIndices() {
    final indices = <int>[];
    for (int i = 0; i < _candidates.length; i++) {
      final item = _candidates[i];
      switch (_filter) {
        case _ImportPreviewFilter.all:
          indices.add(i);
        case _ImportPreviewFilter.selected:
          if (item.selected) indices.add(i);
        case _ImportPreviewFilter.fallback:
          if (item.isFallbackCategory) indices.add(i);
        case _ImportPreviewFilter.expense:
          if (item.row.type == CategoryType.expense) indices.add(i);
        case _ImportPreviewFilter.income:
          if (item.row.type == CategoryType.income) indices.add(i);
        case _ImportPreviewFilter.warning:
          if (item.status.isWarning) indices.add(i);
      }
    }
    return indices;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasLoadedBill = _parseResult != null && _parseResult!.isSuccess;

    // 已解析出预览但尚未导入时，返回键先确认，避免误触丢失整份预览。
    return PopScope(
      canPop: !hasLoadedBill && !_isImporting,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _isImporting) return;
        final discard = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('放弃本次导入？'),
            content: const Text('已解析的账单预览不会保存，下次需要重新选择文件。'),
            actions: [
              TextButton(
                autofocus: true,
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('继续导入'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.of(ctx).expenseFill,
                  foregroundColor: AppColors.of(ctx).onExpenseFill,
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('放弃'),
              ),
            ],
          ),
        );
        if (discard == true && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('微信 / 支付宝账单导入'),
          actions: [
            IconButton(
              tooltip: '自动分类规则',
              icon: const Icon(Icons.auto_fix_high_rounded),
              onPressed: _openRulesScreen,
            ),
            if (hasLoadedBill)
              IconButton(
                tooltip: '重新选择文件',
                icon: const Icon(Icons.folder_open_rounded),
                onPressed: _isImporting ? null : _pickCsvFile,
              ),
          ],
        ),
        body: _isParsing
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 12),
                    Text('正在解析账单并匹配分类规则...'),
                  ],
                ),
              )
            : (hasLoadedBill
                  ? _buildPreviewBody(context, isDark)
                  : _buildPickerBody(context, isDark)),
        bottomNavigationBar: hasLoadedBill && _candidates.isNotEmpty
            ? _buildBottomImportBar(context, isDark)
            : null,
      ),
    );
  }

  // ===================== 选文件 / 引导态 =====================

  Widget _buildPickerBody(BuildContext context, bool isDark) {
    final theme = Theme.of(context);
    final ruleProvider = context.watch<CategoryRuleProvider>();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // 顶部说明卡片
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.receipt_long_rounded,
                        color: theme.colorScheme.primary,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '一键导入 CSV 账单',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '纯本地解析 · 自动识别编码、去重与智能分类',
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
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _buildPlatformPill(
                      label: '微信支付 CSV',
                      icon: Icons.chat_bubble_outline_rounded,
                      bgColor: isDark
                          ? AppColors.incomeBgDark
                          : AppColors.incomeBg,
                      fgColor: isDark
                          ? AppColors.incomeTextDark
                          : AppColors.incomeText,
                    ),
                    _buildPlatformPill(
                      label: '支付宝新版 / 旧版 CSV',
                      icon: Icons.account_balance_wallet_outlined,
                      bgColor: isDark
                          ? AppColors.balanceBgDark
                          : AppColors.balanceBg,
                      fgColor: isDark
                          ? AppColors.balanceTextDark
                          : AppColors.of(context).balance,
                    ),
                    _buildPlatformPill(
                      label: '自动兼容 GBK / UTF-8',
                      icon: Icons.verified_user_outlined,
                      bgColor: isDark
                          ? AppColors.surfaceMutedDark
                          : AppColors.surfaceMutedLight,
                      fgColor: isDark
                          ? AppColors.textSecondaryDark
                          : AppColors.of(context).textSecondary,
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.colorScheme.primary,
                      foregroundColor: theme.colorScheme.onPrimary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _pickCsvFile,
                    icon: const Icon(Icons.file_open_rounded, size: 20),
                    label: const Text(
                      '选择账单 CSV 文件',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                        onPressed: _pasteFromClipboard,
                        icon: const Icon(Icons.content_paste_rounded, size: 16),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('剪贴板粘贴'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                        onPressed: _openRulesScreen,
                        icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('规则 (${ruleProvider.enabledRulesCount})'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        if (_errorMessage != null) ...[
          const SizedBox(height: 14),
          Card(
            color: isDark ? AppColors.expenseBgDark : AppColors.expenseBg,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    color: isDark
                        ? AppColors.expenseTextDark
                        : AppColors.expenseText,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark
                            ? AppColors.expenseTextDark
                            : AppColors.expenseText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],

        const SizedBox(height: 16),

        // 导出步骤指引卡片
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '如何导出官方账单 CSV？',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                _buildGuideStep(
                  title: '微信支付账单',
                  detail: '打开微信 → 我 → 服务 → 钱包 → 账单 → 常见问题 → 下载账单 → 用于个人对账 → 选择时间段并导出解压得到 .csv 文件。',
                  isDark: isDark,
                ),
                const SizedBox(height: 10),
                const Divider(),
                const SizedBox(height: 10),
                _buildGuideStep(
                  title: '支付宝账单',
                  detail: '打开支付宝 → 我的 → 账单 → 右上角「⋯」→ 开具交易流水证明 → 用于个人对账 → 申请后解压邮件中的 .csv 文件。',
                  isDark: isDark,
                ),
                const SizedBox(height: 10),
                const Divider(),
                const SizedBox(height: 10),
                Text(
                  '安全提示：所有解析与自动分类均在设备本地离线完成，绝不上传账单；重复账单与不计收支的内部划转会自动识别并跳过。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: isDark
                        ? AppColors.textTertiaryDark
                        : AppColors.of(context).textTertiary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPlatformPill({
    required String label,
    required IconData icon,
    required Color bgColor,
    required Color fgColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fgColor),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fgColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGuideStep({
    required String title,
    required String detail,
    required bool isDark,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          detail,
          style: TextStyle(
            fontSize: 12,
            height: 1.5,
            color: isDark
                ? AppColors.textSecondaryDark
                : AppColors.of(context).textSecondary,
          ),
        ),
      ],
    );
  }

  // ===================== 智能预览与核对态 =====================

  Widget _buildPreviewBody(BuildContext context, bool isDark) {
    final parseResult = _parseResult!;
    final source = parseResult.source!;
    final catProvider = context.watch<CategoryProvider>();

    int selectedCount = 0;
    double selectedExpense = 0.0;
    double selectedIncome = 0.0;
    int fallbackCount = 0;
    int expenseCount = 0;
    int incomeCount = 0;
    int warningCount = 0;
    int dupCount = 0;
    int autoMatchedCount = 0;
    DateTime? minDate;
    DateTime? maxDate;

    for (final c in _candidates) {
      if (c.selected) {
        selectedCount++;
        if (c.row.type == CategoryType.expense) {
          selectedExpense += c.row.amount;
        } else {
          selectedIncome += c.row.amount;
        }
      }
      if (c.isFallbackCategory) {
        fallbackCount++;
      } else {
        autoMatchedCount++;
      }
      if (c.row.type == CategoryType.expense) {
        expenseCount++;
      } else {
        incomeCount++;
      }
      if (c.status.isWarning) warningCount++;
      if (c.status == ImportItemStatus.duplicateExact ||
          c.status == ImportItemStatus.duplicateSuspected) {
        dupCount++;
      }
      if (minDate == null || c.row.dateTime.isBefore(minDate)) {
        minDate = c.row.dateTime;
      }
      if (maxDate == null || c.row.dateTime.isAfter(maxDate)) {
        maxDate = c.row.dateTime;
      }
    }

    final visibleIndices = _computeVisibleIndices();
    final anyVisibleSelected = visibleIndices.any(
      (i) => _candidates[i].selected,
    );

    final dateRangeText = (minDate != null && maxDate != null)
        ? '${minDate.year}/${minDate.month}/${minDate.day} - ${maxDate.year}/${maxDate.month}/${maxDate.day}'
        : '';

    return Column(
      children: [
        // 顶部汇总卡片
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _buildPlatformPill(
                        label: source.displayName,
                        icon: source == BillSource.wechat
                            ? Icons.chat_bubble_outline_rounded
                            : Icons.account_balance_wallet_outlined,
                        bgColor: source == BillSource.wechat
                            ? (isDark
                                  ? AppColors.incomeBgDark
                                  : AppColors.incomeBg)
                            : (isDark
                                  ? AppColors.balanceBgDark
                                  : AppColors.balanceBg),
                        fgColor: source == BillSource.wechat
                            ? (isDark
                                  ? AppColors.incomeTextDark
                                  : AppColors.incomeText)
                            : (isDark
                                  ? AppColors.balanceTextDark
                                  : AppColors.of(context).balance),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _fileName ?? '',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (parseResult.detectedEncoding != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.surfaceMutedDark
                                : AppColors.surfaceMutedLight,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            parseResult.detectedEncoding!,
                            style: TextStyle(
                              fontSize: 10,
                              color: isDark
                                  ? AppColors.textTertiaryDark
                                  : AppColors.of(context).textTertiary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (dateRangeText.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      '账期范围：$dateRangeText · 自动分类 $autoMatchedCount/${_candidates.length} 笔',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark
                            ? AppColors.textSecondaryDark
                            : AppColors.of(context).textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppColors.surfaceMutedDark
                          : AppColors.surfaceMutedLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _buildSummaryMetric(
                            label: '已选导入',
                            value: '$selectedCount 笔',
                            valueColor: isDark
                                ? AppColors.textPrimaryDark
                                : AppColors.of(context).textPrimary,
                            isDark: isDark,
                          ),
                        ),
                        Expanded(
                          child: _buildSummaryMetric(
                            label: '预计支出',
                            value: CurrencyFormat.format(selectedExpense),
                            valueColor: isDark
                                ? AppColors.expenseTextDark
                                : AppColors.expenseText,
                            isDark: isDark,
                          ),
                        ),
                        Expanded(
                          child: _buildSummaryMetric(
                            label: '预计收入',
                            value: CurrencyFormat.format(selectedIncome),
                            valueColor: isDark
                                ? AppColors.incomeTextDark
                                : AppColors.incomeText,
                            isDark: isDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (dupCount > 0 || parseResult.skippedRows.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 14,
                          color: isDark
                              ? AppColors.textTertiaryDark
                              : AppColors.of(context).textTertiary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            [
                              if (dupCount > 0) '检出 $dupCount 笔重复已自动取消勾选',
                              if (parseResult.skippedRows.isNotEmpty)
                                '跳过 ${parseResult.skippedRows.length} 条不计收支/无效行',
                            ].join(' · '),
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark
                                  ? AppColors.textSecondaryDark
                                  : AppColors.of(context).textSecondary,
                            ),
                          ),
                        ),
                        if (parseResult.skippedRows.isNotEmpty)
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                            ),
                            onPressed: () =>
                                _showSkippedRowsDialog(parseResult.skippedRows),
                            child: const Text(
                              '查看跳过',
                              style: TextStyle(fontSize: 11),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),

        // 筛选芯片与批量勾选栏
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _buildFilterChip(
                _ImportPreviewFilter.all,
                '全部 (${_candidates.length})',
              ),
              const SizedBox(width: 6),
              _buildFilterChip(
                _ImportPreviewFilter.selected,
                '已选 ($selectedCount)',
              ),
              if (fallbackCount > 0) ...[
                const SizedBox(width: 6),
                _buildFilterChip(
                  _ImportPreviewFilter.fallback,
                  '待确认分类 ($fallbackCount)',
                ),
              ],
              const SizedBox(width: 6),
              _buildFilterChip(
                _ImportPreviewFilter.expense,
                '支出 ($expenseCount)',
              ),
              const SizedBox(width: 6),
              _buildFilterChip(
                _ImportPreviewFilter.income,
                '收入 ($incomeCount)',
              ),
              if (warningCount > 0) ...[
                const SizedBox(width: 6),
                _buildFilterChip(
                  _ImportPreviewFilter.warning,
                  '重复/异常 ($warningCount)',
                ),
              ],
            ],
          ),
        ),

        // 列表操作副栏
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
          child: Row(
            children: [
              Text(
                '点击条目可改分类并顺手创建自动规则',
                style: TextStyle(
                  fontSize: 11,
                  color: isDark
                      ? AppColors.textTertiaryDark
                      : AppColors.of(context).textTertiary,
                ),
              ),
              const Spacer(),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: visibleIndices.isEmpty
                    ? null
                    : () => _toggleSelectAllVisible(visibleIndices),
                child: Text(
                  anyVisibleSelected ? '取消全选' : '全选正常项',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),

        // 账单预览列表
        Expanded(
          child: visibleIndices.isEmpty
              ? EmptyState(
                  icon: Icons.filter_list_off_rounded,
                  title: _candidates.isEmpty ? '没有可导入的收支记录' : '当前筛选下无账单',
                  subtitle: _candidates.isEmpty
                      ? '该文件中的所有记录均被识别为不计收支或已关闭交易'
                      : '切换上方筛选条件查看其他账单',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: visibleIndices.length,
                  itemBuilder: (context, listIndex) {
                    final idx = visibleIndices[listIndex];
                    final item = _candidates[idx];
                    final cat = catProvider.getCategoryById(item.categoryId);
                    return _buildCandidateCard(
                      context: context,
                      index: idx,
                      item: item,
                      cat: cat,
                      isDark: isDark,
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSummaryMetric({
    required String label,
    required String value,
    required Color valueColor,
    required bool isDark,
  }) {
    return Column(
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: valueColor,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: isDark
                ? AppColors.textSecondaryDark
                : AppColors.of(context).textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildFilterChip(_ImportPreviewFilter filter, String label) {
    final selected = _filter == filter;
    return FilterChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _filter = filter),
    );
  }

  Widget _buildCandidateCard({
    required BuildContext context,
    required int index,
    required BillImportCandidate item,
    required Category? cat,
    required bool isDark,
  }) {
    final isExpense = item.row.type == CategoryType.expense;
    final amountColor = isExpense
        ? (isDark ? AppColors.expenseTextDark : AppColors.expenseText)
        : (isDark ? AppColors.incomeTextDark : AppColors.incomeText);

    return Opacity(
      // 未勾选行保留可辨识的弱化，但 0.8 以上才撑得住 4.5:1 的文字对比。
      opacity: item.selected ? 1.0 : 0.8,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: item.selected
                ? (isDark ? AppColors.borderDark : AppColors.borderLight)
                : (isDark ? AppColors.borderDark : AppColors.borderLight)
                      .withValues(alpha: 0.6),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _openEditCandidateSheet(index),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 10, 14, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  value: item.selected,
                  onChanged: (v) => _toggleSelectItem(index, v),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: CategoryIconWidget(
                    iconKey: cat?.iconKey ?? 'category',
                    color:
                        cat?.color ??
                        (isExpense
                            ? AppColors.of(context).expense
                            : AppColors.of(context).income),
                    size: 38,
                    iconSize: 19,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${isExpense ? '-' : '+'}${CurrencyFormat.format(item.row.amount)}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              color: amountColor,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${DateFormatHelper.formatFullDateTime(item.row.dateTime)} · ${item.categoryName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark
                              ? AppColors.textSecondaryDark
                              : AppColors.of(context).textSecondary,
                        ),
                      ),
                      if (item.row.goods.isNotEmpty &&
                          item.row.goods != '/' &&
                          item.row.goods != item.displayName) ...[
                        const SizedBox(height: 2),
                        Text(
                          item.row.goods,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? AppColors.textTertiaryDark
                                : AppColors.of(context).textTertiary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _buildTag(
                            label: item.matchReason,
                            bgColor: item.isFallbackCategory
                                ? (isDark
                                      ? AppColors.warningBgDark
                                      : AppColors.warningBg)
                                : (isDark
                                      ? AppColors.incomeBgDark
                                      : AppColors.incomeBg),
                            textColor: item.isFallbackCategory
                                ? (isDark
                                      ? AppColors.warningTextDark
                                      : AppColors.warningText)
                                : (isDark
                                      ? AppColors.incomeTextDark
                                      : AppColors.incomeText),
                          ),
                          if (item.status != ImportItemStatus.ready)
                            _buildTag(
                              label: item.status.label,
                              bgColor:
                                  item.status == ImportItemStatus.duplicateExact
                                  ? (isDark
                                        ? AppColors.expenseBgDark
                                        : AppColors.expenseBg)
                                  : (isDark
                                        ? AppColors.warningBgDark
                                        : AppColors.warningBg),
                              textColor:
                                  item.status == ImportItemStatus.duplicateExact
                                  ? (isDark
                                        ? AppColors.expenseTextDark
                                        : AppColors.expenseText)
                                  : (isDark
                                        ? AppColors.warningTextDark
                                        : AppColors.warningText),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTag({
    required String label,
    required Color bgColor,
    required Color textColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
      ),
    );
  }

  Widget _buildBottomImportBar(BuildContext context, bool isDark) {
    final theme = Theme.of(context);
    final selectedCount = _candidates.where((c) => c.selected).length;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
        border: Border(
          top: BorderSide(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '已选 $selectedCount / ${_candidates.length} 笔',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      '导入后随时可在明细中编辑或删除',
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
              const SizedBox(width: 12),
              SizedBox(
                height: 46,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.primary,
                    foregroundColor: theme.colorScheme.onPrimary,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: (_isImporting || selectedCount == 0)
                      ? null
                      : _executeImport,
                  icon: _isImporting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_done_rounded, size: 18),
                  label: Text(
                    _isImporting ? '导入中...' : '一键导入 $selectedCount 笔',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditCandidateOutcome {
  final BillImportCandidate updatedCandidate;
  final CategoryRule? createdRule;

  const _EditCandidateOutcome({
    required this.updatedCandidate,
    this.createdRule,
  });
}

/// 单笔待导入账单快速编辑面板：改分类、名称、备注，并可一键创建自动分类规则联动同类账单
class _EditImportCandidateSheet extends StatefulWidget {
  final BillImportCandidate candidate;

  const _EditImportCandidateSheet({required this.candidate});

  @override
  State<_EditImportCandidateSheet> createState() =>
      _EditImportCandidateSheetState();
}

class _EditImportCandidateSheetState extends State<_EditImportCandidateSheet> {
  late String _selectedCategoryId;
  late String _selectedCategoryName;
  late final TextEditingController _nameController;
  late final TextEditingController _remarkController;
  late final TextEditingController _ruleKeywordController;

  bool _createRule = false;
  bool _applyNameToRule = false;
  String? _ruleError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selectedCategoryId = widget.candidate.categoryId;
    _selectedCategoryName = widget.candidate.categoryName;
    _nameController = TextEditingController(text: widget.candidate.displayName);
    _remarkController = TextEditingController(text: widget.candidate.remark);
    _ruleKeywordController = TextEditingController(
      text: CategoryRuleEngine.extractSuggestedKeyword(widget.candidate.row),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _remarkController.dispose();
    _ruleKeywordController.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_saving) return;

    CategoryRule? newRule;
    if (_createRule) {
      final kw = _ruleKeywordController.text.trim();
      final err = CategoryRuleEngine.validateKeyword(kw, isRegex: false);
      if (err != null) {
        setState(() => _ruleError = err);
        return;
      }

      setState(() {
        _saving = true;
        _ruleError = null;
      });
      try {
        final ruleProvider = context.read<CategoryRuleProvider>();
        newRule = await ruleProvider.addRule(
          keyword: kw,
          type: widget.candidate.row.type,
          categoryId: _selectedCategoryId,
          targetName: _applyNameToRule ? _nameController.text.trim() : null,
        );
      } catch (e) {
        debugPrint('Error creating rule during bill import: $e');
        if (mounted) {
          setState(() => _saving = false);
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('创建规则失败：$e')));
        }
        return;
      }
    }

    final trimmedName = _nameController.text.trim();
    final updated = widget.candidate.copyWith(
      categoryId: _selectedCategoryId,
      categoryName: _selectedCategoryName,
      displayName: trimmedName.isEmpty ? _selectedCategoryName : trimmedName,
      remark: _remarkController.text.trim(),
      matchedRule: newRule,
      clearMatchedRule: newRule == null,
      matchReason: newRule != null ? '规则「${newRule.keyword}」' : '手动指定',
      isFallbackCategory: false,
      isManuallyEdited: true,
    );

    if (mounted) {
      Navigator.pop(
        context,
        _EditCandidateOutcome(updatedCandidate: updated, createdRule: newRule),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final catProvider = context.watch<CategoryProvider>();
    final row = widget.candidate.row;
    final categories = row.type == CategoryType.expense
        ? catProvider.expenseCategories
        : catProvider.incomeCategories;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
              child: Column(
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppColors.borderDark
                          : AppColors.borderLight,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '核对导入账单',
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      Text(
                        '${row.type == CategoryType.expense ? '-' : '+'}${CurrencyFormat.format(row.amount)}',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: row.type == CategoryType.expense
                              ? (isDark
                                    ? AppColors.expenseTextDark
                                    : AppColors.expenseText)
                              : (isDark
                                    ? AppColors.incomeTextDark
                                    : AppColors.incomeText),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(),

            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 原始账单信息摘要
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.surfaceMutedDark
                            : AppColors.surfaceMutedLight,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _infoLine(
                            '交易时间',
                            DateFormatHelper.formatFullDateTime(row.dateTime),
                            isDark,
                          ),
                          if (row.counterparty.isNotEmpty)
                            _infoLine('交易对方', row.counterparty, isDark),
                          if (row.goods.isNotEmpty && row.goods != '/')
                            _infoLine('商品说明', row.goods, isDark),
                          if (row.platformCategory.isNotEmpty &&
                              row.platformCategory != '/')
                            _infoLine('平台原分类', row.platformCategory, isDark),
                          if (row.paymentMethod.isNotEmpty &&
                              row.paymentMethod != '/')
                            _infoLine('支付方式', row.paymentMethod, isDark),
                          if (row.statusText.isNotEmpty)
                            _infoLine('交易状态', row.statusText, isDark),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),

                    const Text(
                      '所属分类',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: categories.map((cat) {
                        final selected = cat.id == _selectedCategoryId;
                        return Semantics(
                          button: true,
                          selected: selected,
                          label: cat.name,
                          excludeSemantics: true,
                          onTap: () => setState(() {
                            _selectedCategoryId = cat.id;
                            _selectedCategoryName = cat.name;
                          }),
                          child: InkWell(
                            onTap: () => setState(() {
                              _selectedCategoryId = cat.id;
                              _selectedCategoryName = cat.name;
                            }),
                            borderRadius: BorderRadius.circular(12),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 44),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? cat.color.withValues(alpha: 0.14)
                                      : (isDark
                                            ? AppColors.surfaceMutedDark
                                            : AppColors.surfaceMutedLight),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: selected
                                        ? cat.color
                                        : Colors.transparent,
                                    width: 1.5,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CategoryIconWidget(
                                      iconKey: cat.iconKey,
                                      color: cat.color,
                                      size: 22,
                                      iconSize: 13,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      cat.name,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 16),

                    const Text(
                      '账单名称',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _nameController,
                      textInputAction: TextInputAction.next,
                      onTapOutside: (_) => FocusScope.of(context).unfocus(),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: isDark
                            ? AppColors.surfaceMutedDark
                            : AppColors.surfaceMutedLight,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    const Text(
                      '备注',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _remarkController,
                      maxLines: 2,
                      minLines: 1,
                      textInputAction: TextInputAction.done,
                      onTapOutside: (_) => FocusScope.of(context).unfocus(),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: isDark
                            ? AppColors.surfaceMutedDark
                            : AppColors.surfaceMutedLight,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                      ),
                    ),

                    const SizedBox(height: 14),

                    // 一键沉淀为自动分类规则卡片（用 Material 确保 ListTile 水波纹可见）
                    Material(
                      color: isDark
                          ? AppColors.balanceBgDark
                          : AppColors.balanceBg,
                      borderRadius: BorderRadius.circular(12),
                      clipBehavior: Clip.antiAlias,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SwitchListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                '同时创建自动分类规则',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: const Text(
                                '立即同步归类本次同类账单，后续导入自动生效',
                                style: TextStyle(fontSize: 11),
                              ),
                              value: _createRule,
                              onChanged: (v) => setState(() {
                                _createRule = v;
                                _ruleError = null;
                              }),
                            ),
                            if (_createRule) ...[
                              const SizedBox(height: 8),
                              TextField(
                                controller: _ruleKeywordController,
                                onChanged: (_) {
                                  if (_ruleError != null) {
                                    setState(() => _ruleError = null);
                                  }
                                },
                                decoration: InputDecoration(
                                  labelText: '规则匹配关键词（逗号分隔多词）',
                                  errorText: _ruleError,
                                  filled: true,
                                  fillColor: isDark
                                      ? AppColors.surfaceDark
                                      : AppColors.surfaceLight,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide.none,
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                ),
                              ),
                              CheckboxListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                title: const Text(
                                  '匹配后同时自动使用上方账单名称',
                                  style: TextStyle(fontSize: 12),
                                ),
                                value: _applyNameToRule,
                                onChanged: (v) => setState(
                                  () => _applyNameToRule = v ?? false,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const Divider(),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                child: SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.colorScheme.primary,
                      foregroundColor: theme.colorScheme.onPrimary,
                    ),
                    onPressed: _saving ? null : _confirm,
                    child: Text(
                      _saving ? '保存中...' : (_createRule ? '保存并创建规则' : '确认修改'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoLine(String label, String value, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: isDark
                    ? AppColors.textTertiaryDark
                    : AppColors.of(context).textTertiary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}
