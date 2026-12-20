class Product {
  final String id;
  final String shopId;
  final String? code;
  final String? barcode;
  final String name;
  final String? spec;
  final String unit;
  final String? category;
  final double purchasePrice;
  final double salePrice;
  final double stock;
  final double stockWarn;
  final bool isActive;

  Product({
    required this.id,
    required this.shopId,
    this.code,
    this.barcode,
    required this.name,
    this.spec,
    this.unit = '个',
    this.category,
    this.purchasePrice = 0,
    this.salePrice = 0,
    this.stock = 0,
    this.stockWarn = 0,
    this.isActive = true,
  });

  factory Product.fromMap(Map<String, dynamic> m) => Product(
        id: m['id'] as String,
        shopId: m['shop_id'] as String,
        code: m['code'] as String?,
        barcode: m['barcode'] as String?,
        name: m['name'] as String,
        spec: m['spec'] as String?,
        unit: (m['unit'] as String?) ?? '个',
        category: m['category'] as String?,
        purchasePrice: _d(m['purchase_price']),
        salePrice: _d(m['sale_price']),
        stock: _d(m['stock']),
        stockWarn: _d(m['stock_warn']),
        isActive: (m['is_active'] as bool?) ?? true,
      );

  Map<String, dynamic> toInsert(String shopId) => {
        'shop_id': shopId,
        'code': code,
        'barcode': barcode,
        'name': name,
        'spec': spec,
        'unit': unit,
        'category': category,
        'purchase_price': purchasePrice,
        'sale_price': salePrice,
        'stock_warn': stockWarn,
        'is_active': isActive,
      };

  bool get isLowStock => stock <= stockWarn;
}

double _d(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}
