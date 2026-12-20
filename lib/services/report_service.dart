import 'local_db.dart';

class ReportService {
  /// 首页概览数据（含今日/本月/本年 销售、采购、盈利）
  static Future<Map<String, num>> dashboard(String shopId) async {
    final now = DateTime.now();
    final dayStart = DateTime(now.year, now.month, now.day);
    final monthStart = DateTime(now.year, now.month, 1);
    final yearStart = DateTime(now.year, 1, 1);

    double todaySales = 0,
        todayPurchases = 0,
        stockValue = 0,
        monthSales = 0,
        monthPurchases = 0,
        yearSales = 0,
        yearPurchases = 0;

    // 有效单据（用于明细侧盈利统计）
    final dayBillIds = <String>{};
    final monthBillIds = <String>{};
    final yearBillIds = <String>{};

    for (final r in LocalDb.I.rows('bills')) {
      if ((r['shop_id'] ?? LocalDb.defaultShopId) != shopId) continue;
      if (r['status'] != 'done') continue;
      final raw = (r['created_at'] ?? r['bill_date'] ?? '').toString();
      final dt = DateTime.tryParse(raw)?.toLocal();
      if (dt == null) continue;

      final amt = LocalDb.toD(r['total_amount']);
      final inYear = !dt.isBefore(yearStart);
      final inMonth = !dt.isBefore(monthStart);
      final inDay = !dt.isBefore(dayStart);

      if (r['type'] == 'sale') {
        if (inYear) {
          yearSales += amt;
          yearBillIds.add('${r['id']}');
        }
        if (inMonth) {
          monthSales += amt;
          monthBillIds.add('${r['id']}');
        }
        if (inDay) {
          todaySales += amt;
          dayBillIds.add('${r['id']}');
        }
      } else if (r['type'] == 'purchase') {
        if (inYear) yearPurchases += amt;
        if (inMonth) monthPurchases += amt;
        if (inDay) todayPurchases += amt;
      }
    }

    // 盈利 = Σ(成交价 - 进价) × 数量；退货扣除。未填进价的商品，进价按 0 计（即全额售价计入盈利）。
    double todayProfit = 0, monthProfit = 0, yearProfit = 0;
    // 单据所属类型（sale 正算 / return 负算）
    final saleBillIds = <String>{}; // 参与盈利统计的单据 -> 用于判断正负
    final billSign = <String, int>{};
    for (final r in LocalDb.I.rows('bills')) {
      if ((r['shop_id'] ?? LocalDb.defaultShopId) != shopId) continue;
      if (r['status'] != 'done') continue;
      final id = '${r['id']}';
      if (r['type'] == 'sale') {
        billSign[id] = 1;
        saleBillIds.add(id);
      } else if (r['type'] == 'return') {
        billSign[id] = -1;
        saleBillIds.add(id);
      }
    }

    for (final it in LocalDb.I.rows('bill_items')) {
      final bid = '${it['bill_id']}';
      if (!saleBillIds.contains(bid)) continue;
      if (it['is_gift'] == true) continue; // 赠品 0 元，不产生盈利
      final sign = billSign[bid] ?? 1;
      final qty = LocalDb.toD(it['qty']);
      final price = LocalDb.toD(it['price']);
      final prod = LocalDb.I.findById('products', '${it['product_id']}');
      final cost = LocalDb.toD(prod?['purchase_price']);
      final profit = (price - cost) * qty * sign;

      if (dayBillIds.contains(bid)) todayProfit += profit;
      if (monthBillIds.contains(bid)) monthProfit += profit;
      if (yearBillIds.contains(bid)) yearProfit += profit;
    }

    int productCount = 0;
    for (final p in LocalDb.I.rows('products')) {
      if ((p['shop_id'] ?? LocalDb.defaultShopId) != shopId) continue;
      if (p['is_active'] == false) continue;
      productCount++;
      stockValue += LocalDb.toD(p['stock']) * LocalDb.toD(p['sale_price']);
    }

    return {
      'todaySales': todaySales,
      'todayPurchases': todayPurchases,
      'stockValue': stockValue,
      'productCount': productCount,
      'monthSales': monthSales,
      'monthPurchases': monthPurchases,
      'yearSales': yearSales,
      'yearPurchases': yearPurchases,
      'todayProfit': todayProfit,
      'monthProfit': monthProfit,
      'yearProfit': yearProfit,
    };
  }

  /// 近 N 天销售趋势
  static Future<List<MapEntry<String, double>>> salesTrend(String shopId,
      {int days = 7}) async {
    final now = DateTime.now();
    final start =
        DateTime(now.year, now.month, now.day).subtract(Duration(days: days - 1));

    final map = <String, double>{};
    for (int i = 0; i < days; i++) {
      final d = start.add(Duration(days: i));
      map['${d.month}/${d.day}'] = 0;
    }

    for (final r in LocalDb.I.rows('bills')) {
      if ((r['shop_id'] ?? LocalDb.defaultShopId) != shopId) continue;
      if (r['type'] != 'sale') continue;
      if (r['status'] != 'done') continue;
      final raw = (r['created_at'] ?? '').toString();
      final dt = DateTime.tryParse(raw)?.toLocal();
      if (dt == null) continue;
      if (dt.isBefore(start)) continue;
      final key = '${dt.month}/${dt.day}';
      if (map.containsKey(key)) {
        map[key] = (map[key] ?? 0) + LocalDb.toD(r['total_amount']);
      }
    }
    return map.entries.toList();
  }

  /// 库存流水（带商品名/规格/单位）
  static Future<List<Map<String, dynamic>>> stockLogs(String shopId,
      {int limit = 100}) async {
    var rows = LocalDb.I.rows('stock_logs').where((r) {
      return (r['shop_id'] ?? LocalDb.defaultShopId) == shopId;
    }).toList();

    rows.sort((a, b) =>
        (b['created_at'] ?? '').toString().compareTo((a['created_at'] ?? '').toString()));
    if (rows.length > limit) rows = rows.sublist(0, limit);

    return rows.map((r) {
      final item = Map<String, dynamic>.from(r);
      final prod = LocalDb.I.findById('products', (r['product_id'] ?? '').toString());
      if (prod != null) {
        item['products'] = {
          'name': prod['name'],
          'spec': prod['spec'],
          'unit': prod['unit'],
        };
      }
      return item;
    }).toList();
  }
}