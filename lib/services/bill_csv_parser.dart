import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart';

import '../models/bill_import_item.dart';
import '../models/category.dart';

enum _BillCsvFormat { wechat, alipayModern, alipayLegacy }

class _DecodedCsvText {
  final String text;
  final String encoding;

  const _DecodedCsvText(this.text, this.encoding);
}

class _CsvLineRecord {
  final int startLine;
  final List<String> fields;

  const _CsvLineRecord(this.startLine, this.fields);
}

class _HeaderMatch {
  final int recordIndex;
  final _BillCsvFormat format;
  final Map<String, int> columnIndex;

  const _HeaderMatch({
    required this.recordIndex,
    required this.format,
    required this.columnIndex,
  });
}

/// 微信支付 / 支付宝账单 CSV 纯本地解析器。
///
/// 支持：
/// - 微信支付账单 CSV（UTF-8 / UTF-8 BOM / GBK）
/// - 支付宝新版账单 CSV（`交易时间,交易分类,交易对方,...`，GBK / UTF-8）
/// - 支付宝旧版网页导出 CSV（`交易号,商家订单号,交易创建时间,付款时间,...`，GBK / UTF-8）
class BillCsvParser {
  static final RegExp _dateTimePattern = RegExp(
    r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?:[T\s]+(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?$',
  );

  static const Set<String> _failedStatuses = {
    '交易关闭',
    '支付失败',
    '付款失败',
    '交易失败',
    '已取消',
    '已撤销',
    '未付款',
    '等待付款',
    '等待买家付款',
    '退款失败',
    '已关闭',
    '对方已退还',
  };

  /// 从文件原始字节解析（自动探测 UTF-8 / UTF-16 / GBK 编码）
  static BillParseResult parseBytes(Uint8List bytes) {
    if (bytes.isEmpty) {
      return BillParseResult.error('文件内容为空，请选择有效的微信或支付宝账单 CSV 文件');
    }
    final decoded = _decodeBytes(bytes);
    return parseContent(decoded.text, detectedEncoding: decoded.encoding);
  }

  /// 从已解码文本解析（如从剪贴板粘贴的 CSV 内容）
  static BillParseResult parseContent(
    String rawText, {
    String detectedEncoding = '文本',
  }) {
    final cleanedText = rawText.replaceFirst('\uFEFF', '');
    if (cleanedText.trim().isEmpty) {
      return BillParseResult.error('账单内容为空，请先选择 CSV 文件或粘贴内容');
    }

    final records = _parseCsvRecords(cleanedText);
    if (records.isEmpty) {
      return BillParseResult.error('未读取到有效的 CSV 行数据');
    }

    final headerMatch = _detectHeader(records);
    if (headerMatch == null) {
      return BillParseResult.error(
        '未能识别为微信或支付宝账单 CSV，请确认使用的是官方导出的原始账单文件',
      );
    }

    final source = headerMatch.format == _BillCsvFormat.wechat
        ? BillSource.wechat
        : BillSource.alipay;

    final List<ParsedBillRow> parsedRows = [];
    final List<SkippedBillRow> skippedRows = [];

    for (int i = headerMatch.recordIndex + 1; i < records.length; i++) {
      final rec = records[i];
      if (_isEmptyOrSeparatorRow(rec.fields)) {
        continue;
      }

      final outcome = _parseDataRow(
        rec: rec,
        format: headerMatch.format,
        colIdx: headerMatch.columnIndex,
        source: source,
      );

      if (outcome.row != null) {
        parsedRows.add(outcome.row!);
      } else if (outcome.skipped != null) {
        skippedRows.add(outcome.skipped!);
      }
      // 若 row 与 skipped 均为空（例如支付宝旧版尾部统计说明行），静默忽略
    }

    if (parsedRows.isEmpty && skippedRows.isEmpty) {
      return BillParseResult.error('账单表头已识别，但未找到任何交易明细记录');
    }

    return BillParseResult(
      isSuccess: true,
      source: source,
      detectedEncoding: detectedEncoding,
      rows: parsedRows,
      skippedRows: skippedRows,
    );
  }

  /// 自动识别字节编码：UTF-8 BOM → UTF-16 BOM → 严格 UTF-8 → GBK/GB18030 → 容错 UTF-8
  static _DecodedCsvText _decodeBytes(Uint8List bytes) {
    // 1. UTF-8 BOM (EF BB BF)
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      try {
        return _DecodedCsvText(
          utf8.decode(bytes.sublist(3), allowMalformed: false),
          'UTF-8 (BOM)',
        );
      } catch (_) {
        // 继续尝试其他编码
      }
    }

    // 2. UTF-16 LE / BE BOM
    if (bytes.length >= 2 &&
        ((bytes[0] == 0xFF && bytes[1] == 0xFE) ||
            (bytes[0] == 0xFE && bytes[1] == 0xFF))) {
      try {
        return _DecodedCsvText(
          const Utf16Codec().decode(bytes),
          'UTF-16',
        );
      } catch (_) {
        // 继续尝试其他编码
      }
    }

    // 3. 严格 UTF-8
    try {
      return _DecodedCsvText(
        utf8.decode(bytes, allowMalformed: false),
        'UTF-8',
      );
    } catch (_) {
      // 支付宝账单常见为 GBK/GB18030，严格 UTF-8 失败后转 GBK 解码
    }

    // 4. GBK / GB2312 / CP936
    try {
      return _DecodedCsvText(gbk.decode(bytes), 'GBK');
    } catch (_) {
      // 5. 最终兜底
      return _DecodedCsvText(
        utf8.decode(bytes, allowMalformed: true),
        'UTF-8 (容错)',
      );
    }
  }

