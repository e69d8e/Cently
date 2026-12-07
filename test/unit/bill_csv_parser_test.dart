import 'dart:convert';
import 'dart:typed_data';

import 'package:cently/models/bill_import_item.dart';
import 'package:cently/models/category.dart';
import 'package:cently/services/bill_csv_parser.dart';
import 'package:charset/charset.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BillCsvParser - WeChat CSV', () {
    const sampleWechatCsv = '''微信支付账单明细,,,,,,,,
微信昵称：[分厘测试用户],,,,,,,,
起始时间：[2026-08-01 00:00:00] 终止时间：[2026-08-31 23:59:59],,,,,,,,
导出类型：[全部],,,,,,,,
导出时间：[2026-09-01 10:00:00],,,,,,,,
,,,,,,,,
共7笔记录,,,,,,,,
----------------------微信支付账单明细列表--------------------,,,,,,,,
交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,交易单号,商户单号,备注
2026-08-15 12:30:22,商户消费,美团外卖,"美团订单-黄焖鸡,加饭",支出,¥28.50,零钱,支付成功,4200001001	,20260815001	,"/"
2026-08-16 09:05:10,商户消费,苹果商店,"MacBook 配件",支出,"¥1,280.00",招商银行(1234),支付成功,4200001002	,20260816001	,公司办公
2026-08-17 18:20:00,微信红包,张三,"/",收入,¥88.88,零钱,已存入零钱,4200001003	,20260817001	,生日快乐
2026-08-18 10:00:00,零钱提现,零钱提现,"/",/,¥500.00,零钱,已到账,4200001004	,20260818001	,"/"
2026-08-19 14:10:00,商户消费,某取消商家,"商品A",支出,¥66.00,零钱,交易关闭,4200001005	,20260819001	,"/"
2026-08-20 11:00:00,商户消费,测试退款商家,"退款订单",支出,¥39.90,零钱,已全额退款,4200001006	,20260820001	,"/"
''';

    test('parses UTF-8 BOM WeChat CSV with quoted commas, tabs, and filters', () {
      final bytes = Uint8List.fromList([
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode(sampleWechatCsv),
      ]);

      final result = BillCsvParser.parseBytes(bytes);

      expect(result.isSuccess, true);
      expect(result.source, BillSource.wechat);
      expect(result.detectedEncoding, 'UTF-8 (BOM)');
      expect(result.rows.length, 4);
      expect(result.skippedRows.length, 2);
      expect(result.skippedReasonCounts['不计收支'], 1);
      expect(result.skippedReasonCounts['交易未成功'], 1);

      // 1st row: quoted comma & tab-stripped order id
      final r1 = result.rows[0];
      expect(r1.type, CategoryType.expense);
      expect(r1.amount, 28.50);
      expect(r1.counterparty, '美团外卖');
      expect(r1.goods, '美团订单-黄焖鸡,加饭');
      expect(r1.rawOrderId, '4200001001');
      expect(r1.externalId, 'wechat:4200001001');
      expect(r1.dateTime, DateTime(2026, 8, 15, 12, 30, 22));
      expect(r1.isFullRefund, false);

      // 2nd row: thousand-separator amount
      final r2 = result.rows[1];
      expect(r2.amount, 1280.00);
      expect(r2.rawRemark, '公司办公');

      // 3rd row: income
      final r3 = result.rows[2];
      expect(r3.type, CategoryType.income);
      expect(r3.amount, 88.88);
      expect(r3.counterparty, '张三');

      // 4th row: full refund flagged
      final r4 = result.rows[3];
      expect(r4.isFullRefund, true);
      expect(r4.amount, 39.90);
    });
  });

  group('BillCsvParser - Alipay Modern & Legacy CSV (GBK encoded)', () {
    const sampleAlipayModern = '''------------------------------------------------------------------------------------
支付宝（中国）网络技术有限公司  电子客户回单
姓名：测试用户
支付宝账户：test@example.com
起始时间：[2026-08-01 00:00:00]    终止时间：[2026-08-31 23:59:59]
------------------------------------------------------------------------------------
交易时间,交易分类,交易对方,对方账号,商品说明,收/支,金额,收/付款方式,交易状态,交易订单号,商家订单号,备注,
2026-08-15 08:42:10,交通出行,上海公共交通卡股份有限公司,shdt@alipay.com,地铁乘车,支出,4.00,余额宝,交易成功,202608152200001	,M001	,,
2026-08-15 15:00:00,投资理财,余额宝,yeb@alipay.com,余额宝-收益发放,收入,1.58,余额宝,交易成功,202608152200002	,M002	,,
2026-08-16 10:00:00,信用借还,花呗,hb@alipay.com,花呗主动还款,不计收支,1200.00,招商银行,还款成功,202608162200003	,M003	,,
2026-08-16 12:00:00,餐饮美食,某取消订单,test@a.com,午餐套餐,支出,35.00,花呗,交易关闭,202608162200004	,M004	,,
''';

    test('auto-detects GBK encoding and parses Alipay modern CSV', () {
      final gbkBytes = Uint8List.fromList(gbk.encode(sampleAlipayModern));
      final result = BillCsvParser.parseBytes(gbkBytes);

      expect(result.isSuccess, true);
      expect(result.source, BillSource.alipay);
      expect(result.detectedEncoding, 'GBK');
      expect(result.rows.length, 2);
      expect(result.skippedRows.length, 2);

      final r1 = result.rows[0];
      expect(r1.type, CategoryType.expense);
      expect(r1.platformCategory, '交通出行');
      expect(r1.counterparty, '上海公共交通卡股份有限公司');
      expect(r1.goods, '地铁乘车');
      expect(r1.amount, 4.00);
      expect(r1.externalId, 'alipay:202608152200001');

      final r2 = result.rows[1];
      expect(r2.type, CategoryType.income);
      expect(r2.platformCategory, '投资理财');
      expect(r2.amount, 1.58);
    });

    const sampleAlipayLegacy = '''支付宝交易记录明细查询
账号:[test@example.com]
起始日期:[2026-08-01 00:00:00]    终止日期:[2026-08-31 23:59:59]
---------------------------------交易记录明细列表------------------------------------
交易号                  ,商家订单号               ,交易创建时间              ,付款时间                ,最近修改时间              ,交易来源地     ,类型              ,交易对方            ,商品名称                ,金额（元）   ,收/支     ,交易状态    ,服务费（元）  ,成功退款（元） ,备注                  ,资金状态     ,
202608100001	,ORD001	,2026-08-10 11:20:00 ,2026-08-10 11:20:15 ,2026-08-10 11:20:15 ,淘宝      ,即时到账交易          ,星巴克中国           ,冰美式大杯               ,32.00   ,支出      ,交易成功    ,0.00    ,0.00    ,                  ,已支出      ,
202608110002	,ORD002	,2026-08-11 09:00:00 ,                    ,2026-08-11 09:00:05 ,其他      ,即时到账交易          ,余额宝             ,转入余额宝               ,500.00  ,        ,交易成功    ,0.00    ,0.00    ,                  ,资金转移     ,
202608120003	,ORD003	,2026-08-12 18:00:00 ,                    ,2026-08-12 18:00:00 ,其他      ,即时到账交易          ,稿费发放方           ,技术文章稿费              ,600.00  ,        ,交易成功    ,0.00    ,0.00    ,八月专栏              ,已收入      ,
------------------------------------------------------------------------------------
共3笔交易
已支出:1笔, 32.00元
''';

    test('parses GBK Alipay legacy CSV, falls back to createTime and ignores summary footer', () {
      final gbkBytes = Uint8List.fromList(gbk.encode(sampleAlipayLegacy));
      final result = BillCsvParser.parseBytes(gbkBytes);

      expect(result.isSuccess, true);
      expect(result.source, BillSource.alipay);
      expect(result.detectedEncoding, 'GBK');
      expect(result.rows.length, 2);
      expect(result.skippedRows.length, 1);
      expect(result.skippedRows.first.reason, '不计收支');

      final r1 = result.rows[0];
      expect(r1.dateTime, DateTime(2026, 8, 10, 11, 20, 15)); // uses 付款时间
      expect(r1.type, CategoryType.expense);
      expect(r1.amount, 32.00);
      expect(r1.counterparty, '星巴克中国');
      expect(r1.goods, '冰美式大杯');

      final r2 = result.rows[1];
      expect(r2.dateTime, DateTime(2026, 8, 12, 18, 0, 0)); // falls back to 创建时间
      expect(r2.type, CategoryType.income); // inferred from 资金状态 = 已收入
      expect(r2.amount, 600.00);
      expect(r2.rawRemark, '八月专栏');
    });
  });

  group('BillCsvParser - Edge Cases & Validation', () {
    test('returns friendly errors for empty or unrecognized CSV', () {
      expect(BillCsvParser.parseBytes(Uint8List(0)).isSuccess, false);
      expect(BillCsvParser.parseContent('   ').isSuccess, false);

      final unknown = BillCsvParser.parseContent(
        'ColA,ColB,ColC,ColD,ColE\n1,2,3,4,5\n',
      );
      expect(unknown.isSuccess, false);
      expect(unknown.errorMessage, contains('微信或支付宝'));
    });

    test('handles RFC 4180 escaped quotes and multiline cells', () {
      const csv = '''交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,交易单号,商户单号,备注
2026/8/1 9:5,商户消费,"喜茶 ""旗舰店""","多肉葡萄
去冰少糖",支出,19.00,零钱,支付成功,WX_MULTI_1,M1,"/"
''';
      final result = BillCsvParser.parseContent(csv);
      expect(result.isSuccess, true);
      expect(result.rows.length, 1);
      expect(result.rows.first.counterparty, '喜茶 "旗舰店"');
      expect(result.rows.first.goods, '多肉葡萄\n去冰少糖');
      expect(result.rows.first.dateTime, DateTime(2026, 8, 1, 9, 5, 0));
    });

    test('parseAmount cleans symbols and commas accurately', () {
      expect(BillCsvParser.parseAmount('¥12.50'), 12.50);
      expect(BillCsvParser.parseAmount('￥1,234.56元'), 1234.56);
      expect(BillCsvParser.parseAmount(' -88.1 '), 88.1);
      expect(BillCsvParser.parseAmount('invalid'), isNull);
    });
  });
}
