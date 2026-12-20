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

  /// 批发价（对应管家婆「批发价」）
  final double wholesalePrice;

  /// 商品类型：普通商品 / 服务 / 组合商品
  final String productType;

  /// 商品性质：来自档案 nature
  final String? nature;

  /// 品牌
  final String? brand;

  /// 型号
  final String? model;

  /// 审核状态：待审核 / 已通过 / 未通过
  final String auditStatus;

  /// 是否开启多规格管理
  final bool multiSpec;
  /// 颜色/规格取值列表（多颜色销售用，如 红/蓝/黑）
  final List<String> colors;

  final double stock;
  /// 多规格商品的分规格库存（规格名 -> 数量），单规格商品为空表
  final Map<String, double> specStocks;
  final double stockWarn;
  final bool isActive;

  /// 商品图片文件名，无图为 null（兼容旧数据，等于 images 的第一张）
  final String? image;

  /// 商品图片文件名列表（最多 8 张）
  final List<String> images;

  /// 产品核心信息（自由文本，最多 500 字）
  final String? coreInfo;

  /// 保质期：生产日期（yyyy-MM-dd，可空）
  final String? prodDate;
  /// 保质期天数（0 表示未设置）
  final int shelfDays;
  /// 多规格商品的分规格生产日期（规格名 -> yyyy-MM-dd）
  final Map<String, String> specDates;
  /// 多规格商品的分规格保质期天数（规格名 -> 天）【旧字段，仅兼容读取】
  final Map<String, int> specShelf;
  /// 到期日（yyyy-MM-dd，可空）：唯一数据源，由用户手动选择
  final String? expDate;
  /// 多规格商品的各规格到期日（规格名 -> yyyy-MM-dd）
  final Map<String, String> specExpire;
  /// 满几件送（0 表示不参与赠送）
  final int buyQty;

  /// 送几件（配合 buyQty，同款赠送）
  final int giftQty;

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
    this.wholesalePrice = 0,
    this.productType = '普通商品',
    this.nature,
    this.brand,
    this.model,
    this.auditStatus = '已通过',
    this.multiSpec = false,
    this.colors = const [],
    this.stock = 0,
    this.specStocks = const {},
    this.stockWarn = 0,
    this.isActive = true,
    this.image,
    this.images = const [],
    this.coreInfo,
    this.prodDate,
    this.shelfDays = 0,
    this.specDates = const {},
    this.specShelf = const {},
    this.expDate,
    this.specExpire = const {},
    this.buyQty = 0,
    this.giftQty = 0,
  });

  factory Product.fromMap(Map<String, dynamic> m) => Product(
        id: (m['id'] ?? '').toString(),
        shopId: (m['shop_id'] ?? 'local-shop-0001').toString(),
        code: m['code']?.toString(),
        barcode: m['barcode']?.toString(),
        name: (m['name'] ?? '').toString(),
        spec: m['spec']?.toString(),
        unit: (m['unit']?.toString()) ?? '个',
        category: m['category']?.toString(),
        purchasePrice: _d(m['purchase_price']),
        salePrice: _d(m['sale_price']),
        wholesalePrice: _d(m['wholesale_price']),
        productType: (m['product_type']?.toString().isNotEmpty ?? false)
            ? m['product_type'].toString()
            : '普通商品',
        nature: _s(m['nature']),
        brand: _s(m['brand']),
        model: _s(m['model']),
        auditStatus: _s(m['audit_status']) ?? '已通过',
        multiSpec: m['multi_spec'] == true,
        colors: _list(m['colors']),
        stock: _d(m['stock']),
        specStocks: _mapD(m['spec_stocks']),
        stockWarn: _d(m['stock_warn']),
        isActive: (m['is_active'] as bool?) ?? true,
        image: (m['image']?.toString().isEmpty ?? true) ? null : m['image']!.toString(),
        images: _imgList(m['images'], m['image']),
        coreInfo: _s(m['core_info']),
        prodDate: _s(m['prod_date']),
        shelfDays: _i(m['shelf_days']),
        specDates: _mapS(m['spec_dates']),
        specShelf: _mapI(m['spec_shelf']),
        expDate: _s(m['exp_date']),
        specExpire: _mapS(m['spec_expire']),
        buyQty: _i(m['buy_qty']),
        giftQty: _i(m['gift_qty']),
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
        'wholesale_price': wholesalePrice,
        'product_type': productType,
        'nature': nature,
        'brand': brand,
        'model': model,
        'audit_status': auditStatus,
        'multi_spec': multiSpec,
        'colors': colors.join(','),
        'spec_stocks': specStocks.isEmpty ? '' : specStocks.entries.map((e) => '${e.key}:${e.value}').join('|'),
        'stock_warn': stockWarn,
        'image': images.isNotEmpty ? images.first : image,
        'images': images.join('|'),
        'core_info': coreInfo,
        'prod_date': prodDate,
        'shelf_days': shelfDays,
        'spec_dates': specDates.isEmpty ? '' : specDates.entries.map((e) => '${e.key}:${e.value}').join('|'),
        'spec_shelf': specShelf.isEmpty ? '' : specShelf.entries.map((e) => '${e.key}:${e.value}').join('|'),
        'exp_date': expDate,
        'spec_expire': specExpire.isEmpty ? '' : specExpire.entries.map((e) => '${e.key}:${e.value}').join('|'),
        'buy_qty': buyQty,
        'gift_qty': giftQty,
        'is_active': isActive,
      };

  bool get isLowStock => stock <= stockWarn;

  // ===== 保质期 =====
  /// 某规格的手动到期日（yyyy-MM-dd）；无则回落到商品级 expDate
  String? expOf(String? spec) {
    final k = (spec ?? '').trim();
    if (k.isNotEmpty && specExpire.containsKey(k)) return specExpire[k];
    return expDate;
  }
  /// 某规格的生产日期（旧字段，仅兼容读取）；无则回落到商品级 prodDate
  String? dateOf(String? spec) {
    final k = (spec ?? '').trim();
    if (k.isNotEmpty && specDates.containsKey(k)) return specDates[k];
    return prodDate;
  }
  /// 某规格的保质期天数；无则回落到商品级 shelfDays
  int shelfOf(String? spec) {
    final k = (spec ?? '').trim();
    if (k.isNotEmpty && specShelf.containsKey(k)) return specShelf[k] ?? 0;
    return shelfDays;
  }
  /// 某规格的到期日：优先用手动选择的到期日；没有则用旧数据（生产日期+保质期天数）换算
  DateTime? expireOf(String? spec) {
    final e = expOf(spec);
    if (e != null && e.trim().isNotEmpty) {
      final p = DateTime.tryParse(e.trim());
      if (p != null) return DateTime(p.year, p.month, p.day);
    }
    final d = dateOf(spec);
    final days = shelfOf(spec);
    if (d == null || d.trim().isEmpty || days <= 0) return null;
    final p = DateTime.tryParse(d.trim());
    if (p == null) return null;
    return DateTime(p.year, p.month, p.day).add(Duration(days: days));
  }
  /// 该商品是否有任何一条规格填了保质期
  bool get hasAnyShelf =>
      expireOf(null) != null ||
      {...specDates.keys, ...specExpire.keys}.any((k) => expireOf(k) != null);


  /// 是否按规格单独管理库存
  bool get hasSpecStock => specStocks.isNotEmpty;

  /// 取某规格的库存；无该规格记录时返回 0
  double stockOf(String? spec) {
    final k = (spec ?? '').trim();
    if (k.isEmpty) return stock;
    return specStocks[k] ?? 0;
  }

  /// 多规格库存合计（单规格商品回落到 stock）
  double get specStockTotal {
    if (specStocks.isEmpty) return stock;
    double t = 0;
    for (final v in specStocks.values) {
      t += v;
    }
    return t;
  }

  /// 逐规格库存展示文本，如「晨露粉黛 3 / 枫糖焙茶 3」
  String get specStockText {
    if (specStocks.isEmpty) return '';
    return specStocks.entries.map((e) => '${e.key} ${_fmt(e.value)}').join(' / ');
  }



  /// 是否可按颜色分别销售
  bool get hasColors => colors.isNotEmpty;

  /// 是否配置了满几送几
  bool get hasGiftRule => buyQty > 0 && giftQty > 0;

  /// 按购买数量算出应赠送的数量（同款赠送，向下取整的倍数）
  int giftFor(double qty) {
    if (!hasGiftRule || qty <= 0) return 0;
    final times = (qty / buyQty).floor();
    if (times <= 0) return 0;
    return times * giftQty;
  }

  /// 赠送规则文案，如 满6盒送1盒，未配置返回空串
  String get giftRuleText {
    if (!hasGiftRule) return '';
    return '满$buyQty$unit送$giftQty$unit';
  }
}