  /// 完整 RFC 4180 CSV 解析器：正确处理引号、引号内逗号、引号内换行及双引号转义 `""`
  static List<_CsvLineRecord> _parseCsvRecords(String input) {
    final List<_CsvLineRecord> records = [];
    final List<String> currentFields = [];
    final StringBuffer currentField = StringBuffer();

    bool inQuotes = false;
    int lineNumber = 1;
    int recordStartLine = 1;
    bool hasContentInRecord = false;

    for (int i = 0; i < input.length; i++) {
      final char = input[i];

      if (inQuotes) {
        if (char == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            currentField.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          if (char == '\n') {
            lineNumber++;
          } else if (char == '\r') {
            if (i + 1 < input.length && input[i + 1] == '\n') {
              i++;
            }
            lineNumber++;
            currentField.write('\n');
            continue;
          }
          currentField.write(char);
        }
      } else {
        if (char == '"' && currentField.isEmpty) {
          inQuotes = true;
          hasContentInRecord = true;
        } else if (char == ',') {
          currentFields.add(_cleanCell(currentField.toString()));
          currentField.clear();
          hasContentInRecord = true;
        } else if (char == '\r' || char == '\n') {
          if (char == '\r' && i + 1 < input.length && input[i + 1] == '\n') {
            i++;
          }
          if (hasContentInRecord || currentField.isNotEmpty) {
            currentFields.add(_cleanCell(currentField.toString()));
            records.add(_CsvLineRecord(recordStartLine, List.of(currentFields)));
          }
          currentFields.clear();
          currentField.clear();
          hasContentInRecord = false;
          lineNumber++;
          recordStartLine = lineNumber;
        } else {
          currentField.write(char);
          hasContentInRecord = true;
        }
      }
    }

    if (hasContentInRecord || currentField.isNotEmpty) {
      currentFields.add(_cleanCell(currentField.toString()));
      records.add(_CsvLineRecord(recordStartLine, List.of(currentFields)));
    }

    return records;
  }

  static String _cleanCell(String raw) {
    return raw
        .replaceAll('\uFEFF', '')
        .replaceAll('\t', '')
        .trim();
  }

  static String _normalizeHeaderName(String raw) {
    return _cleanCell(raw)
        .replaceAll('（', '(')
        .replaceAll('）', ')')
        .replaceAll(' ', '');
  }

