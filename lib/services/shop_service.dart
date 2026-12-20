import 'local_db.dart';

/// 店铺（账套）服务 —— 本地单机版，固定一个默认店铺
class ShopService {
  static Map<String, dynamic>? _cache;

  /// 当前店铺（始终存在，init 时自动建立）
  static Future<Map<String, dynamic>?> myShop() async {
    if (_cache != null) return _cache;
    final row = LocalDb.I.findById('shops', LocalDb.defaultShopId);
    if (row == null) return null;
    _cache = Map<String, dynamic>.from(row);
    return _cache;
  }

  /// 当前店铺 ID
  static Future<String> requireShopId() async => LocalDb.defaultShopId;

  /// 本地版不支持多店铺，直接返回当前店铺
  static Future<Map<String, dynamic>> createShop(String name) async {
    await LocalDb.I.update('shops', LocalDb.defaultShopId, {'name': name});
    _cache = null;
    final row = await myShop();
    return row ?? {};
  }

  /// 本地版不支持邀请码加入
  static Future<String> joinShop(String code) async => LocalDb.defaultShopId;

  /// 更新店铺资料（店名/电话/地址/底部文案）
  static Future<void> updateShop(String shopId, Map<String, dynamic> data) async {
    await LocalDb.I.update('shops', shopId, data);
    _cache = null;
  }

  /// 强制刷新缓存
  static void invalidate() => _cache = null;
}