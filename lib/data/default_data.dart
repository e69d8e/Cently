import '../models/category.dart';
import '../models/category_rule.dart';
import '../models/preset_item.dart';

class DefaultData {
  static List<Category> getDefaultCategories() {
    return [
      // 支出分类
      Category(
        id: 'cat_exp_food',
        name: '餐饮',
        type: CategoryType.expense,
        iconKey: 'restaurant',
        colorValue: 0xFFE11D48,
        sortOrder: 0,
        isDefault: true,
      ),
      Category(
        id: 'cat_exp_transport',
        name: '交通',
        type: CategoryType.expense,
        iconKey: 'commute',
        colorValue: 0xFF0284C7,
        sortOrder: 1,
        isDefault: true,
      ),
      Category(
        id: 'cat_exp_shopping',
        name: '购物',
        type: CategoryType.expense,
        iconKey: 'shopping_bag',
        colorValue: 0xFFEA580C,
        sortOrder: 2,
        isDefault: true,
      ),
      Category(
        id: 'cat_exp_housing',
        name: '居家',
        type: CategoryType.expense,
        iconKey: 'home',
        colorValue: 0xFFD97706,
        sortOrder: 3,
        isDefault: true,
      ),
      Category(
        id: 'cat_exp_entertainment',
        name: '娱乐',
        type: CategoryType.expense,
        iconKey: 'sports_esports',
        colorValue: 0xFF7C3AED,
        sortOrder: 4,
        isDefault: true,
      ),
      Category(
        id: 'cat_exp_medical',
        name: '医疗',
        type: CategoryType.expense,
        iconKey: 'local_hospital',
        colorValue: 0xFF0D9488,
        sortOrder: 5,
        isDefault: true,
      ),
      Category(
        id: 'cat_exp_gift',
        name: '人情',
        type: CategoryType.expense,
        iconKey: 'card_giftcard',
        colorValue: 0xFFDB2777,
        sortOrder: 6,
        isDefault: true,
      ),
      Category(
        id: 'cat_exp_other',
        name: '其他',
        type: CategoryType.expense,
        iconKey: 'category',
        colorValue: 0xFF475569,
        sortOrder: 7,
        isDefault: true,
      ),

      // 收入分类
      Category(
        id: 'cat_inc_salary',
        name: '薪资',
        type: CategoryType.income,
        iconKey: 'work',
        colorValue: 0xFF059669,
        sortOrder: 0,
        isDefault: true,
      ),
      Category(
        id: 'cat_inc_parttime',
        name: '兼职',
        type: CategoryType.income,
        iconKey: 'trending_up',
        colorValue: 0xFF0D9488,
        sortOrder: 1,
        isDefault: true,
      ),
      Category(
        id: 'cat_inc_investment',
        name: '理财',
        type: CategoryType.income,
        iconKey: 'savings',
        colorValue: 0xFFD97706,
        sortOrder: 2,
        isDefault: true,
      ),
      Category(
        id: 'cat_inc_gift',
        name: '红包',
        type: CategoryType.income,
        iconKey: 'redeem',
        colorValue: 0xFFE11D48,
        sortOrder: 3,
        isDefault: true,
      ),
      Category(
        id: 'cat_inc_other',
        name: '其他收入',
        type: CategoryType.income,
        iconKey: 'payments',
        colorValue: 0xFF475569,
        sortOrder: 4,
        isDefault: true,
      ),
    ];
  }

  static List<PresetItem> getDefaultPresetItems() {
    final List<PresetItem> items = [];

    void addItems(String catId, List<String> names) {
      for (int i = 0; i < names.length; i++) {
        items.add(PresetItem(
          id: '${catId}_preset_$i',
          categoryId: catId,
          name: names[i],
          sortOrder: i,
          isDefault: true,
        ));
      }
    }

    // 餐饮
    addItems('cat_exp_food', ['早餐', '午餐', '晚餐', '外卖', '奶茶', '咖啡', '水果', '零食', '聚餐', '夜宵', '买菜']);
    // 交通
    addItems('cat_exp_transport', ['地铁', '公交', '打车', '加油', '停车费', '高铁', '机票', '共享单车']);
    // 购物
    addItems('cat_exp_shopping', ['日用品', '服饰鞋包', '数码硬件', '美妆护肤', '零食百货', '图书文具']);
    // 居家
    addItems('cat_exp_housing', ['房租', '水电燃气', '物业费', '宽带网费', '保洁家政', '家具家电']);
    // 娱乐
    addItems('cat_exp_entertainment', ['电影演出', '游戏充值', '旅游度假', '运动健身', '会员订阅', '聚会轰趴']);
    // 医疗
    addItems('cat_exp_medical', ['药品买药', '门诊挂号', '医疗检查', '保健养生']);
    // 人情
    addItems('cat_exp_gift', ['红包礼金', '送礼', '请客', '孝敬长辈']);
    // 其他支出
    addItems('cat_exp_other', ['杂项支出', '意外支出', '手续费', '捐赠']);

    // 薪资收入
    addItems('cat_inc_salary', ['基本工资', '年终奖金', '加班工资', '岗位补贴', '绩效奖金']);
    // 兼职副业
    addItems('cat_inc_parttime', ['劳务稿费', '咨询服务', '外包开发', '兼职打工']);
    // 理财收入
    addItems('cat_inc_investment', ['基金收益', '股票分红', '银行利息', '房屋租金']);
    // 红包礼金
    addItems('cat_inc_gift', ['亲友红包', '节日礼金', '长辈关爱']);
    // 其他收入
    addItems('cat_inc_other', ['报销到账', '二手闲置', '退款到账', '中奖福利']);

    return items;
  }

