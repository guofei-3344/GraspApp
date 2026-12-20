import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/partner.dart';

/// 往来单位（供应商 / 客户）
class PartnerService {
  static SupabaseClient get db => Supabase.instance.client;

  /// 列表；type 为 null 时返回全部
  static Future<List<Partner>> list(String shopId, {String? type}) async {
    var q = db.from('partners').select().eq('shop_id', shopId);
    if (type != null) q = q.eq('type', type);
    final rows = await q.order('name', ascending: true);
    return (rows as List)
        .map((e) => Partner.fromMap(e as Map<String, dynamic>))
        .toList();
  }

  static Future<Partner> create(String shopId, Partner p) async {
    final row = await db
        .from('partners')
        .insert(p.toInsert(shopId))
        .select()
        .single();
    return Partner.fromMap(row);
  }

  static Future<void> update(String id, Map<String, dynamic> data) async {
    await db.from('partners').update(data).eq('id', id);
  }

  static Future<void> remove(String id) async {
    await db.from('partners').delete().eq('id', id);
  }
}
