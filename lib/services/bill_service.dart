import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/bill.dart';

class BillService {
  static SupabaseClient get db => Supabase.instance.client;

  /// 生成单号：XS/PU + 年月日 + 3位流水
  static Future<String> genBillNo(String shopId, String type) async {
    final prefix = type == 'sale' ? 'XS' : 'PU';
    final now = DateTime.now();
    final dateStr = '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final todayStart = DateTime(now.year, now.month, now.day).toIso8601String();
    final rows = await db
        .from('bills')
        .select('bill_no')
        .eq('shop_id', shopId)
        .eq('type', type)
        .gte('created_at', todayStart);
    // 取当日已有单号的最大流水号 +1，避免删除单据后重号
    var maxSeq = 0;
    for (final r in (rows as List)) {
      final no = (r as Map)['bill_no']?.toString() ?? '';
      if (no.length > prefix.length + dateStr.length) {
        final tail = no.substring(prefix.length + dateStr.length);
        final n = int.tryParse(tail);
        if (n != null && n > maxSeq) maxSeq = n;
      }
    }
    final seq = (maxSeq + 1).toString().padLeft(3, '0');
    return '$prefix$dateStr$seq';
  }

  /// 创建单据（含明细），库存由数据库触发器自动维护
  static Future<Bill> createBill({
    required String shopId,
    required String type,
    String? partnerId,
    required double paidAmount,
    String? remark,
    required List<BillItem> items,
  }) async {
    final total = items.fold<double>(0, (s, i) => s + i.amount);

    // 单号并发冲突时最多重试 5 次
    Map<String, dynamic>? billRow;
    Object? lastErr;
    for (var attempt = 0; attempt < 5; attempt++) {
      final billNo = await genBillNo(shopId, type);
      try {
        billRow = await db
            .from('bills')
            .insert({
              'shop_id': shopId,
              'bill_no': billNo,
              'type': type,
              'partner_id': partnerId,
              'total_amount': total,
              'paid_amount': paidAmount,
              'status': 'done',
              'remark': remark,
              'created_by': db.auth.currentUser?.id,
            })
            .select('id')
            .single();
        break;
      } on PostgrestException catch (e) {
        // 23505 = unique_violation，单号被并发占用则重试
        if (e.code == '23505') {
          lastErr = e;
          continue;
        }
        rethrow;
      }
    }
    if (billRow == null) {
      throw lastErr ?? Exception('生成单号失败，请重试');
    }

    final billId = billRow['id'] as String;

    final itemRows = items
        .map((i) => {
              'bill_id': billId,
              'product_id': i.productId,
              'qty': i.qty,
              'price': i.price,
              'amount': i.amount,
            })
        .toList();
    await db.from('bill_items').insert(itemRows);

    return await getBill(billId);
  }

  /// 单据列表（带客户名 + 明细）
  static Future<List<Bill>> list(String shopId,
      {String? type, DateTime? from, DateTime? to, int limit = 100}) async {
    var q = db
        .from('bills')
        .select('*, partners(name, phone), bill_items(*, products(name, spec, unit))')
        .eq('shop_id', shopId);
    if (type != null) q = q.eq('type', type);
    if (from != null) q = q.gte('created_at', from.toIso8601String());
    if (to != null) q = q.lte('created_at', to.toIso8601String());
    final rows = await q.order('created_at', ascending: false).limit(limit);
    return (rows as List).map((e) => Bill.fromMap(e as Map<String, dynamic>)).toList();
  }

  static Future<Bill> getBill(String id) async {
    final row = await db
        .from('bills')
        .select('*, partners(name, phone), bill_items(*, products(name, spec, unit))')
        .eq('id', id)
        .single();
    return Bill.fromMap(row);
  }

  /// 作废单据（先删明细回滚库存，再标记作废）
  static Future<void> voidBill(String id) async {
    await db.from('bill_items').delete().eq('bill_id', id);
    await db.from('bills').update({'status': 'void'}).eq('id', id);
  }

  static Future<void> deleteBill(String id) async {
    await db.from('bill_items').delete().eq('bill_id', id);
    await db.from('bills').delete().eq('id', id);
  }
}
