import 'package:flutter/services.dart';

/// 金额输入格式化：只允许数字和一个小数点，最多 [maxDecimalDigits] 位小数。
///
/// 与 `FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))` 不同，
/// 非法输入（第三位小数、第二个小数点、非数字）只会被忽略并保留原内容，
/// 不会因为整串不再匹配而清空输入框。
class DecimalInputFormatter extends TextInputFormatter {
  const DecimalInputFormatter({this.maxDecimalDigits = 2});

  final int maxDecimalDigits;

  static final RegExp _pattern = RegExp(r'^\d*\.?\d*$');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.isEmpty) return newValue;
    if (!_pattern.hasMatch(text)) return oldValue;
    final dotIndex = text.indexOf('.');
    if (dotIndex >= 0 && text.length - dotIndex - 1 > maxDecimalDigits) {
      return oldValue;
    }
    return newValue;
  }
}