String? _s(dynamic v) {
  final s = v?.toString();
  if (s == null || s.isEmpty || s == 'null') return null;
  return s;
}

double _d(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}

int _i(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toInt();
  final i = int.tryParse(v.toString());
  if (i != null) return i;
  return double.tryParse(v.toString())?.toInt() ?? 0;
}
String _fmt(double v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  return v.toStringAsFixed(2);
}

/// 解析规格库存：支持 Map，或「红:3|蓝:5」「红:3,蓝:5」字符串
/// 解析「规格名->字符串」映射：支持 Map 或 'a:2026-01-01|b:2026-02-02'
Map<String, String> _mapS(dynamic v) {
  final out = <String, String>{};
  if (v == null) return out;
  if (v is Map) {
    v.forEach((k, val) {
      final kk = k.toString().trim();
      if (kk.isEmpty) return;
      final s = val?.toString().trim() ?? '';
      if (s.isNotEmpty) out[kk] = s;
    });
    return out;
  }
  final s = v.toString().trim();
  if (s.isEmpty || s == 'null') return out;
  for (final part in s.split('|')) {
    final i = part.lastIndexOf(':');
    if (i <= 0) continue;
    final kk = part.substring(0, i).trim();
    if (kk.isEmpty) continue;
    final vv = part.substring(i + 1).trim();
    if (vv.isNotEmpty) out[kk] = vv;
  }
  return out;
}
/// 解析「规格名->整数」映射：支持 Map 或 'a:365|b:1095'
Map<String, int> _mapI(dynamic v) {
  final out = <String, int>{};
  if (v == null) return out;
  if (v is Map) {
    v.forEach((k, val) {
      final kk = k.toString().trim();
      if (kk.isEmpty) return;
      final n = _i(val);
      if (n > 0) out[kk] = n;
    });
    return out;
  }
  final s = v.toString().trim();
  if (s.isEmpty || s == 'null') return out;
  for (final part in s.split('|')) {
    final i = part.lastIndexOf(':');
    if (i <= 0) continue;
    final kk = part.substring(0, i).trim();
    if (kk.isEmpty) continue;
    final n = _i(part.substring(i + 1).trim());
    if (n > 0) out[kk] = n;
  }
  return out;
}

