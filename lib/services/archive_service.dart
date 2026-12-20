import 'local_db.dart';

/// 基础档案服务：商品分类 / 单位 / 规格 / 自定义字段 / 条码方案 / 价格类型 / 商品性质
///
/// 统一放在 LocalDb 的 archive_items 表里，用 kind 字段区分类型，
/// 同一份数据会被云同步带上，两台手机都能看到。
class ArchiveService {
  ArchiveService._();

  static const String table = 'archive_items';

  /// 各类档案的 kind 标识
  static const String kindCategory = 'category'; // 商品分类
  static const String kindUnit = 'unit'; // 商品单位
  static const String kindSpec = 'spec'; // 商品规格
  static const String kindField = 'field'; // 自定义字段
  static const String kindPriceType = 'price_type'; // 价格类型
  static const String kindNature = 'nature'; // 商品性质

  /// 数字兜底转换
  static double toD(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  /// 按类型取列表（按排序值、创建时间排）
  static List<Map<String, dynamic>> list(String kind) {
    final rows = LocalDb.I
        .rows(table)
        .where((r) => (r['kind'] ?? '') == kind)
        .toList();
    rows.sort((a, b) {
      final sa = toD(a['sort']);
      final sb = toD(b['sort']);
      if (sa != sb) return sa.compareTo(sb);
      return (a['created_at'] ?? '')
          .toString()
          .compareTo((b['created_at'] ?? '').toString());
    });
    return rows;
  }

  /// 只取名称，给下拉选择用
  static List<String> names(String kind) =>
      list(kind).map((r) => (r['name'] ?? '').toString()).toList();

  /// 设置里「收起 / 展开」的状态，按 kind 存
  static bool isCollapsed(String kind) {
    for (final r in LocalDb.I.rows('archive_ui')) {
      if (r['key'] == 'collapsed_$kind') return r['value'] == true;
    }
    return false;
  }

  static Future<void> setCollapsed(String kind, bool v) async {
    for (final r in LocalDb.I.rows('archive_ui')) {
      if (r['key'] == 'collapsed_$kind') {
        await LocalDb.I.update('archive_ui', r['id'].toString(), {'value': v});
        return;
      }
    }
    await LocalDb.I.insert('archive_ui', {
      'key': 'collapsed_$kind',
      'value': v,
    });
  }

  static Future<Map<String, dynamic>> add(
    String kind,
    Map<String, dynamic> data,
  ) {
    final rows = list(kind);
    final maxSort =
        rows.isEmpty ? 0.0 : rows.map((r) => toD(r['sort'])).reduce((a, b) => a > b ? a : b);
    return LocalDb.I.insert(table, {
      'shop_id': LocalDb.defaultShopId,
      'kind': kind,
      ...data,
      'sort': maxSort + 1,
    });
  }

  static Future<void> update(
    String id,
    Map<String, dynamic> data,
  ) =>
      LocalDb.I.update(table, id, data);

  static Future<void> remove(String id) => LocalDb.I.delete(table, id);

  /// 商品里正在使用某个档案值的数量（删除前提示用）
  static int usedByProducts(String kind, String name) {
    final products = LocalDb.I.rows('products');
    switch (kind) {
      case kindCategory:
        return products.where((p) => (p['category'] ?? '') == name).length;
      case kindUnit:
        return products.where((p) => (p['unit'] ?? '') == name).length;
      case kindSpec:
        return products.where((p) => (p['spec'] ?? '') == name).length;
      case kindPriceType:
        return products.where((p) => (p['price_type'] ?? '') == name).length;
      case kindNature:
        return products.where((p) => (p['nature'] ?? '') == name).length;
      default:
        return 0;
    }
  }
}
