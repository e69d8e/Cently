import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../data/default_data.dart';
import '../../models/category.dart';
import '../../models/preset_item.dart';
import '../../models/recurring_rule.dart';
import '../../models/transaction_record.dart';
import '../../providers/category_provider.dart';
import '../../providers/recurring_rule_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../utils/currency_format.dart';
import '../../utils/date_format_helper.dart';
import '../../widgets/category_icon_widget.dart';
import '../../widgets/numeric_keyboard.dart';
import '../../widgets/record_date_time_picker_sheet.dart';
import '../category_manage/category_detail_screen.dart';

/// 一次成功保存的结果：携带落库后的账单记录及是否为编辑模式，
/// 供调用方展示全局保存反馈（新增支持一键撤销）。
class RecordSaveResult {
  final TransactionRecord record;
  final bool isEdit;

  const RecordSaveResult({required this.record, required this.isEdit});
}

class AddRecordScreen extends StatefulWidget {
  final TransactionRecord? initialRecord; // If editing
  final Category?
  initialCategory; // If pre-filling category (e.g. repeat record)
  final String? initialName; // If pre-filling item name

  const AddRecordScreen({
    super.key,
    this.initialRecord,
    this.initialCategory,
    this.initialName,
  });

  static Future<RecordSaveResult?> show(
    BuildContext context, {
    TransactionRecord? initialRecord,
    Category? initialCategory,
    String? initialName,
  }) async {
    final result = await Navigator.push<RecordSaveResult>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => AddRecordScreen(
          initialRecord: initialRecord,
          initialCategory: initialCategory,
          initialName: initialName,
        ),
      ),
    );

    // 保存成功后给出全局反馈：ScaffoldMessenger 位于 Navigator 之上，
    // 弹窗关闭后 SnackBar 依然可见；新记账支持一键彻底撤销。
    if (result != null && context.mounted) {
      final txProvider = Provider.of<TransactionProvider>(
        context,
        listen: false,
      );
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              result.isEdit
                  ? '已保存修改「${result.record.name}」'
                  : '已记一笔「${result.record.name}」 ${CurrencyFormat.format(result.record.amount)}',
            ),
            duration: const Duration(milliseconds: 3000),
            persist: false,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 80),
            dismissDirection: DismissDirection.horizontal,
            action: result.isEdit
                ? null
                : SnackBarAction(
                    label: '撤销',
                    textColor: AppColors.incomeTextDark,
                    onPressed: () {
                      txProvider.permanentlyDeleteTransaction(result.record.id);
                    },
                  ),
          ),
        );
    }
    return result;
  }

  @override
  State<AddRecordScreen> createState() => _AddRecordScreenState();
}

class _AddRecordScreenState extends State<AddRecordScreen> {
  late CategoryType _type;
  Category? _selectedCategory;
  late TextEditingController _nameController;
  late TextEditingController _remarkController;
  final FocusNode _nameFocusNode = FocusNode();
  final FocusNode _remarkFocusNode = FocusNode();
  late DateTime _selectedDateTime;
  bool _isCustomDateTime = false;
  String _amountExpression = '0';
  bool _isCustomNameActive = false;
  bool _isInitialAmountState = false;
  final FocusNode _keyboardFocusNode = FocusNode();