  static _HeaderMatch? _detectHeader(List<_CsvLineRecord> records) {
    for (int i = 0; i < records.length; i++) {
      final fields = records[i].fields;
      if (fields.length < 5) continue;

      final Map<String, int> colIdx = {};
      for (int c = 0; c < fields.length; c++) {
        final norm = _normalizeHeaderName(fields[c]);
        if (norm.isNotEmpty && !colIdx.containsKey(norm)) {
          colIdx[norm] = c;
        }
      }

      // 1. 支付宝旧版（网页导出）
      if (colIdx.containsKey('交易号') &&
          (colIdx.containsKey('付款时间') || colIdx.containsKey('交易创建时间')) &&
          colIdx.containsKey('交易对方') &&
          (colIdx.containsKey('金额(元)') || colIdx.containsKey('金额'))) {
        return _HeaderMatch(
          recordIndex: i,
          format: _BillCsvFormat.alipayLegacy,
          columnIndex: colIdx,
        );
      }

      // 2. 支付宝新版（App 导出）
      final hasAlipayModernSignature =
          colIdx.containsKey('交易分类') ||
          colIdx.containsKey('交易订单号') ||
          colIdx.containsKey('商品说明') ||
          colIdx.containsKey('对方账号');

      if (colIdx.containsKey('交易时间') &&
          colIdx.containsKey('交易对方') &&
          (colIdx.containsKey('金额') || colIdx.containsKey('金额(元)')) &&
          (colIdx.containsKey('收/支') || colIdx.containsKey('收支')) &&
          hasAlipayModernSignature) {
        return _HeaderMatch(
          recordIndex: i,
          format: _BillCsvFormat.alipayModern,
          columnIndex: colIdx,
        );
      }

      // 3. 微信支付账单
      if (colIdx.containsKey('交易时间') &&
          colIdx.containsKey('交易对方') &&
          (colIdx.containsKey('金额(元)') || colIdx.containsKey('金额')) &&
          (colIdx.containsKey('收/支') || colIdx.containsKey('收支')) &&
          (colIdx.containsKey('商品') || colIdx.containsKey('交易类型'))) {
        return _HeaderMatch(
          recordIndex: i,
          format: _BillCsvFormat.wechat,
          columnIndex: colIdx,
        );
      }
    }

    return null;
  }

  static bool _isEmptyOrSeparatorRow(List<String> fields) {
    final nonEmpty = fields.where((f) => f.isNotEmpty).toList();
    if (nonEmpty.isEmpty) return true;
    if (nonEmpty.length == 1 && RegExp(r'^[-=_*]{4,}').hasMatch(nonEmpty[0])) {
      return true;
    }
    return false;
  }

  static String _getCol(
    List<String> fields,
    Map<String, int> colIdx,
    List<String> candidateHeaders,
  ) {
    for (final h in candidateHeaders) {
      final idx = colIdx[h];
      if (idx != null && idx >= 0 && idx < fields.length) {
        return fields[idx];
      }
    }
    return '';
  }

