import 'package:uuid/uuid.dart';

import '../data/database_helper.dart';
import '../models/recurring_rule.dart';
import '../models/transaction_record.dart';

/// 一次到期扣款的处理结果（已自动记录一笔）。
class RecurringCharge {
  final RecurringRule rule;
  final DateTime date;

  const RecurringCharge({required this.rule, required this.date});

  String get ruleName => rule.name;
}

/// 自动续费引擎：计算扣款日期，并在到期时自动记账。
///
/// 应用离线运行，不会发起真实扣款；「自动扣款」表现为打开应用时
/// 为每一笔到期扣款自动生成一条记账记录。长时间未打开应用时，
/// 下次打开会一次性补记所有漏掉的到期扣款。
class RecurringRuleEngine {
  RecurringRuleEngine._();

  /// 自动生成的记录在 transactions.externalId 中的前缀。
  static const String externalIdPrefix = 'recurring:';

  /// 补记历史到期扣款时使用的记录时间（小时），当天到期则使用实际时间。
  static const int backfillHour = 9;

  /// 去掉时间部分，仅保留本地日期。
  static DateTime dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

  /// 规则在 [year] 年 [month] 月的扣款日期（本地日期 00:00）。
  /// 扣款日超过当月天数时取当月最后一天。
  static DateTime occurrenceDate(
    RecurringRule rule, {
    required int year,
    required int month,
  }) {
    final day = rule.dayOfMonth.clamp(1, daysInMonth(year, month));
    return DateTime(year, month, day);
  }

  /// 严格晚于 [after]（可为空）且不晚于 [until] 的全部扣款日期，升序。
  /// 早于规则生效日期的扣款不包含在内。
  static List<DateTime> dueDates(
    RecurringRule rule, {
    DateTime? after,
    required DateTime until,
  }) {
    final start = dateOnly(rule.startDate);
    final end = dateOnly(until);
    final cursor = after == null ? null : dateOnly(after);
    final dates = <DateTime>[];

    // 调用方保证 date 不晚于 end；此处过滤掉生效日期之前与游标之前的日期
    void addIfDue(DateTime date) {
      if (date.isBefore(start)) return;
      if (cursor == null || date.isAfter(cursor)) dates.add(date);
    }

    if (rule.frequency == RecurringFrequency.monthly) {
      var year = start.year;
      var month = start.month;
      while (true) {
        final date = occurrenceDate(rule, year: year, month: month);
        if (date.isAfter(end)) break;
        addIfDue(date);
        month++;
        if (month > 12) {
          month = 1;
          year++;
        }
      }
    } else {
      for (var year = start.year; year <= end.year; year++) {
        final date = occurrenceDate(
          rule,
          year: year,
          month: rule.monthOfYear.clamp(1, 12),
        );
        if (date.isAfter(end)) break;
        addIfDue(date);
      }
    }
    return dates;
  }

  /// 下一笔扣款日期：严格晚于「今天」与最近已处理日期，且不早于生效日期。
  /// 若规则早已过期（无后续扣款）则返回 null，实际不会发生。
  static DateTime? nextChargeDate(
    RecurringRule rule, {
    required DateTime today,
  }) {
    var after = dateOnly(today);
    final lastCharged = rule.lastChargedAt;
    if (lastCharged != null && dateOnly(lastCharged).isAfter(after)) {
      after = dateOnly(lastCharged);
    }
    final dayBeforeStart = DateTime(
      rule.startDate.year,
      rule.startDate.month,
      rule.startDate.day - 1,
    );
    if (dayBeforeStart.isAfter(after)) after = dayBeforeStart;

    final farFuture = DateTime(after.year + 2, 12, 31);
    final dates = dueDates(rule, after: after, until: farFuture);
    return dates.isEmpty ? null : dates.first;
  }

  /// 周期的中文描述，如「每月 1 日」「每月 31 日（月末）」「每年 1 月 1 日」。
  static String describeSchedule(
    RecurringFrequency frequency,
    int dayOfMonth,
    int monthOfYear,
  ) {
    final day = dayOfMonth.clamp(1, 31);
    final isMonthEnd = day == 31;
    if (frequency == RecurringFrequency.monthly) {
      return '每月 $day 日${isMonthEnd ? '（月末）' : ''}';
    }
    return '每年 ${monthOfYear.clamp(1, 12)} 月 $day 日${isMonthEnd ? '（月末）' : ''}';
  }

  /// 日期的中文展示，如「2027年1月1日」。
  static String formatDate(DateTime date) {
    return '${date.year}年${date.month}月${date.day}日';
  }

  /// 自动生成的记录使用的外部标识，同时作为防重复键。
  static String externalIdFor(RecurringRule rule, DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$externalIdPrefix${rule.id}:$y-$m-$d';
  }

  /// 处理所有启用规则的到期扣款，返回本次新记录的扣款列表。
  static Future<List<RecurringCharge>> processDueRules({DateTime? now}) async {
    final db = DatabaseHelper.instance;
    final rules = await db.getAllRecurringRules(enabledOnly: true);
    final charges = <RecurringCharge>[];
    for (final rule in rules) {
      charges.addAll(await processRule(rule, now: now));
    }
    return charges;
  }

  /// 处理单条规则的到期扣款：为每笔尚未记录的到期扣款生成一条记账记录，
  /// 并把规则的游标推进到最近一次已处理的日期。
  static Future<List<RecurringCharge>> processRule(
    RecurringRule rule, {
    DateTime? now,
  }) async {
    if (!rule.isEnabled) return const [];
    final db = DatabaseHelper.instance;
    final current = now ?? DateTime.now();
    final today = dateOnly(current);
    final dates = dueDates(rule, after: rule.lastChargedAt, until: today);
    final charges = <RecurringCharge>[];

    for (final date in dates) {
      final externalId = externalIdFor(rule, date);
      final exists = await db.hasTransactionWithExternalId(externalId);
      if (!exists) {
        final isToday = date == today;
        final record = TransactionRecord(
          id: 'tx_${const Uuid().v4()}',
          amount: rule.amount,
          type: rule.type,
          categoryId: rule.categoryId,
          categoryName: rule.categoryName,
          name: rule.name,
          dateTime: isToday
              ? current
              : DateTime(date.year, date.month, date.day, backfillHour),
          remark: rule.remark,
          externalId: externalId,
        );
        await db.insertTransaction(record);
        charges.add(RecurringCharge(rule: rule, date: date));
      }
    }

    if (dates.isNotEmpty) {
      await db.updateRecurringRuleLastChargedAt(rule.id, dates.last);
    }
    return charges;
  }
}