Map<String, double> _mapD(dynamic v) {
  final out = <String, double>{};
  if (v == null) return out;
  if (v is Map) {
    v.forEach((k, val) {
      final kk = k.toString().trim();
      if (kk.isEmpty) return;
      out[kk] = _d(val);
    });
    return out;
  }
  final s = v.toString().trim();
  if (s.isEmpty || s == 'null') return out;
  for (final part in s.split(RegExp(r'[|,]'))) {
    final i = part.lastIndexOf(':');
    if (i <= 0) continue;
    final kk = part.substring(0, i).trim();
    if (kk.isEmpty) continue;
    out[kk] = _d(part.substring(i + 1).trim());
  }
  return out;
}

/// 读取商品图片名列表：优先 images（| 分隔），旧数据回退单图 image 字段，最多 8 张
List<String> _imgList(dynamic images, dynamic single) {
  final out = <String>[];
  void addAll(dynamic v) {
    for (final e in _list(v)) {
      if (!out.contains(e)) out.add(e);
    }
  }

  addAll(images);
  addAll(single);
  return out.length > 8 ? out.sublist(0, 8) : out;
}

List<String> _list(dynamic v) {
  if (v == null) return const [];
  if (v is List) {
    return v
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }
  final s = v.toString().trim();
  if (s.isEmpty || s == 'null') return const [];
  return s
      .split(RegExp(r'[,，/|]'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
}