  /// 「设为自动续费」整块区域，开启后用它把下方的周期选择滚入可视区。
  final GlobalKey _recurringSectionKey = GlobalKey();
  String? _cachedPresetCategoryId;
  List<PresetItem> _cachedPresetSource = const [];
  List<PresetItem> _cachedSortedPresets = const [];
  bool _isCategoryGridExpanded = false;
  String? _amountError;
  String? _saveNotice;
  Timer? _noticeTimer;
  bool _enableRecurring = false;
  RecurringFrequency _recurringFrequency = RecurringFrequency.monthly;
  late final CategoryType _initialType;
  String? _initialCategoryId;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialRecord;
    if (initial != null) {
      _type = initial.type;
      _nameController = TextEditingController(text: initial.name);
      _remarkController = TextEditingController(text: initial.remark ?? '');
      _selectedDateTime = initial.dateTime;
      _isCustomDateTime = true;
      _amountExpression = CurrencyFormat.formatRaw(initial.amount);
      _isInitialAmountState = true;
      _isCustomNameActive = true;
    } else {
      _type = widget.initialCategory?.type ?? CategoryType.expense;
      _selectedCategory = widget.initialCategory;
      _nameController = TextEditingController(text: widget.initialName ?? '');
      _remarkController = TextEditingController();
      _selectedDateTime = DateTime.now();
      _isCustomDateTime = false;
      _amountExpression = '0';
      _isInitialAmountState = false;
      _isCustomNameActive =
          (widget.initialName != null && widget.initialName!.isNotEmpty);
    }
    _initialType = _type;
    _initialCategoryId = _selectedCategory?.id;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final catProvider = Provider.of<CategoryProvider>(context, listen: false);
      if (initial != null) {
        final found = catProvider.getCategoryById(initial.categoryId);
        if (found != null) {
          setState(() {
            _selectedCategory = found;
          });
        }
      } else if (widget.initialCategory != null) {
        final found = catProvider.getCategoryById(widget.initialCategory!.id);
        if (found != null) {
          setState(() {
            _selectedCategory = found;
          });
        }
      }
      if (_selectedCategory == null) {
        final defaultList = _type == CategoryType.expense
            ? catProvider.expenseCategories
            : catProvider.incomeCategories;
        if (defaultList.isNotEmpty) {
          _initialCategoryId ??= defaultList.first.id;
          _onCategorySelected(defaultList.first);
        }
      }
    });
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _nameFocusNode.dispose();
    _remarkFocusNode.dispose();
    _keyboardFocusNode.dispose();
    _nameController.dispose();
    _remarkController.dispose();
    super.dispose();
  }

  void _onTypeChanged(CategoryType type) {
    if (_type == type) return;
    HapticFeedback.selectionClick();
    setState(() {
      _type = type;
      _amountError = null;
      _saveNotice = null;
      _isCustomNameActive = false;
      _cachedPresetCategoryId = null;
      final catProvider = Provider.of<CategoryProvider>(context, listen: false);
      final list = type == CategoryType.expense
          ? catProvider.expenseCategories
          : catProvider.incomeCategories;
      if (list.isNotEmpty) {
        _onCategorySelected(list.first);
      } else {
        _selectedCategory = null;
        _nameController.text = '';
      }
    });
  }

  void _onCategorySelected(Category category) {
    setState(() {
      _selectedCategory = category;
      _amountError = null;
      _saveNotice = null;
      _cachedPresetCategoryId = null;
      final catProvider = Provider.of<CategoryProvider>(context, listen: false);
      final presets = catProvider.getPresetsForCategory(category.id);
      if (!_isCustomNameActive) {
        if (presets.isNotEmpty) {
          _nameController.text = presets.first.name;
        } else {
          _nameController.text = category.name;
        }
      }
    });
  }

  void _onPresetChipTapped(PresetItem item) {
    HapticFeedback.selectionClick();
    setState(() {
      _nameController.text = item.name;
      _isCustomNameActive = false;
    });
  }

  void _handleKeyPress(String key) {
    HapticFeedback.lightImpact();
    setState(() {
      _amountExpression = CurrencyFormat.processKeyInput(
        currentExpression: _amountExpression,
        key: key,
        isInitialState: _isInitialAmountState,
      );
      _isInitialAmountState = false;
      _amountError = null;
      _saveNotice = null;
    });
  }

  bool _isShowingExitDialog = false;
  bool _isForceClosing = false;

  /// 正在写库。保存期间再次触发保存（连点「完成」、键盘回车 + 点击）会被忽略，
  /// 避免同一条记录落库两次，或在页面退出动画期间二次 pop 把首页也弹掉。
  bool _isSaving = false;

  bool _hasUnsavedChanges() {
    if (_isForceClosing) return false;

    if (widget.initialRecord != null) {
      final initial = widget.initialRecord!;
      final currentAmount = _parseAmount();
      final currentName = _nameController.text.trim().isEmpty
          ? (_selectedCategory?.name ?? '')
          : _nameController.text.trim();
      final currentRemark = _remarkController.text.trim().isEmpty
          ? null
          : _remarkController.text.trim();

      if (currentAmount != initial.amount) return true;
      if (_type != initial.type) return true;
      if (_selectedCategory != null &&
          _selectedCategory!.id != initial.categoryId) {
        return true;
      }
      if (currentName != initial.name) return true;
      if (currentRemark != initial.remark) return true;
      if (_selectedDateTime != initial.dateTime) return true;
      return false;
    } else {
      final currentAmount = _parseAmount();
      if (currentAmount > 0 || _amountExpression != '0') {
        return true;
      }
      if (_remarkController.text.trim().isNotEmpty) {
        return true;
      }
      // 手动改过日期时间，或输入过自定义名称，同样算作未保存的内容。
      if (_isCustomDateTime) return true;
      if (_nameController.text.trim().isNotEmpty) return true;
      if (_enableRecurring) return true;
      if (_type != _initialType) return true;
      if (_initialCategoryId != null &&
          _selectedCategory != null &&
          _selectedCategory!.id != _initialCategoryId) {
        return true;
      }
      return false;
    }
  }

  Future<void> _handlePopScope() async {
    if (_isShowingExitDialog || _isForceClosing) return;
    _isShowingExitDialog = true;

    try {
      final amount = _parseAmount();
      final isEditing = widget.initialRecord != null;
      // 金额为空时（只填了备注或开了自动续费）不要报“¥0”。
      final hasAmount = amount > 0;

      final action = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(isEditing ? '保存修改？' : '保存本次记录？'),
          content: Text(
            isEditing
                ? '当前修改尚未保存，是否保存后再退出？'
                : hasAmount
                ? '您已输入金额 ${CurrencyFormat.format(amount)}，是否需要保存？'
                // 金额为空时（只填了备注或开了自动续费）不要报“¥0”。
                : '已填写的内容尚未保存，是否保存后再退出？',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'discard'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.of(ctx).expense,
              ),
              child: const Text('不保存'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: const Text('保存'),
            ),
          ],
        ),
      );

      if (!mounted) return;

      if (action == 'save') {
        final saved = await _saveRecord();
        if (saved != null && mounted) {
          _isForceClosing = true;
          setState(() {});
          Navigator.of(context).pop(
            RecordSaveResult(
              record: saved,
              isEdit: widget.initialRecord != null,
            ),
          );
        }
      } else if (action == 'discard') {
        _isForceClosing = true;
        setState(() {});
        Navigator.of(context).pop();
      }
    } finally {
      _isShowingExitDialog = false;
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    // 忽略长按重复事件（KeyRepeatEvent），防止按住 Enter 重复保存或误删多字符。
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }

    final logicalKey = event.logicalKey;

    if (logicalKey == LogicalKeyboardKey.escape) {
      if (_nameFocusNode.hasFocus || _remarkFocusNode.hasFocus) {
        FocusScope.of(context).unfocus();
        _keyboardFocusNode.requestFocus();
        return KeyEventResult.handled;
      }
      Navigator.maybePop(context);
      return KeyEventResult.handled;
    }

    // If focus is inside a TextField (name or remark), do NOT intercept keypad events
    if (!_keyboardFocusNode.hasPrimaryFocus ||
        _nameFocusNode.hasFocus ||
        _remarkFocusNode.hasFocus) {
      return KeyEventResult.ignored;
    }

    if (logicalKey == LogicalKeyboardKey.enter ||
        logicalKey == LogicalKeyboardKey.numpadEnter) {
      _onDoneSave();
      return KeyEventResult.handled;
    }

    if (logicalKey == LogicalKeyboardKey.backspace) {
      _handleKeyPress('⌫');
      return KeyEventResult.handled;
    }

    if (logicalKey == LogicalKeyboardKey.delete) {
      setState(() {
        _amountExpression = '0';
        _isInitialAmountState = false;
      });
      return KeyEventResult.handled;
    }

    // Direct logical key mappings for numbers and operators
    if (logicalKey == LogicalKeyboardKey.digit0 ||
        logicalKey == LogicalKeyboardKey.numpad0) {
      _handleKeyPress('0');
      return KeyEventResult.handled;
    }
    if (logicalKey == LogicalKeyboardKey.digit1 ||
        logicalKey == LogicalKeyboardKey.numpad1) {
      _handleKeyPress('1');
      return KeyEventResult.handled;
    }
    if (logicalKey == LogicalKeyboardKey.digit2 ||
        logicalKey == LogicalKeyboardKey.numpad2) {
      _handleKeyPress('2');
      return KeyEventResult.handled;
    }
    if (logicalKey == LogicalKeyboardKey.digit3 ||
        logicalKey == LogicalKeyboardKey.numpad3) {
      _handleKeyPress('3');
      return KeyEventResult.handled;
    }
    if (logicalKey == LogicalKeyboardKey.digit4 ||
        logicalKey == LogicalKeyboardKey.numpad4) {
      _handleKeyPress('4');
      return KeyEventResult.handled;
    }
    if (logicalKey == LogicalKeyboardKey.digit5 ||
        logicalKey == LogicalKeyboardKey.numpad5) {
      _handleKeyPress('5');
      return KeyEventResult.handled;
    }
    if (logicalKey == LogicalKeyboardKey.digit6 ||
        logicalKey == LogicalKeyboardKey.numpad6) {
      _handleKeyPress('6');
      return KeyEventResult.handled;
    }
    if (logicalKey == LogicalKeyboardKey.digit7 ||
        logicalKey == LogicalKeyboardKey.numpad7) {
      _handleKeyPress('7');
      return KeyEventResult.handled;
    }
    if (logicalKey == LogicalKeyboardKey.digit8 ||
        logicalKey == LogicalKeyboardKey.numpad8) {
      _handleKeyPress('8');
      return KeyEventResult.handled;
    }
    if (logicalKey == LogicalKeyboardKey.digit9 ||
        logicalKey == LogicalKeyboardKey.numpad9) {
      _handleKeyPress('9');
      return KeyEventResult.handled;
    }
    if (logicalKey == LogicalKeyboardKey.add ||
        logicalKey == LogicalKeyboardKey.numpadAdd) {
      _handleKeyPress('+');
      return KeyEventResult.handled;
    }
    if (logicalKey == LogicalKeyboardKey.minus ||
        logicalKey == LogicalKeyboardKey.numpadSubtract) {
      _handleKeyPress('-');
      return KeyEventResult.handled;
    }
    if (logicalKey == LogicalKeyboardKey.period ||
        logicalKey == LogicalKeyboardKey.numpadDecimal) {
      _handleKeyPress('.');
      return KeyEventResult.handled;
    }

    final keyLabel = event.character;
    if (keyLabel != null && keyLabel.isNotEmpty) {
      if (RegExp(r'^[0-9+\-\.]$').hasMatch(keyLabel)) {
        _handleKeyPress(keyLabel);
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  double _parseAmount() {
    return CurrencyFormat.parseExpression(_amountExpression);
  }

  /// 校验并保存当前表单；成功时返回落库的账单记录，失败返回 null。
  Future<TransactionRecord?> _saveRecord() async {
    if (_isForceClosing || _isSaving) return null;
    final amount = _parseAmount();
    if (amount <= 0) {
      HapticFeedback.heavyImpact();
      setState(() {
        _amountError = '请输入有效金额';
        _saveNotice = null;
      });
      return null;
    }
    if (_amountError != null) {
      setState(() => _amountError = null);
    }

    if (_selectedCategory == null) {
      final catProvider = Provider.of<CategoryProvider>(context, listen: false);
      final currentCategories = _type == CategoryType.expense
          ? catProvider.expenseCategories
          : catProvider.incomeCategories;
      if (currentCategories.isNotEmpty) {
        _selectedCategory = currentCategories.first;
      } else {
        final defaultCats = DefaultData.getDefaultCategories();
        final list = _type == CategoryType.expense
            ? defaultCats.where((c) => c.type == CategoryType.expense).toList()
            : defaultCats.where((c) => c.type == CategoryType.income).toList();
        if (list.isNotEmpty) {
          _selectedCategory = list.first;
        }
      }
    }

    if (_selectedCategory == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('请选择分类类型'),
          duration: Duration(milliseconds: 1500),
        ),
      );
      return null;
    }

    final txProvider = Provider.of<TransactionProvider>(context, listen: false);
    final name = _nameController.text.trim().isEmpty
        ? _selectedCategory!.name
        : _nameController.text.trim();

    final recordTime = (_isCustomDateTime || widget.initialRecord != null)
        ? _selectedDateTime
        : DateTime.now();

    final remarkText = _remarkController.text.trim();
    final remarkValue = remarkText.isNotEmpty ? remarkText : null;

    _isSaving = true;
    try {
      if (widget.initialRecord != null) {
        final updated = widget.initialRecord!.copyWith(
          amount: amount,
          type: _type,
          categoryId: _selectedCategory!.id,
          categoryName: _selectedCategory!.name,
          name: name,
          dateTime: recordTime,
          remark: remarkValue,
          clearRemark: remarkValue == null,
        );
        await txProvider.updateTransaction(updated);
        return updated;
      } else {
        final recurringProvider = _enableRecurring
            ? context.read<RecurringRuleProvider>()
            : null;
        final record = await txProvider.addTransaction(
          amount: amount,
          type: _type,
          categoryId: _selectedCategory!.id,
          categoryName: _selectedCategory!.name,
          name: name,
          dateTime: recordTime,
          remark: remarkValue,
        );
        if (_enableRecurring) {
          // 以本次记录的日期作为扣款日创建自动续费规则；失败不影响已保存的记录。
          try {
            await recurringProvider?.addRuleFromRecord(
              name: record.name,
              amount: record.amount,
              type: record.type,
              categoryId: record.categoryId,
              categoryName: record.categoryName,
              frequency: _recurringFrequency,
              chargeDate: record.dateTime,
              remark: record.remark,
            );
          } catch (e) {
            debugPrint('Error creating recurring rule from record: $e');
          }
        }
        return record;
      }
    } catch (e) {
      // 写库失败时不退出页面，提示用户重试，已填内容保持不变。
      debugPrint('Error saving record: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('保存失败，请重试'),
            duration: Duration(milliseconds: 2000),
          ),
        );
      }
      return null;
    } finally {
      _isSaving = false;
    }
  }

  void _onDoneSave() async {
    // 退出动画期间页面仍在树上，还能收到点击；此时不能再保存或再 pop。
    if (_isForceClosing || _isSaving) return;
    final saved = await _saveRecord();
    if (saved != null && mounted) {
      _isForceClosing = true;
      setState(() {});
      Navigator.pop(
        context,
        RecordSaveResult(record: saved, isEdit: widget.initialRecord != null),
      );
    }
  }

  void _onSaveAndContinue() async {
    if (_isForceClosing || _isSaving) return;
    final saved = await _saveRecord();
    if (saved != null && mounted) {
      _noticeTimer?.cancel();
      _noticeTimer = Timer(const Duration(milliseconds: 1800), () {
        if (mounted) setState(() => _saveNotice = null);
      });
      setState(() {
        _amountExpression = '0';
        _isInitialAmountState = false;
        // 新的一笔默认记在“现在”，不沿用上一笔手动选的日期。
        _selectedDateTime = DateTime.now();
        _isCustomDateTime = false;
        _remarkController.clear();
        _cachedPresetCategoryId = null;
        _amountError = null;
        _enableRecurring = false;
        _recurringFrequency = RecurringFrequency.monthly;
        _saveNotice =
            '已记录：${saved.name} ${CurrencyFormat.format(saved.amount)}';
      });
    }
  }

  List<PresetItem> _getSortedPresets(
    Category? category,
    CategoryProvider catProvider,
    TransactionProvider txProvider,
  ) {
    if (category == null) return const [];
    final rawPresets = catProvider.getPresetsForCategory(category.id);
    if (_cachedPresetCategoryId == category.id &&
        _samePresetItems(rawPresets, _cachedPresetSource)) {
      return _cachedSortedPresets;
    }

    if (rawPresets.isEmpty) {
      _cachedPresetCategoryId = category.id;
      _cachedPresetSource = const [];
      _cachedSortedPresets = const [];
      return const [];
    }

    final sorted = List<PresetItem>.from(rawPresets);
    final frequencyMap = <String, int>{};
    for (final r in txProvider.monthRecords) {
      if (r.categoryId == category.id) {
        frequencyMap[r.name] = (frequencyMap[r.name] ?? 0) + 1;
      }
    }
    sorted.sort((a, b) {
      final countA = frequencyMap[a.name] ?? 0;
      final countB = frequencyMap[b.name] ?? 0;
      if (countA != countB) {
        return countB.compareTo(countA); // Higher frequency first
      }
      return a.sortOrder.compareTo(b.sortOrder);
    });

    _cachedPresetCategoryId = category.id;
    _cachedPresetSource = List<PresetItem>.unmodifiable(rawPresets);
    _cachedSortedPresets = sorted;
    return sorted;
  }

  bool _samePresetItems(List<PresetItem> a, List<PresetItem> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id ||
          a[i].name != b[i].name ||
          a[i].sortOrder != b[i].sortOrder ||
          a[i].isDefault != b[i].isDefault) {
        return false;
      }
    }
    return true;
  }

  Future<void> _selectDateTime() async {
    final picked = await RecordDateTimePickerSheet.show(
      context,
      _selectedDateTime,
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDateTime = picked;
        _isCustomDateTime = true;
      });
    }
  }

  void _openCategoryDetail(Category category) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CategoryDetailScreen(category: category),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final catProvider = Provider.of<CategoryProvider>(context);

    final currentCategories = _type == CategoryType.expense
        ? catProvider.expenseCategories
        : catProvider.incomeCategories;

    // Synchronize selected category if none selected or if not in current category list
    if (currentCategories.isNotEmpty) {
      if (_selectedCategory == null ||
          !currentCategories.any((c) => c.id == _selectedCategory!.id)) {
        if (widget.initialRecord != null && _selectedCategory == null) {
          final matched = catProvider.getCategoryById(
            widget.initialRecord!.categoryId,
          );
          _selectedCategory = matched ?? currentCategories.first;
        } else {
          _selectedCategory = currentCategories.first;
        }
        if (!_isCustomNameActive && _nameController.text.isEmpty) {
          final presets = catProvider.getPresetsForCategory(
            _selectedCategory!.id,
          );
          _nameController.text = presets.isNotEmpty
              ? presets.first.name
              : _selectedCategory!.name;
        }
      }
    }

    final txProvider = Provider.of<TransactionProvider>(context, listen: false);
    final currentPresets = _getSortedPresets(
      _selectedCategory,
      catProvider,
      txProvider,
    );

    final palette = AppColors.of(context);
    // 文字/图标用前景色，「完成」键的实心底色另取一套，保证底色与白字对比度达标。
    final accentColor = _type == CategoryType.expense
        ? palette.expense
        : palette.income;
    final accentFillColor = _type == CategoryType.expense
        ? palette.expenseFill
        : palette.incomeFill;
    final onAccentFillColor = _type == CategoryType.expense
        ? palette.onExpenseFill
        : palette.onIncomeFill;

    final isKeyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;

    return PopScope(
      canPop: !_hasUnsavedChanges(),
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handlePopScope();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: '关闭',
            onPressed: () => Navigator.maybePop(context),
          ),
          title: _buildTypeSegmentedToggle(),
          actions: [
            IconButton(
              tooltip: '管理分类与名称',
              icon: const Icon(Icons.tune_rounded, size: 20),
              onPressed: () {
                if (_selectedCategory != null) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) =>
                          CategoryDetailScreen(category: _selectedCategory!),
                    ),
                  );
                }
              },
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () {
            if (_nameFocusNode.hasFocus || _remarkFocusNode.hasFocus) {
              FocusScope.of(context).unfocus();
            }
            // 无论之前焦点在输入框还是 ChoiceChip/Switch，点回页面后都恢复数字键盘监听。
            if (!_keyboardFocusNode.hasPrimaryFocus) {
              _keyboardFocusNode.requestFocus();
            }
          },
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Focus(
                focusNode: _keyboardFocusNode,
                autofocus: true,
                onKeyEvent: _handleKeyEvent,
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            // Amount & Info Banner
                            _buildAmountDisplay(accentColor, isDark),

                            // Category Selector (Horizontal Scroll / Grid)
                            _buildCategoryList(currentCategories, isDark),

                            // Preset Names and Custom Input Area
                            _buildNameAndRemarkSection(currentPresets, isDark),

                            // Auto-renew option (new record only)
                            if (widget.initialRecord == null)
                              _buildRecurringSection(isDark),
                          ],
                        ),
                      ),
                    ),

                    // Integrated Custom Calculator Keyboard
                    if (!isKeyboardOpen)
                      NumericKeyboard(
                        amountText: _amountExpression,
                        accentColor: accentColor,
                        accentFillColor: accentFillColor,
                        onAccentFillColor: onAccentFillColor,
                        isEditing: widget.initialRecord != null,
                        isInitialState: _isInitialAmountState,
                        onChanged: (newVal) {
                          setState(() {
                            _amountExpression = newVal;
                            _isInitialAmountState = false;
                            // 金额一旦重新输入，就清掉上一次“请输入有效金额”的提示。
                            _amountError = null;
                            _saveNotice = null;
                          });
                        },
                        onSave: _onDoneSave,
                        onSaveAndContinue: _onSaveAndContinue,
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

  Widget _buildTypeSegmentedToggle() {
    final isExpense = _type == CategoryType.expense;

    return Container(
      height: 44,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? AppColors.surfaceMutedDark
            : AppColors.surfaceMutedLight,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildToggleItem('支出', isExpense, AppColors.of(context).expense, () {
            _onTypeChanged(CategoryType.expense);
          }),
          _buildToggleItem('收入', !isExpense, AppColors.of(context).income, () {
            _onTypeChanged(CategoryType.income);
          }),
        ],
      ),
    );
  }

  Widget _buildToggleItem(
    String label,
    bool isSelected,
    Color activeColor,
    VoidCallback onTap,
  ) {
    final mutedColor = Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      // 读屏用户双击「支出 / 收入」时能直接切换，而不是只听到标签却无法操作。
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          // 整块高度 ≥ 44，满足最小触控目标。
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected ? activeColor : Colors.transparent,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              color: isSelected ? Colors.white : mutedColor,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAmountDisplay(Color accentColor, bool isDark) {
    final clean = _amountExpression.replaceAll(',', '').trim();
    final hasOp = CurrencyFormat.hasPendingCalculation(clean);
    final calculated = hasOp ? CurrencyFormat.parseExpression(clean) : null;
    final primaryColor = Theme.of(context).colorScheme.primary;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
        border: Border(
          bottom: BorderSide(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
            width: 1,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Row: Category tag + Date picker chip
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (_selectedCategory != null)
                Row(
                  children: [
                    CategoryIconWidget(
                      iconKey: _selectedCategory!.iconKey,
                      color: _selectedCategory!.color,
                      size: 26,
                      iconSize: 15,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _selectedCategory!.name,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                )
              else
                const SizedBox(),
              // Date Chip Button
              Tooltip(
                message: '选择日期时间',
                child: InkWell(
                  onTap: _selectDateTime,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: _isCustomDateTime
                          ? primaryColor.withValues(alpha: isDark ? 0.2 : 0.1)
                          : (isDark
                                ? AppColors.surfaceMutedDark
                                : AppColors.surfaceMutedLight),
                      borderRadius: BorderRadius.circular(12),
                      border: _isCustomDateTime
                          ? Border.all(
                              color: primaryColor.withValues(alpha: 0.6),
                              width: 1,
                            )
                          : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _isCustomDateTime
                              ? Icons.edit_calendar_rounded
                              : Icons.access_time_rounded,
                          size: 13,
                          color: _isCustomDateTime
                              ? primaryColor
                              : (isDark
                                    ? AppColors.textSecondaryDark
                                    : AppColors.of(context).textSecondary),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          DateFormatHelper.formatRelativeDateTime(
                            _selectedDateTime,
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: _isCustomDateTime
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: _isCustomDateTime
                                ? primaryColor
                                : (isDark
                                      ? AppColors.textPrimaryDark
                                      : AppColors.of(context).textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Amount typography
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '¥',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w600,
                  color: accentColor,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        _amountExpression,
                        style: TextStyle(
                          fontSize: 42,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: isDark
                              ? AppColors.textPrimaryDark
                              : AppColors.of(context).textPrimary,
                          letterSpacing: -1,
                        ),
                      ),
                      if (calculated != null) ...[
                        const SizedBox(width: 10),
                        Text(
                          '= ${CurrencyFormat.formatRaw(calculated)}',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: accentColor.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (_amountError != null) ...[
            const SizedBox(height: 6),
            Text(
              _amountError!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ] else if (_saveNotice != null) ...[
            const SizedBox(height: 6),
            Text(
              _saveNotice!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: isDark ? AppColors.incomeTextDark : AppColors.incomeText,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCategoryList(List<Category> categories, bool isDark) {
    if (categories.isEmpty) {
      return const SizedBox(height: 60);
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
      height: _isCategoryGridExpanded ? 165 : 88,
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
        border: Border(
          bottom: BorderSide(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
            width: 1,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _isCategoryGridExpanded
                ? GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 5,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 8,
                          childAspectRatio: 0.85,
                        ),
                    itemCount: categories.length,
                    itemBuilder: (context, index) =>
                        _buildCategoryItem(categories[index], isDark),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                    scrollDirection: Axis.horizontal,
                    itemCount: categories.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(width: 14),
                    itemBuilder: (context, index) =>
                        _buildCategoryItem(categories[index], isDark),
                  ),
          ),
          // Expand / Collapse Category Button — 独立占位，不再覆盖分类点击区
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 8, 0),
            child: Tooltip(
              message: _isCategoryGridExpanded ? '收起分类' : '展开分类',
              child: Material(
                color: isDark
                    ? AppColors.surfaceMutedDark
                    : AppColors.surfaceMutedLight,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _isCategoryGridExpanded = !_isCategoryGridExpanded;
                    });
                  },
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      _isCategoryGridExpanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.grid_view_rounded,
                      size: 20,
                      color: isDark
                          ? AppColors.textSecondaryDark
                          : AppColors.of(context).textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryItem(Category cat, bool isDark) {
    final isSelected = _selectedCategory?.id == cat.id;
    return Semantics(
      button: true,
      selected: isSelected,
      label: cat.name,
      onTap: () => _onCategorySelected(cat),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => _onCategorySelected(cat),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: isSelected
                    ? cat.color
                    : cat.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
                border: isSelected
                    ? Border.all(
                        color: isDark ? Colors.white : cat.color,
                        width: 2,
                      )
                    : null,
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: cat.color.withValues(alpha: 0.35),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: Center(
                child: Icon(
                  AppIcons.getIcon(cat.iconKey),
                  color: isSelected ? Colors.white : cat.color,
                  size: 20,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              cat.name,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                color: isSelected
                    ? (isDark
                          ? AppColors.textPrimaryDark
                          : AppColors.of(context).textPrimary)
                    : (isDark
                          ? AppColors.textSecondaryDark
                          : AppColors.of(context).textSecondary),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  /// 「设为自动续费」开关：开启后以本次记录的日期作为扣款日，每月 / 每年自动记账。
  Widget _buildRecurringSection(bool isDark) {
    final scheme = Theme.of(context).colorScheme;
    final day = _selectedDateTime.day;
    final month = _selectedDateTime.month;
    final scheduleText = _recurringFrequency == RecurringFrequency.monthly
        ? '每月 $day 日自动记一笔'
        : '每年 $month 月 $day 日自动记一笔';

    return Padding(
      key: _recurringSectionKey,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        key: const ValueKey('recurring_section'),
        padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
        decoration: BoxDecoration(
          color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
            width: 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 把标签与开关合并成一个读屏节点：朗读为“设为自动续费，开关”，点按即可切换。
            MergeSemantics(
              child: Row(
                children: [
                  Icon(
                    Icons.autorenew_rounded,
                    size: 20,
                    color: _enableRecurring
                        ? scheme.primary
                        : (isDark
                              ? AppColors.textTertiaryDark
                              : AppColors.of(context).textTertiary),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '设为自动续费',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _enableRecurring ? scheduleText : '开启后每月或每年同一日期自动记账',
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
                  Switch(
                    key: const ValueKey('recurring_toggle'),
                    value: _enableRecurring,
                    activeThumbColor: scheme.primary,
                    onChanged: (val) {
                      setState(() => _enableRecurring = val);
                      if (val) _revealRecurringSection();
                    },
                  ),
                ],
              ),
            ),
            if (_enableRecurring)
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 0, 8, 8),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<RecurringFrequency>(
                    style: const ButtonStyle(
                      minimumSize: WidgetStatePropertyAll(Size(0, 36)),
                    ),
                    segments: const [
                      ButtonSegment(
                        value: RecurringFrequency.monthly,
                        label: Text('每月自动续费'),
                      ),
                      ButtonSegment(
                        value: RecurringFrequency.yearly,
                        label: Text('每年自动续费'),
                      ),
                    ],
                    selected: {_recurringFrequency},
                    onSelectionChanged: (set) =>
                        setState(() => _recurringFrequency = set.first),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 开启自动续费后，把下方的周期选择滚入可视区（键盘弹出时它通常落在屏幕外）。
  void _revealRecurringSection() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _recurringSectionKey.currentContext;
      if (target == null || !mounted) return;
      Scrollable.ensureVisible(
        target,
        alignment: 0.15,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Widget _buildNameAndRemarkSection(List<PresetItem> presets, bool isDark) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Preset chips title
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '选择或输入名称',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isDark
                      ? AppColors.textSecondaryDark
                      : AppColors.of(context).textSecondary,
                ),
              ),
              if (_selectedCategory != null)
                Semantics(
                  button: true,
                  label: '管理预设名称',
                  excludeSemantics: true,
                  onTap: () => _openCategoryDetail(_selectedCategory!),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _openCategoryDetail(_selectedCategory!),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 10, 4, 10),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.add_circle_outline_rounded,
                              size: 14,
                              color: isDark
                                  ? AppColors.textSecondaryDark
                                  : AppColors.of(context).textSecondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '管理预设',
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
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),

          // Preset Chips Animated Wrap
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Wrap(
              key: ValueKey(_selectedCategory?.id ?? 'none'),
              spacing: 8,
              runSpacing: 8,
              children: [
                ...presets.map((item) {
                  final isSelected = _nameController.text == item.name;
                  return ChoiceChip(
                    label: Text(item.name),
                    selected: isSelected,
                    onSelected: (_) => _onPresetChipTapped(item),
                    selectedColor: scheme.primary,
                    labelStyle: TextStyle(
                      fontSize: 13,
                      color: isSelected
                          ? scheme.onPrimary
                          : (isDark
                                ? AppColors.textPrimaryDark
                                : AppColors.of(context).textPrimary),
                      fontWeight: isSelected
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                    backgroundColor: isDark
                        ? AppColors.surfaceMutedDark
                        : AppColors.surfaceMutedLight,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: isSelected
                          ? BorderSide(
                              color: scheme.onPrimary.withValues(alpha: 0.45),
                              width: 1,
                            )
                          : BorderSide.none,
                    ),
                    showCheckmark: isSelected,
                    checkmarkColor: scheme.onPrimary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                  );
                }),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Custom Name Input Field
          TextField(
            controller: _nameController,
            focusNode: _nameFocusNode,
            textInputAction: TextInputAction.next,
            onChanged: (text) {
              setState(() => _isCustomNameActive = true);
            },
            onSubmitted: (_) {
              _remarkFocusNode.requestFocus();
            },
            decoration: InputDecoration(
              isDense: true,
              labelText: '名称',
              hintText: '自定义名称 (如：生椰拿铁 / 打车回学校)',
              hintStyle: TextStyle(
                fontSize: 13,
                color: isDark
                    ? AppColors.textTertiaryDark
                    : AppColors.of(context).textTertiary,
              ),
              prefixIcon: const Icon(Icons.edit_outlined, size: 18),
              suffixIcon: _nameController.text.isNotEmpty
                  ? IconButton(
                      tooltip: '清空名称',
                      icon: const Icon(Icons.clear, size: 16),
                      onPressed: () {
                        setState(() {
                          _nameController.clear();
                        });
                      },
                    )
                  : null,
              filled: true,
              fillColor: isDark
                  ? AppColors.surfaceMutedDark
                  : AppColors.surfaceMutedLight,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Optional Remark Input Field
          TextField(
            controller: _remarkController,
            focusNode: _remarkFocusNode,
            textInputAction: TextInputAction.done,
            onChanged: (text) {
              setState(() {});
            },
            onSubmitted: (_) {
              FocusScope.of(context).unfocus();
              _keyboardFocusNode.requestFocus();
            },
            decoration: InputDecoration(
              isDense: true,
              labelText: '备注',
              hintText: '添加备注 (选填)...',
              hintStyle: TextStyle(
                fontSize: 13,
                color: isDark
                    ? AppColors.textTertiaryDark
                    : AppColors.of(context).textTertiary,
              ),
              prefixIcon: const Icon(Icons.notes_rounded, size: 18),
              suffixIcon: _remarkController.text.isNotEmpty
                  ? IconButton(
                      tooltip: '清空备注',
                      icon: const Icon(Icons.clear, size: 16),
                      onPressed: () {
                        setState(() {
                          _remarkController.clear();
                        });
                      },
                    )
                  : null,
              filled: true,
              fillColor: isDark
                  ? AppColors.surfaceMutedDark
                  : AppColors.surfaceMutedLight,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
