import 'package:supabase_flutter/supabase_flutter.dart';

class ReportService {
  static SupabaseClient get db => Supabase.instance.client;

  /// 首页概览数据
  static Future<Map<String, num>> dashboard(String shopId) async {
    final todayStart = DateTime.now();
    final start = DateTime(todayStart.year, todayStart.month, todayStart.day);

    final sales = await db
        .from('bills')
        .select('total_amount, type, created_at, status')
        .eq('shop_id', shopId)
        .eq('type', 'sale')
        .eq('status', 'done')
        .gte('created_at', start.toIso8601String());

    final purchases = await db
        .from('bills')
        .select('total_amount')
        .eq('shop_id', shopId)
        .eq('type', 'purchase')
        .eq('status', 'done')
        .gte('created_at', start.toIso8601String());

    final products = await db
        .from('products')
        .select('stock, sale_price')
        .eq('shop_id', shopId)
        .eq('is_active', true);

    double todaySales = 0, todayPurchases = 0, stockValue = 0;
    int productCount = (products as List).length;

    for (final r in sales as List) {
      todaySales += (r['total_amount'] as num?)?.toDouble() ?? 0;
    }
    for (final r in purchases as List) {
      todayPurchases += (r['total_amount'] as num?)?.toDouble() ?? 0;
    }
    for (final p in products) {
      final stock = (p['stock'] as num?)?.toDouble() ?? 0;
      final price = (p['sale_price'] as num?)?.toDouble() ?? 0;
      stockValue += stock * price;
    }

    return {
      'todaySales': todaySales,
      'todayPurchases': todayPurchases,
      'stockValue': stockValue,
      'productCount': productCount,
    };
  }

  /// 近 N 天销售趋势
  static Future<List<MapEntry<String, double>>> salesTrend(String shopId, {int days = 7}) async {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day).subtract(Duration(days: days - 1));
    final rows = await db
        .from('bills')
        .select('total_amount, created_at')
        .eq('shop_id', shopId)
        .eq('type', 'sale')
        .eq('status', 'done')
        .gte('created_at', start.toIso8601String());

    final map = <String, double>{};
    for (int i = 0; i < days; i++) {
      final d = start.add(Duration(days: i));
      map['${d.month}/${d.day}'] = 0;
    }
    for (final r in rows as List) {
      final dt = DateTime.parse(r['created_at'].toString()).toLocal();
      final key = '${dt.month}/${dt.day}';
      if (map.containsKey(key)) {
        map[key] = (map[key] ?? 0) + ((r['total_amount'] as num?)?.toDouble() ?? 0);
      }
    }
    return map.entries.toList();
  }

  /// 库存流水
  static Future<List<Map<String, dynamic>>> stockLogs(String shopId, {int limit = 100}) async {
    final rows = await db
        .from('stock_logs')
        .select('*, products(name, spec, unit)')
        .eq('shop_id', shopId)
        .order('created_at', ascending: false)
        .limit(limit);
    return (rows as List).cast<Map<String, dynamic>>();
  }
}