  /// 内置自动分类规则：覆盖微信/支付宝高频商户关键词与支付宝平台原分类，
  /// 用户可自由编辑、停用、删除、拖拽调整优先级或一键恢复默认。
  static List<CategoryRule> getDefaultCategoryRules() {
    final List<CategoryRule> rules = [];
    final baseTime = DateTime(2026, 1, 1);

    int expPriority = 100;
    void addExpenseRule({
      required String id,
      required String keyword,
      required String categoryId,
      RuleMatchField matchField = RuleMatchField.all,
      RuleBillSource billSource = RuleBillSource.all,
      String? targetName,
    }) {
      rules.add(
        CategoryRule(
          id: id,
          keyword: keyword,
          matchField: matchField,
          billSource: billSource,
          type: CategoryType.expense,
          categoryId: categoryId,
          targetName: targetName,
          priority: expPriority++,
          isEnabled: true,
          isRegex: false,
          isDefault: true,
          createdAt: baseTime,
        ),
      );
    }

    int incPriority = 100;
    void addIncomeRule({
      required String id,
      required String keyword,
      required String categoryId,
      RuleMatchField matchField = RuleMatchField.all,
      RuleBillSource billSource = RuleBillSource.all,
      String? targetName,
    }) {
      rules.add(
        CategoryRule(
          id: id,
          keyword: keyword,
          matchField: matchField,
          billSource: billSource,
          type: CategoryType.income,
          categoryId: categoryId,
          targetName: targetName,
          priority: incPriority++,
          isEnabled: true,
          isRegex: false,
          isDefault: true,
          createdAt: baseTime,
        ),
      );
    }

    // ---------- 支出规则：高辨识度商户 / 场景优先 ----------
    // 1. 交通出行（放在外卖/平台类之前，避免“美团单车”被宽泛词误伤）
    addExpenseRule(
      id: 'rule_def_exp_transport_commute',
      keyword: '地铁,公交,通卡,乘车码,羊城通,一卡通,滴滴,高德打车,曹操出行,T3出行,享道出行,花小猪,哈啰,青桔,美团单车,共享单车',
      categoryId: 'cat_exp_transport',
    );
    addExpenseRule(
      id: 'rule_def_exp_transport_long',
      keyword: '12306,中国铁路,高铁,火车票,机票,航空,加油,中石化,中石油,壳牌,充电桩,特来电,星星充电,停车,高速,ETC',
      categoryId: 'cat_exp_transport',
    );

    // 2. 餐饮美食
    addExpenseRule(
      id: 'rule_def_exp_food_delivery',
      keyword: '美团外卖,饿了么,拉扎斯,京东外卖,美团点餐,美团买菜,小象超市,盒马,叮咚买菜,朴朴超市,山姆,永辉,大润发,物美',
      categoryId: 'cat_exp_food',
    );
    addExpenseRule(
      id: 'rule_def_exp_food_cafe',
      keyword: '瑞幸,星巴克,Starbucks,库迪,Manner,喜茶,霸王茶姬,奈雪,蜜雪冰城,茶百道,古茗,一点点,沪上阿姨,咖啡,奶茶',
      categoryId: 'cat_exp_food',
    );
    addExpenseRule(
      id: 'rule_def_exp_food_dining',
      keyword: '肯德基,KFC,麦当劳,必胜客,汉堡王,海底捞,萨莉亚,西贝,老乡鸡,乡村基,米村拌饭,塔斯汀,蜜雪,餐饮,餐厅,饭店,食堂,烧烤,火锅,拉面,牛肉面,麻辣烫,快餐,面包,烘焙,水果,鲜果,便利店,7-11,全家,罗森,美宜佳',
      categoryId: 'cat_exp_food',
    );

    // 3. 医疗健康
    addExpenseRule(
      id: 'rule_def_exp_medical',
      keyword: '医院,诊所,卫生院,药房,药店,大药房,益丰,老百姓大药房,国大药房,叮当快药,京东健康,阿里健康,挂号,体检,牙科,口腔,眼科,医保',
      categoryId: 'cat_exp_medical',
    );

    // 4. 居家生活
    addExpenseRule(
      id: 'rule_def_exp_housing',
      keyword: '房租,租房,自如,贝壳,链家,物业,水费,电费,供电,国家电网,南方电网,燃气,煤气,热力,供暖,宽带,中国移动,中国联通,中国电信,话费,充值缴费,保洁,家政,顺丰,菜鸟,快递,圆通,中通,韵达',
      categoryId: 'cat_exp_housing',
    );

    // 5. 娱乐休闲
    addExpenseRule(
      id: 'rule_def_exp_entertainment',
      keyword: '电影,影城,影院,猫眼,淘票票,大麦,演出,演唱会,腾讯视频,爱奇艺,优酷,芒果TV,哔哩哔哩,B站,网易云音乐,QQ音乐,Spotify,Steam,PlayStation,Nintendo,任天堂,腾讯游戏,网易游戏,米哈游,健身,Keep,酒店,民宿,携程,去哪儿,飞猪,景点,门票,KTV,剧本杀,会员',
      categoryId: 'cat_exp_entertainment',
    );

    // 6. 购物消费
    addExpenseRule(
      id: 'rule_def_exp_shopping',
      keyword: '淘宝,天猫,京东,拼多多,唯品会,得物,抖音电商,小红书,Apple Store,苹果商店,小米商城,华为商城,优衣库,名创优品,屈臣氏,丝芙兰,迪卡侬,宜家,IKEA,无印良品,MUJI,苏宁,百货,超市,书店,当当',
      categoryId: 'cat_exp_shopping',
    );

    // 7. 人情往来
    addExpenseRule(
      id: 'rule_def_exp_gift',
      keyword: '微信红包,发红包,礼金,送礼,鲜花,花店,蛋糕,亲友代付',
      categoryId: 'cat_exp_gift',
    );

    // ---------- 支出规则：平台原分类兜底（主要适配支付宝「交易分类」） ----------
    addExpenseRule(
      id: 'rule_def_exp_plat_food',
      keyword: '餐饮美食',
      categoryId: 'cat_exp_food',
      matchField: RuleMatchField.platformCategory,
    );
    addExpenseRule(
      id: 'rule_def_exp_plat_transport',
      keyword: '交通出行,爱车养车',
      categoryId: 'cat_exp_transport',
      matchField: RuleMatchField.platformCategory,
    );
    addExpenseRule(
      id: 'rule_def_exp_plat_shopping',
      keyword: '日用百货,服饰装扮,数码电器,美容美发,母婴亲子',
      categoryId: 'cat_exp_shopping',
      matchField: RuleMatchField.platformCategory,
    );
    addExpenseRule(
      id: 'rule_def_exp_plat_housing',
      keyword: '住房物业,充值缴费,家居家装,生活服务',
      categoryId: 'cat_exp_housing',
      matchField: RuleMatchField.platformCategory,
    );
    addExpenseRule(
      id: 'rule_def_exp_plat_entertainment',
      keyword: '文化休闲,运动户外,酒店旅游',
      categoryId: 'cat_exp_entertainment',
      matchField: RuleMatchField.platformCategory,
    );
    addExpenseRule(
      id: 'rule_def_exp_plat_medical',
      keyword: '医疗健康',
      categoryId: 'cat_exp_medical',
      matchField: RuleMatchField.platformCategory,
    );
    addExpenseRule(
      id: 'rule_def_exp_plat_gift',
      keyword: '转账红包,亲友代付',
      categoryId: 'cat_exp_gift',
      matchField: RuleMatchField.platformCategory,
    );

    // ---------- 收入规则 ----------
    addIncomeRule(
      id: 'rule_def_inc_salary',
      keyword: '工资,薪资,薪酬,发薪,奖金,年终奖,绩效,津贴,代发',
      categoryId: 'cat_inc_salary',
    );
    addIncomeRule(
      id: 'rule_def_inc_investment',
      keyword: '余额宝,零钱通,理财,基金,分红,利息,收益,国债,股息',
      categoryId: 'cat_inc_investment',
    );
    addIncomeRule(
      id: 'rule_def_inc_gift',
      keyword: '微信红包,红包,收红包,红包退回,礼金',
      categoryId: 'cat_inc_gift',
    );
    addIncomeRule(
      id: 'rule_def_inc_parttime',
      keyword: '稿费,兼职,劳务,外包,赞赏,打赏,创作激励,分润',
      categoryId: 'cat_inc_parttime',
    );
    addIncomeRule(
      id: 'rule_def_inc_other',
      keyword: '退款,闲鱼,转转,二手,报销,返现,立减金,补贴',
      categoryId: 'cat_inc_other',
    );

    return rules;
  }
}
