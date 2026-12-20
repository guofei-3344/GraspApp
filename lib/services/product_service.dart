import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/product.dart';

class ProductService {
  static SupabaseClient get db => Supabase.instance.client;

  static Future<List<Product>> list(String shopId, {String? keyword}) async {
    var q = db.from('products').select().eq('shop_id', shopId).eq('is_active', true);
    if (keyword != null && keyword.isNotEmpty) {
      q = q.or('name.ilike.%$keyword%,code.ilike.%$keyword%,barcode.ilike.%$keyword%');
    }
    final rows = await q.order('created_at', ascending: false);
    return (rows as List).map((e) => Product.fromMap(e as Map<String, dynamic>)).toList();
  }

  static Future<Product> getById(String id) async {
    final row = await db.from('products').select().eq('id', id).single();
    return Product.fromMap(row);
  }

  static Future<void> create(String shopId, Map<String, dynamic> data) async {
    await db.from('products').insert({...data, 'shop_id': shopId});
  }

  static Future<void> update(String id, Map<String, dynamic> data) async {
    await db.from('products').update(data).eq('id', id);
  }

  static Future<void> remove(String id) async {
    await db.from('products').update({'is_active': false}).eq('id', id);
  }

  /// 扫码/搜索按条码找商品
  static Future<Product?> findByBarcode(String shopId, String barcode) async {
    final rows = await db
        .from('products')
        .select()
        .eq('shop_id', shopId)
        .eq('barcode', barcode)
        .limit(1);
    final list = rows as List;
    if (list.isEmpty) return null;
    return Product.fromMap(list.first as Map<String, dynamic>);
  }

  /// 库存预警商品
  static Future<List<Product>> lowStock(String shopId) async {
    final rows = await db
        .from('products')
        .select()
        .eq('shop_id', shopId)
        .eq('is_active', true)
        .order('stock');
    return (rows as List)
        .map((e) => Product.fromMap(e as Map<String, dynamic>))
        .where((p) => p.isLowStock)
        .toList();
  }
}
