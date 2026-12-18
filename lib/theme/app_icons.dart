import 'package:flutter/material.dart';

class AppIcons {
  static const Map<String, IconData> iconMap = {
    // 餐饮 & 美食
    'restaurant': Icons.restaurant_rounded,
    'coffee': Icons.local_cafe_rounded,
    'fastfood': Icons.fastfood_rounded,
    'local_bar': Icons.local_bar_rounded,
    'bakery_dining': Icons.bakery_dining_rounded,
    'icecream': Icons.icecream_rounded,

    // 交通 & 出行
    'commute': Icons.directions_subway_rounded,
    'directions_car': Icons.directions_car_rounded,
    'local_taxi': Icons.local_taxi_rounded,
    'local_gas_station': Icons.local_gas_station_rounded,
    'flight': Icons.flight_rounded,
    'two_wheeler': Icons.two_wheeler_rounded,
    'pedal_bike': Icons.pedal_bike_rounded,

    // 购物 & 消费
    'shopping_bag': Icons.shopping_bag_rounded,
    'shopping_cart': Icons.shopping_cart_rounded,
    'checkroom': Icons.checkroom_rounded,
    'devices': Icons.devices_rounded,
    'storefront': Icons.storefront_rounded,

    // 居家 & 生活
    'home': Icons.home_rounded,
    'water_drop': Icons.water_drop_rounded,
    'bolt': Icons.bolt_rounded,
    'wifi': Icons.wifi_rounded,
    'cleaning_services': Icons.cleaning_services_rounded,

    // 娱乐 & 休闲
    'sports_esports': Icons.sports_esports_rounded,
    'movie': Icons.movie_rounded,
    'fitness_center': Icons.fitness_center_rounded,
    'pets': Icons.pets_rounded,
    'park': Icons.park_rounded,
    'celebration': Icons.celebration_rounded,

    // 医疗 & 健康
    'local_hospital': Icons.local_hospital_rounded,
    'medication': Icons.medication_rounded,
    'health_and_safety': Icons.health_and_safety_rounded,

    // 收入 & 财务
    'work': Icons.work_rounded,
    'account_balance': Icons.account_balance_rounded,
    'trending_up': Icons.trending_up_rounded,
    'savings': Icons.savings_rounded,
    'card_giftcard': Icons.card_giftcard_rounded,
    'redeem': Icons.redeem_rounded,
    'attach_money': Icons.attach_money_rounded,
    'payments': Icons.payments_rounded,

    // 其他
    'category': Icons.category_rounded,
    'more_horiz': Icons.more_horiz_rounded,
    'description': Icons.description_rounded,
    'favorite': Icons.favorite_rounded,
  };

  static const Map<String, List<String>> iconCategories = {
    '全部': [],
    '餐饮': [
      'restaurant',
      'coffee',
      'fastfood',
      'local_bar',
      'bakery_dining',
      'icecream',
    ],
    '交通': [
      'commute',
      'directions_car',
      'local_taxi',
      'local_gas_station',
      'flight',
      'two_wheeler',
      'pedal_bike',
    ],
    '购物': [
      'shopping_bag',
      'shopping_cart',
      'checkroom',
      'devices',
      'storefront',
    ],
    '居家': ['home', 'water_drop', 'bolt', 'wifi', 'cleaning_services'],
    '娱乐': [
      'sports_esports',
      'movie',
      'fitness_center',
      'pets',
      'park',
      'celebration',
    ],
    '医疗': ['local_hospital', 'medication', 'health_and_safety'],
    '财务': [
      'work',
      'account_balance',
      'trending_up',
      'savings',
      'card_giftcard',
      'redeem',
      'attach_money',
      'payments',
    ],
    '其他': ['category', 'more_horiz', 'description', 'favorite'],
  };

  /// 图标的中文名称，用于读屏标签与提示。
  static const Map<String, String> _displayNames = {
    'restaurant': '餐厅',
    'coffee': '咖啡',
    'fastfood': '快餐',
    'local_bar': '酒吧',
    'bakery_dining': '烘焙',
    'icecream': '冰淇淋',
    'commute': '通勤',
    'directions_car': '汽车',
    'local_taxi': '出租车',
    'local_gas_station': '加油',
    'flight': '飞机',
    'two_wheeler': '摩托车',
    'pedal_bike': '自行车',
    'shopping_bag': '购物袋',
    'shopping_cart': '购物车',
    'checkroom': '服饰',
    'devices': '数码',
    'storefront': '商店',
    'home': '住房',
    'water_drop': '水滴',
    'bolt': '闪电',
    'wifi': '网络',
    'cleaning_services': '家政',
    'sports_esports': '游戏',
    'movie': '电影',
    'fitness_center': '健身',
    'pets': '宠物',
    'park': '公园',
    'celebration': '庆祝',
    'local_hospital': '医疗',
    'medication': '药品',
    'health_and_safety': '保险',
    'work': '工作',
    'account_balance': '银行',
    'trending_up': '理财',
    'savings': '储蓄',
    'card_giftcard': '礼物',
    'redeem': '礼券',
    'attach_money': '收入',
    'payments': '支付',
    'category': '分类',
    'more_horiz': '更多',
    'description': '文档',
    'favorite': '爱心',
  };

  static String displayName(String? iconKey) =>
      _displayNames[iconKey] ?? '自定义图标';

  static IconData getIcon(String? iconKey) {
    if (iconKey == null || !iconMap.containsKey(iconKey)) {
      return Icons.category_rounded;
    }
    return iconMap[iconKey]!;
  }

  static List<String> getAllIconKeys() {
    return iconMap.keys.toList();
  }
}
