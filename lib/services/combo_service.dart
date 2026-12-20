import '../models/combo.dart';
import '../models/product.dart';
import 'local_db.dart';
import 'product_service.dart';

/// 套餐服务。
/// 套餐不占库存；卖出时由开单页把明细展开成普通商品行，逐件扣库存。
class ComboService {
  static const String table = 'combos';

  /// 列出套餐。keyword 按名称过滤。
  static Future<List<Combo>> list(String shopId,
      {String? keyword, bool onlyActive = false}) async {
    final k = (keyword ?? '').trim().toLowerCase();
    final rows = LocalDb.I.rows(table).where((r) {
      if ((r['shop_id'] ?? LocalDb.defaultShopId) != shopId) return false;
      if (onlyActive && r['is_active'] == false) return false;
      if (k.isNotEmpty) {
        final name = (r['name'] ?? '').toString().toLowerCase();
        if (!name.contains(k)) return false;
      }
      return true;
    }).toList();
    rows.sort((a, b) {
      final ca = (a['created_at'] ?? '').toString();
      final cb = (b['created_at'] ?? '').toString();
      return cb.compareTo(ca);
    });
    return rows
        .map((e) => Combo.fromMap(Map<String, dynamic>.from(e)))
        .toList();
  }

  static Future<Combo?> findById(String id) async {
    final r = LocalDb.I.findById(table, id);
    if (r == null) return null;
    return Combo.fromMap(Map<String, dynamic>.from(r));
  }

  /// 新建套餐，明细里的单价按商品当前售价刷新
  static Future<Combo> create(
    String shopId, {
    required String name,
    String? remark,
    required double discount,
    required List<ComboItem> items,
  }) async {
    final fresh = await _refreshPrices(shopId, items);
    final data = <String, dynamic>{
      'id': LocalDb.newId(),
      'shop_id': shopId,
      'name': name.trim(),
      'remark': (remark ?? '').trim().isEmpty ? null : remark!.trim(),
      'discount': _clampRate(discount),
      'is_active': true,
      'items': fresh.map((e) => e.toMap()).toList(),
      'created_at': LocalDb.nowIso(),
    };
    final row = await LocalDb.I.insert(table, data);
    return Combo.fromMap(Map<String, dynamic>.from(row));
  }

  /// 更新套餐
  static Future<void> update(
    String id, {
    String? name,
    String? remark,
    double? discount,
    List<ComboItem>? items,
    bool? isActive,
    String? shopId,
  }) async {
    final r = LocalDb.I.findById(table, id);
    if (r == null) return;
    if (name != null) r['name'] = name.trim();
    if (remark != null) r['remark'] = remark.trim().isEmpty ? null : remark.trim();
    if (discount != null) r['discount'] = _clampRate(discount);
    if (isActive != null) r['is_active'] = isActive;
    if (items != null) {
      final sid = shopId ?? (r['shop_id'] ?? LocalDb.defaultShopId).toString();
      final fresh = await _refreshPrices(sid, items);
      r['items'] = fresh.map((e) => e.toMap()).toList();
    }
    r['updated_at'] = LocalDb.nowIso();
    await LocalDb.I.save();
  }

  static Future<void> remove(String id) async {
    final list = LocalDb.I.rows(table);
    list.removeWhere((r) => r['id'] == id);
    await LocalDb.I.save();
  }

  /// 用商品当前售价刷新明细单价；商品已被删除的明细行会被剔除
  static Future<List<ComboItem>> _refreshPrices(
      String shopId, List<ComboItem> items) async {
    final prods = await ProductService.list(shopId, onlyActive: false);
    final byId = <String, Product>{for (final p in prods) p.id: p};
    final out = <ComboItem>[];
    for (final it in items) {
      final p = byId[it.productId];
      if (p == null) continue;
      out.add(ComboItem(
        productId: it.productId,
        name: p.name,
        spec: it.spec ?? p.spec,
        unit: p.unit,
        price: p.salePrice,
        qty: it.qty,
      ));
    }
    return out;
  }

  static double _clampRate(double v) {
    if (v <= 0) return 0.01;
    if (v > 1) return 1;
    return v;
  }
}
