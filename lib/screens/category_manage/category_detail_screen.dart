import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/category.dart';
import '../../models/preset_item.dart';
import '../../providers/category_provider.dart';
import '../../theme/app_colors.dart';
import '../../widgets/category_icon_widget.dart';
import 'edit_category_dialog.dart';

class CategoryDetailScreen extends StatefulWidget {
  final Category category;

  const CategoryDetailScreen({super.key, required this.category});

  @override
  State<CategoryDetailScreen> createState() => _CategoryDetailScreenState();
}

class _CategoryDetailScreenState extends State<CategoryDetailScreen> {
  final TextEditingController _newPresetController = TextEditingController();

  @override
  void dispose() {
    _newPresetController.dispose();
    super.dispose();
  }

  void _showAddPresetDialog(BuildContext context, CategoryProvider provider) {
    _newPresetController.clear();
    // 状态对象必须建在 builder 外：每次重建都新建的话，错误提示一帧都活不过。
    final st = _PresetDialogState();
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: const Text('添加预设名称'),
            content: TextField(
              controller: _newPresetController,
              autofocus: true,
              onChanged: (_) {
                if (st.error != null) setDialogState(() => st.error = null);
              },
              decoration: InputDecoration(
                labelText: '预设名称',
                hintText: '如：下午茶、加油费、房租',
                errorText: st.error,
                errorMaxLines: 2,
                border: const OutlineInputBorder(),
              ),
            ),
            actions: [
              TextButton(
                onPressed: st.saving ? null : () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: st.saving
                    ? null
                    : () async {
                        final name = _newPresetController.text.trim();
                        if (name.isEmpty) {
                          setDialogState(() => st.error = '请输入预设名称');
                          return;
                        }
                        if (name.length > 10) {
                          setDialogState(() => st.error = '名称最多 10 个字');
                          return;
                        }
                        final duplicated = provider
                            .getPresetsForCategory(widget.category.id)
                            .any((p) => p.name == name);
                        if (duplicated) {
                          setDialogState(() => st.error = '该分类下已有同名预设');
                          return;
                        }
                        setDialogState(() => st.saving = true);
                        try {
                          await provider.addPresetItem(
                            categoryId: widget.category.id,
                            name: name,
                          );
                        } catch (e) {
                          debugPrint('添加预设失败: $e');
                          if (ctx.mounted) {
                            setDialogState(() {
                              st.saving = false;
                              st.error = '添加失败，请重试';
                            });
                          }
                          return;
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                child: st.saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('添加'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// 删除预设后给出 4 秒「撤销」窗口：这是高频误触的位置，且删除不可逆。
  Future<void> _deletePresetWithUndo(
    BuildContext context,
    CategoryProvider provider,
    String categoryId,
    PresetItem item,
  ) async {
    try {
      await provider.deletePresetItem(categoryId, item.id);
    } catch (e) {
      debugPrint('删除预设失败: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('删除失败，请重试')));
      }
      return;
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已删除「${item.name}」'),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () => provider.restorePresetItem(item),
          ),
        ),
      );
  }

  Future<void> _showEditPresetDialog(
    BuildContext context,
    CategoryProvider provider,
    PresetItem item,
  ) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => _EditPresetNameDialog(
        initialName: item.name,
        onSave: (name) async {
          if (name.isEmpty) return '请输入预设名称';
          if (name.length > 10) return '名称最多 10 个字';
          final duplicated = provider
              .getPresetsForCategory(widget.category.id)
              .any((p) => p.id != item.id && p.name == name);
          if (duplicated) return '该分类下已有同名预设';
          try {
            await provider.updatePresetItem(item.copyWith(name: name));
            return null;
          } catch (e) {
            debugPrint('修改预设失败: $e');
            return '保存失败，请重试';
          }
        },
      ),
    );
  }

  void _confirmDeleteCategory(BuildContext context, CategoryProvider provider) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除分类 "${widget.category.name}"？'),
        content: const Text('删除该分类将同时移除其下的所有预设名称。历史记账数据仍会保留原分类文字。'),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.of(ctx).expenseFill,
              foregroundColor: AppColors.of(ctx).onExpenseFill,
            ),
            onPressed: () async {
              try {
                await provider.deleteCategory(widget.category.id);
                if (ctx.mounted) {
                  Navigator.pop(ctx); // Close dialog
                  Navigator.pop(context); // Close detail screen
                }
              } catch (e) {
                debugPrint('删除分类失败: $e');
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('删除分类失败，请重试')));
                }
              }
            },
            child: const Text('确认删除'),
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
    final currentCat =
        catProvider.getCategoryById(widget.category.id) ?? widget.category;
    final presets = catProvider.getPresetsForCategory(currentCat.id);

    return Scaffold(
      appBar: AppBar(
        title: Text(currentCat.name),
        actions: [
          IconButton(
            tooltip: '编辑分类属性',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () {
              EditCategoryDialog.show(
                context,
                defaultType: currentCat.type,
                category: currentCat,
              );
            },
          ),
          IconButton(
            tooltip: '删除分类',
            icon: Icon(
              Icons.delete_outline_rounded,
              color: AppColors.of(context).expense,
            ),
            onPressed: () => _confirmDeleteCategory(context, catProvider),
          ),
        ],
      ),
      body: Column(
        children: [
          // Category Banner Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            decoration: BoxDecoration(
              color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark ? AppColors.borderDark : AppColors.borderLight,
                width: 1,
              ),
            ),
            child: Row(
              children: [
                CategoryIconWidget(
                  iconKey: currentCat.iconKey,
                  color: currentCat.color,
                  size: 48,
                  iconSize: 24,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        currentCat.name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${currentCat.type.displayName} · ${presets.length} 个预设名称',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _showAddPresetDialog(context, catProvider),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('加名称'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 44),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '预设名称列表 (可拖拽排序)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? AppColors.textSecondaryDark
                        : AppColors.of(context).textSecondary,
                  ),
                ),
                Text(
                  '长按可拖动排序',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark
                        ? AppColors.textTertiaryDark
                        : AppColors.of(context).textTertiary,
                  ),
                ),
              ],
            ),
          ),

          // Reorderable Preset List
          Expanded(
            child: presets.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.label_off_outlined,
                          size: 40,
                          color: AppColors.of(context).textTertiary,
                        ),
                        const SizedBox(height: 12),
                        const Text('暂无预设名称'),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () =>
                              _showAddPresetDialog(context, catProvider),
                          child: const Text('立即添加'),
                        ),
                      ],
                    ),
                  )
                : ReorderableListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    itemCount: presets.length,
                    onReorderItem: (oldIndex, newIndex) {
                      HapticFeedback.selectionClick();
                      catProvider.reorderPresetItems(
                        currentCat.id,
                        oldIndex,
                        newIndex,
                      );
                    },
                    itemBuilder: (context, index) {
                      final item = presets[index];
                      return Container(
                        key: ValueKey(item.id),
                        margin: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: isDark
                              ? AppColors.surfaceDark
                              : AppColors.surfaceLight,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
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
                              vertical: 2,
                            ),
                            leading: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: currentCat.color.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Center(
                                child: Text(
                                  '${index + 1}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.categoryInk(
                                      currentCat.color,
                                      isDark: isDark,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            title: Text(
                              item.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w500,
                                fontSize: 15,
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: '编辑预设名称',
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 44,
                                  ),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                  ),
                                  onPressed: () => _showEditPresetDialog(
                                    context,
                                    catProvider,
                                    item,
                                  ),
                                ),
                                IconButton(
                                  tooltip: '删除预设名称',
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 44,
                                  ),
                                  icon: Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                    color: AppColors.of(context).expense,
                                  ),
                                  onPressed: () => _deletePresetWithUndo(
                                    context,
                                    catProvider,
                                    currentCat.id,
                                    item,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.drag_handle_rounded,
                                  size: 20,
                                  color: AppColors.of(context).textTertiary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// 添加预设弹层的临时状态（放在对象上，避免闭包里的布尔值被流分析当作常量）。
class _PresetDialogState {
  String? error;
  bool saving = false;
}

/// 修改预设名称弹窗：自持 TextEditingController 生命周期，避免弹窗退场动画期间提前 dispose。
class _EditPresetNameDialog extends StatefulWidget {
  const _EditPresetNameDialog({
    required this.initialName,
    required this.onSave,
  });

  final String initialName;
  final Future<String?> Function(String name) onSave;

  @override
  State<_EditPresetNameDialog> createState() => _EditPresetNameDialogState();
}

class _EditPresetNameDialogState extends State<_EditPresetNameDialog> {
  late final TextEditingController _controller;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSave(_controller.text.trim());
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _saving = false;
        _error = error;
      });
      return;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('修改预设名称'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: '预设名称',
          errorText: _error,
          errorMaxLines: 2,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('保存'),
        ),
      ],
    );
  }
}
