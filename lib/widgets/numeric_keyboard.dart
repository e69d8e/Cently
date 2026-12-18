import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import '../utils/currency_format.dart';

class NumericKeyboard extends StatelessWidget {
  final String amountText;
  final ValueChanged<String> onChanged;
  final VoidCallback onSave;
  final VoidCallback? onSaveAndContinue;

  /// 强调色的前景取值：用于 +/− 按钮的文字与描边、再记一笔等文字。
  final Color accentColor;

  /// 「完成」键的底色；缺省沿用 [accentColor]。
  ///
  /// 调用方应传主题适配后的实心填充色（见 [AppPalette.incomeFill]），
  /// 因为直接把强调色铺成底色时，其上的白字对比度可能不足。
  final Color? accentFillColor;

  /// 「完成」键底色之上的文字色，与 [accentFillColor] 配套；缺省为白色。
  final Color? onAccentFillColor;
  final bool isEditing;
  final bool isInitialState;

  const NumericKeyboard({
    super.key,
    required this.amountText,
    required this.onChanged,
    required this.onSave,
    this.onSaveAndContinue,
    this.accentColor = AppColors.primary,
    this.accentFillColor,
    this.onAccentFillColor,
    this.isEditing = false,
    this.isInitialState = false,
  });

  /// 无障碍读屏用的按键名称：图标和符号本身读不出含义。
  static const Map<String, String> _semanticLabels = {
    '⌫': '退格',
    '+': '加',
    '-': '减',
    '.': '小数点',
  };

  void _onKeyPress(String key) {
    HapticFeedback.lightImpact();
    final updated = CurrencyFormat.processKeyInput(
      currentExpression: amountText,
      key: key,
      isInitialState: isInitialState,
    );
    onChanged(updated);
  }

  void _clearAll() => onChanged('0');

  void _onBackspaceLongPress() {
    HapticFeedback.mediumImpact();
    _clearAll();
  }

  void _onDone() {
    final clean = amountText.replaceAll(',', '');
    if (CurrencyFormat.hasPendingCalculation(clean)) {
      final res = CurrencyFormat.parseExpression(clean);
      onChanged(CurrencyFormat.formatRaw(res));
    }
    onSave();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final isDark = palette.isDark;
    final keyBg = palette.surface;
    final keyBorder = palette.border;
    final textColor = palette.textPrimary;
    final actionBg = palette.surfaceMuted;

    final doneFill = accentFillColor ?? accentColor;
    final doneText = onAccentFillColor ?? Colors.white;

    final isPlusActive = amountText.endsWith('+');
    final isMinusActive = amountText.endsWith('-');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: palette.surfaceMuted,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _buildKey('1', keyBg, keyBorder, textColor),
                _buildKey('2', keyBg, keyBorder, textColor),
                _buildKey('3', keyBg, keyBorder, textColor),
                _buildKey(
                  '+',
                  isPlusActive
                      ? accentColor.withValues(alpha: isDark ? 0.3 : 0.15)
                      : keyBg,
                  isPlusActive ? accentColor : keyBorder,
                  accentColor,
                  isSpecial: true,
                ),
              ],
            ),
            Row(
              children: [
                _buildKey('4', keyBg, keyBorder, textColor),
                _buildKey('5', keyBg, keyBorder, textColor),
                _buildKey('6', keyBg, keyBorder, textColor),
                _buildKey(
                  '-',
                  isMinusActive
                      ? accentColor.withValues(alpha: isDark ? 0.3 : 0.15)
                      : keyBg,
                  isMinusActive ? accentColor : keyBorder,
                  accentColor,
                  isSpecial: true,
                ),
              ],
            ),
            Row(
              children: [
                _buildKey('7', keyBg, keyBorder, textColor),
                _buildKey('8', keyBg, keyBorder, textColor),
                _buildKey('9', keyBg, keyBorder, textColor),
                _buildKey('⌫', keyBg, keyBorder, textColor, isSpecial: true),
              ],
            ),
            Row(
              children: [
                _buildKey('.', keyBg, keyBorder, textColor),
                _buildKey('0', keyBg, keyBorder, textColor),
                // 编辑已有记录时没有“再记一笔”，用“清空”占位；
                // 新增模式下若调用方未提供回调，则不渲染这个键，避免出现按了没反应的按钮。
                if (isEditing)
                  _buildActionKey(
                    '清空',
                    actionBg,
                    palette.textSecondary,
                    _clearAll,
                    subtitle: '归零',
                  )
                else if (onSaveAndContinue != null)
                  _buildActionKey(
                    '再记一笔',
                    actionBg,
                    accentColor,
                    onSaveAndContinue!,
                  ),
                _buildActionKey(
                  '完成',
                  doneFill,
                  doneText,
                  _onDone,
                  isPrimary: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKey(
    String label,
    Color bg,
    Color border,
    Color textCol, {
    bool isSpecial = false,
  }) {
    final semanticLabel = _semanticLabels[label] ?? label;
    final isBackspace = label == '⌫';
    return Expanded(
      child: Container(
        height: 52,
        margin: const EdgeInsets.all(4),
        child: Semantics(
          button: true,
          label: semanticLabel,
          hint: isBackspace ? '长按清空金额' : null,
          onTap: () => _onKeyPress(label),
          onLongPress: isBackspace ? _onBackspaceLongPress : null,
          excludeSemantics: true,
          child: Material(
            color: bg,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: border, width: 0.8),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _onKeyPress(label),
              onLongPress: isBackspace ? _onBackspaceLongPress : null,
              child: Center(
                child: isBackspace
                    ? Tooltip(
                        message: '退格，长按清空',
                        child: Icon(
                          Icons.backspace_outlined,
                          size: 20,
                          color: textCol,
                        ),
                      )
                    : Text(
                        label,
                        style: TextStyle(
                          fontSize: isSpecial ? 20 : 22,
                          fontWeight: isSpecial
                              ? FontWeight.w600
                              : FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: textCol,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionKey(
    String label,
    Color bg,
    Color textCol,
    VoidCallback onTap, {
    bool isPrimary = false,
    String? subtitle,
  }) {
    return Expanded(
      child: Container(
        height: 52,
        margin: const EdgeInsets.all(4),
        child: Semantics(
          button: true,
          label: subtitle == null ? label : '$label，$subtitle',
          onTap: onTap,
          excludeSemantics: true,
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                HapticFeedback.mediumImpact();
                onTap();
              },
              child: Center(
                child: subtitle != null
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: textCol,
                            ),
                          ),
                          Text(
                            subtitle,
                            style: TextStyle(
                              fontSize: 11,
                              color: textCol.withValues(alpha: 0.85),
                            ),
                          ),
                        ],
                      )
                    : Text(
                        label,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: textCol,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
