/// 套餐（组合商品打包销售）
class Combo {
  final String id;
  final String shopId;
  final String name;
  /// 备注描述
  final String? remark;
  /// 折扣率 0~1：套餐价 = 单品售价合计 × discount
  final double discount;
  /// 是否上架
  final bool isActive;
  /// 明细：商品 + 数量
  final List<ComboItem> items;
  const Combo({
    required this.id,
    required this.shopId,
    required this.name,
    this.remark,
    this.discount = 1,
    this.isActive = true,
    this.items = const [],
  });

  /// 单品售价合计（按明细里的单价快照 × 数量）
  double get listTotal =>
      items.fold<double>(0, (s, it) => s + it.price * it.qty);

  /// 套餐售价 = 合计 × 折扣率，保留两位
  double get price => (listTotal * discount * 100).round() / 100;

  /// 优惠掉的钱
  double get save => ((listTotal - price) * 100).round() / 100;

  /// 折扣率百分比显示，如 85%
  int get discountPct => (discount * 100).round();

  /// 明细件数合计
  double get totalQty => items.fold<double>(0, (s, it) => s + it.qty);

  Map<String, dynamic> toMap() => {
        'id': id,
        'shop_id': shopId,
        'name': name,
        'remark': remark,
        'discount': discount,
        'is_active': isActive,
        'items': items.map((e) => e.toMap()).toList(),
      };

  factory Combo.fromMap(Map<String, dynamic> m) {
    final raw = m['items'];
    var list = <ComboItem>[];
    if (raw is List) {
      list = raw
          .map((e) => ComboItem.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
    }
    return Combo(
      id: (m['id'] ?? '').toString(),
      shopId: (m['shop_id'] ?? 'local-shop-0001').toString(),
      name: (m['name'] ?? '').toString(),
      remark: m['remark']?.toString(),
      discount: _toD(m['discount'], 1),
      isActive: m['is_active'] != false,
      items: list,
    );
  }

  static double _toD(dynamic v, double def) {
    if (v == null) return def;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? def;
  }
}

/// 套餐明细行
class ComboItem {
  final String productId;
  final String name;
  /// 规格（颜色等），无则为 null
  final String? spec;
  final String unit;
  /// 单价快照（以商品当前售价为准，保存时刷新）
  final double price;
  final double qty;
  const ComboItem({
    required this.productId,
    required this.name,
    this.spec,
    this.unit = '个',
    this.price = 0,
    this.qty = 1,
  });

  Map<String, dynamic> toMap() => {
        'product_id': productId,
        'name': name,
        'spec': spec,
        'unit': unit,
        'price': price,
        'qty': qty,
      };

  factory ComboItem.fromMap(Map<String, dynamic> m) => ComboItem(
        productId: (m['product_id'] ?? '').toString(),
        name: (m['name'] ?? '').toString(),
        spec: m['spec']?.toString(),
        unit: (m['unit'] ?? '个').toString(),
        price: Combo._toD(m['price'], 0),
        qty: Combo._toD(m['qty'], 1),
      );
}
