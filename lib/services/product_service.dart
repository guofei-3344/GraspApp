import '../models/product.dart';
import 'local_db.dart';

/// 商品服务（本地版，接口与原云端版完全一致）
class ProductService {
  static Future<List<Product>> list(String shopId,
      {String? keyword, bool onlyActive = true}) async {
    var rows = LocalDb.I.rows('products').where((r) {
      if ((r['shop_id'] ?? LocalDb.defaultShopId) != shopId) return false;
      if (onlyActive && r['is_active'] == false) return false;
      return true;
    });

    if (keyword != null && keyword.trim().isNotEmpty) {
      final k = keyword.trim().toLowerCase();
      rows = rows.where((r) {
        final name = (r['name'] ?? '').toString().toLowerCase();
        final code = (r['code'] ?? '').toString().toLowerCase();
        final barcode = (r['barcode'] ?? '').toString().toLowerCase();
        return name.contains(k) || code.contains(k) || barcode.contains(k);
      });
    }

    final list = rows.toList();
    list.sort((a, b) {
      final ca = (a['created_at'] ?? '').toString();
      final cb = (b['created_at'] ?? '').toString();
      return cb.compareTo(ca);
    });
    return list.map((e) => Product.fromMap(Map<String, dynamic>.from(e))).toList();
  }

  static Future<Product?> findByBarcode(String shopId, String barcode) async {
    final b = barcode.trim();
    if (b.isEmpty) return null;
    for (final r in LocalDb.I.rows('products')) {
      if ((r['shop_id'] ?? LocalDb.defaultShopId) != shopId) continue;
      if ((r['barcode'] ?? '').toString() == b) {
        return Product.fromMap(Map<String, dynamic>.from(r));
      }
    }
    return null;
  }

  /// 按编码查找（编码为空一律不算重复，返回 null）
  /// excludeId：编辑时排除自己
  static Future<Product?> findByCode(String shopId, String? code,
      {String? excludeId}) async {
    final c = (code ?? '').trim();
    if (c.isEmpty) return null;
    for (final r in LocalDb.I.rows('products')) {
      if ((r['shop_id'] ?? LocalDb.defaultShopId) != shopId) continue;
      if (r['is_active'] == false) continue;
      if ((r['id'] ?? '').toString() == (excludeId ?? '')) continue;
      if ((r['code'] ?? '').toString().trim() == c) {
        return Product.fromMap(Map<String, dynamic>.from(r));
      }
    }
    return null;
  }

  static Future<Product> create(String shopId, dynamic p) async {
    final Map<String, dynamic> data = p is Product
        ? p.toInsert(shopId)
        : <String, dynamic>{
            ...Map<String, dynamic>.from(p as Map),
            'shop_id': shopId,
          };
    data['shop_id'] ??= shopId;
    data['stock'] ??= 0;
    data['is_active'] ??= true;
    final row = await LocalDb.I.insert('products', data);
    return Product.fromMap(row);
  }

  static Future<void> update(String id, Map<String, dynamic> data) async {
    data['updated_at'] = LocalDb.nowIso();
    await LocalDb.I.update('products', id, data);
  }

  static Future<void> remove(String id) async {
    await LocalDb.I.update('products', id, {'is_active': false});
  }

  static Future<List<Product>> lowStock(String shopId) async {
    final all = await list(shopId);
    final rows = all.where((p) => p.isLowStock).toList();
    rows.sort((a, b) => a.stock.compareTo(b.stock));
    return rows;
  }
}