  static ({ParsedBillRow? row, SkippedBillRow? skipped}) _parseDataRow({
    required _CsvLineRecord rec,
    required _BillCsvFormat format,
    required Map<String, int> colIdx,
    required BillSource source,
  }) {
    final fields = rec.fields;

    // 1. 提取时间（支付宝旧版优先付款时间，缺省用交易创建时间）
    final String timeStr;
    if (format == _BillCsvFormat.alipayLegacy) {
      final payTime = _getCol(fields, colIdx, const ['付款时间']);
      timeStr = payTime.isNotEmpty
          ? payTime
          : _getCol(fields, colIdx, const ['交易创建时间', '最近修改时间']);
    } else {
      timeStr = _getCol(fields, colIdx, const ['交易时间']);
    }

    final dateTime = parseDateTime(timeStr);
    if (dateTime == null) {
      // 尾部汇总行/说明行（没有合法日期时间）静默忽略，不计入异常跳过
      return (row: null, skipped: null);
    }

    final counterparty = _getCol(fields, colIdx, const ['交易对方']);
    final goods = _getCol(fields, colIdx, const ['商品说明', '商品名称', '商品']);
    final platformCategory = _getCol(
      fields,
      colIdx,
      const ['交易分类', '交易类型', '类型'],
    );
    final paymentMethod = _getCol(
      fields,
      colIdx,
      const ['支付方式', '收/付款方式', '收付款方式'],
    );
    final statusText = _getCol(fields, colIdx, const ['当前状态', '交易状态']);
    final directionRaw = _getCol(fields, colIdx, const ['收/支', '收支']);
    final fundStatus = _getCol(fields, colIdx, const ['资金状态']);
    final amountRaw = _getCol(fields, colIdx, const ['金额(元)', '金额']);
    final rawOrderId = _cleanOrderId(
      _getCol(fields, colIdx, const ['交易单号', '交易订单号', '交易号']),
    );
    final rawRemark = _getCol(fields, colIdx, const ['备注']);

    final summary = _buildSkipSummary(counterparty, goods, amountRaw);

    // 2. 过滤支付宝旧版「资金转移」
    if (fundStatus == '资金转移') {
      return (
        row: null,
        skipped: SkippedBillRow(
          lineNumber: rec.startLine,
          reason: '不计收支',
          summary: summary,
        ),
      );
    }

    // 3. 解析收支方向
    final CategoryType? type;
    if (directionRaw == '支出') {
      type = CategoryType.expense;
    } else if (directionRaw == '收入') {
      type = CategoryType.income;
    } else if (format == _BillCsvFormat.alipayLegacy && directionRaw.isEmpty) {
      if (fundStatus == '已支出') {
        type = CategoryType.expense;
      } else if (fundStatus == '已收入') {
        type = CategoryType.income;
      } else {
        type = null;
      }
    } else {
      type = null;
    }

    if (type == null) {
      return (
        row: null,
        skipped: SkippedBillRow(
          lineNumber: rec.startLine,
          reason: '不计收支',
          summary: summary,
        ),
      );
    }

    // 4. 过滤明确关闭/失败的交易状态
    if (_isFailedStatus(statusText)) {
      return (
        row: null,
        skipped: SkippedBillRow(
          lineNumber: rec.startLine,
          reason: '交易未成功',
          summary: summary,
        ),
      );
    }

    // 5. 解析金额
    final amount = parseAmount(amountRaw);
    if (amount == null || amount <= 0) {
      return (
        row: null,
        skipped: SkippedBillRow(
          lineNumber: rec.startLine,
          reason: '金额无效',
          summary: summary,
        ),
      );
    }

    final isFullRefund = statusText.contains('全额退款');

    // 6. 构建确定性唯一标识（优先使用平台单号）
    final externalId = rawOrderId.isNotEmpty
        ? '${source.name}:$rawOrderId'
        : '${source.name}_fp:${dateTime.millisecondsSinceEpoch}:${type.name}:${amount.toStringAsFixed(2)}:$counterparty:$goods';

    return (
      row: ParsedBillRow(
        lineNumber: rec.startLine,
        source: source,
        dateTime: dateTime,
        type: type,
        amount: amount,
        counterparty: counterparty,
        goods: goods,
        platformCategory: platformCategory,
        paymentMethod: paymentMethod,
        statusText: statusText,
        externalId: externalId,
        rawOrderId: rawOrderId,
        rawRemark: rawRemark,
        isFullRefund: isFullRefund,
      ),
      skipped: null,
    );
  }

  static bool _isFailedStatus(String status) {
    final s = status.trim();
    if (s.isEmpty) return false;
    if (_failedStatuses.contains(s)) return true;
    return s.contains('交易关闭') || s.contains('支付失败') || s.contains('付款失败');
  }

  static String _cleanOrderId(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty || cleaned == '/' || cleaned == '-') return '';
    return cleaned;
  }

  static String _buildSkipSummary(
    String counterparty,
    String goods,
    String amountRaw,
  ) {
    final title = counterparty.isNotEmpty && counterparty != '/'
        ? counterparty
        : (goods.isNotEmpty && goods != '/' ? goods : '未知交易');
    final amt = amountRaw.isNotEmpty ? ' ($amountRaw)' : '';
    return '$title$amt';
  }

  /// 解析多种常见日期时间格式（不依赖系统 locale）
  static DateTime? parseDateTime(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final match = _dateTimePattern.firstMatch(s);
    if (match == null) return null;

    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    final hour = match.group(4) != null ? int.tryParse(match.group(4)!) : 0;
    final minute = match.group(5) != null ? int.tryParse(match.group(5)!) : 0;
    final second = match.group(6) != null ? int.tryParse(match.group(6)!) : 0;

    if (year == null ||
        month == null ||
        day == null ||
        hour == null ||
        minute == null ||
        second == null) {
      return null;
    }
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59 || second < 0 || second > 59) {
      return null;
    }

    return DateTime(year, month, day, hour, minute, second);
  }

  /// 清洗并解析金额（剥离 ¥ / ￥ / 元 / 逗号 / 正负号 / 空白）
  static double? parseAmount(String raw) {
    final cleaned = raw
        .replaceAll('¥', '')
        .replaceAll('￥', '')
        .replaceAll('元', '')
        .replaceAll(',', '')
        .replaceAll(' ', '')
        .trim();
    if (cleaned.isEmpty) return null;
    final value = double.tryParse(cleaned);
    if (value == null || value.isNaN || value.isInfinite) return null;
    final absVal = value.abs();
    return (absVal * 100).round() / 100;
  }
}
