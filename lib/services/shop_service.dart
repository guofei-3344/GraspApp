import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 店铺（账套）服务：两个用户通过同一个 shop 共享数据
class ShopService {
  static SupabaseClient get db => Supabase.instance.client;
  static const _kShopId = 'current_shop_id';

  static Map<String, dynamic>? _cache;

  /// 当前用户所属的第一个店铺，没有则返回 null
  static Future<Map<String, dynamic>?> myShop() async {
    if (_cache != null) return _cache;
    final uid = db.auth.currentUser?.id;
    if (uid == null) return null;

    final rows = await db
        .from('shop_members')
        .select('role, shops(*)')
        .eq('user_id', uid)
        .limit(1);

    final list = (rows as List);
    if (list.isEmpty) return null;
    final shop = list.first['shops'] as Map<String, dynamic>?;
    _cache = shop;
    if (shop != null) {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_kShopId, shop['id'] as String);
    }
    return shop;
  }

  /// 当前店铺 ID（用于插入数据）
  static Future<String> requireShopId() async {
    final shop = await myShop();
    if (shop == null) throw Exception('还没有店铺，请先创建或加入店铺');
    return shop['id'] as String;
  }

  /// 创建店铺，返回店铺行（含 invite_code）
  static Future<Map<String, dynamic>> createShop(String name) async {
    final uid = db.auth.currentUser!.id;
    final res = await db
        .from('shops')
        .insert({'name': name, 'owner_id': uid})
        .select()
        .single();
    _cache = res;
    return res;
  }

  /// 按邀请码加入店铺，返回 shop_id
  static Future<String> joinShop(String code) async {
    final res = await db.rpc('fn_join_shop_by_code', params: {'p_code': code.trim()});
    _cache = null;
    return res.toString();
  }

  /// 更新店铺资料（店名/电话/地址/底部文案）
  static Future<void> updateShop(String shopId, Map<String, dynamic> data) async {
    await db.from('shops').update(data).eq('id', shopId);
    _cache = null;
  }

  /// 强制刷新缓存
  static void invalidate() => _cache = null;
}
