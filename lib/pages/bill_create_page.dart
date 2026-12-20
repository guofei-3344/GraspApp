import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/bill.dart';
import '../models/combo.dart';
import '../models/partner.dart';
import '../models/product.dart';
import 'bill_list_page.dart';
import 'scan_page.dart';
import 'text_scan_page.dart';
import '../widgets/picker_sheet.dart';
import '../widgets/product_thumb.dart';
import '../widgets/no_share_menu.dart';
import '../services/bill_service.dart';
import '../services/combo_service.dart';
import '../services/local_db.dart';
import '../services/partner_service.dart';
import '../services/ocr_service.dart';
import '../services/product_service.dart';
import '../services/shop_service.dart';
import '../utils/format.dart';

/// 一行草稿明细
class _Draft {
  _Draft(this.product, {this.color});

  final Product product;

  /// 选中的颜色（无颜色商品为 null）
  String? color;
  double qty = 1;
  double price = 0;

  /// 单品折扣 0~1，1 = 不打折
  double discount = 1;

  /// 本行是否为赠品行（赠品单价 0 元、不参与金额计算，但照扣库存）
  bool isGift = false;
  /// 赠品行指向的主行 key（非赠品行时为 null）
  String? giftOf;
  /// 主行上手动填写的赠送数量（默认 0 = 不送）
  double giftQty = 0;

  /// 套餐展开行：不参与「几赠几」自动赠送，也不参与赠品抵扣
  bool isComboItem = false;

  double get amount => isGift ? 0 : qty * price * discount;

  /// 去重键：同商品不同颜色视为两行
  String get key => "${product.id}#${color ?? ""}";

  /// 展示名称（带颜色）
  String get displayName {
    final c = color;
    if (c != null && c.isNotEmpty) return "${product.name}（$c）";
    return product.name;
  }
}

/// 开单页：销售出库 / 采购入库（仿管家婆单据样式）
class BillCreatePage extends StatefulWidget {
  const BillCreatePage({super.key, this.type = 'sale', this.editBill});

  /// 'sale' 销售 | 'purchase' 采购
  final String type;

  /// 传入则进入「修改订单」模式：预填原单内容，保存时先作废旧单再生成新单
  final Bill? editBill;

  @override
  State<BillCreatePage> createState() => _BillCreatePageState();
}

class _BillCreatePageState extends State<BillCreatePage> {
  final _paidCtrl = TextEditingController(text: '0');
  final _remarkCtrl = TextEditingController();
  final _discountCtrl = TextEditingController(text: '100');

  String? _shopId;
  List<_Draft> _items = [];
  List<Partner> _partners = [];
  Partner? _partner;
  double _partnerDebt = 0;

  /// 客户历史首次成交价：product_id -> 单价
  Map<String, double> _histPrice = <String, double>{};
  bool _loading = true;
  bool _saving = false;
  String _payType = '现金';
  List<Bill> _recent = [];

  bool get _isSale => widget.type == 'sale';

  /// 销售退货单
  bool get _isReturn => widget.type == 'return';
  String get _title => _isReturn ? '销售退货单' : (_isSale ? '销售出库单' : '采购入库单');

  /// 修改订单模式下的标题
  String get _pageTitle {
    if (widget.editBill == null) return _title;
    return '修改' + (_isReturn ? '退货单' : (_isSale ? '销售单' : '采购单'));
  }

  String get _typeCode => _isReturn ? 'TH' : (_isSale ? 'XS' : 'PU');

  List<String> get _payTypes => (_isSale || _isReturn)
      ? ['现金', '微信', '支付宝', '银行卡', '挂账']
      : ['现金', '微信', '支付宝', '银行卡', '月结'];

  // ---------- 金额派生 ----------
  /// 商品小计（已含单品折扣）
  double get _subTotal => _items.fold<double>(0, (s, d) => s + d.amount);

  /// 整单折扣率 0~1
  double get _discountRate {
    final v = double.tryParse(_discountCtrl.text.trim()) ?? 100;
    final r = v / 100;
    if (r < 0) return 0;
    if (r > 1) return 1;
    return r;
  }

  /// 应收金额（整单折扣后）
  double get _total => (_subTotal * _discountRate * 100).round() / 100;

  /// 整单折扣优惠掉的金额
  double get _discountOff => _subTotal - _total;

  /// 商品件数合计（含赠品）
  double get _qtyTotal => _items.fold<double>(0, (s, d) => s + d.qty);
  /// 明细种类数（不含赠品）
  int get _kindCount => _items.where((d) => !d.isGift).length;

  double get _paid => double.tryParse(_paidCtrl.text.trim()) ?? 0;

  double get _unpaid {
    final v = _total - _paid;
    return v < 0 ? 0 : v;
  }

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _paidCtrl.dispose();
    _remarkCtrl.dispose();
    _discountCtrl.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    try {
      _shopId = await ShopService.requireShopId();
      _partners = await PartnerService.list(
        _shopId!,
        type: (_isSale || _isReturn) ? 'customer' : 'supplier',
      );
      await _loadRecent();
      await _prefillFromEditBill();
    } catch (e) {
      _toast('初始化失败：$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 修改订单模式：把原单的客户、已收金额、商品明细预填到表单
  Future<void> _prefillFromEditBill() async {
    final src = widget.editBill;
    if (src == null) return;
    // 客户
    if (src.partnerId != null && src.partnerId!.isNotEmpty) {
      for (final p in _partners) {
        if (p.id == src.partnerId) {
          _partner = p;
          break;
        }
      }
    }
    // 已收金额
    _paidCtrl.text = src.paidAmount.toStringAsFixed(2);
    // 备注里去掉系统自动加的「结算方式 / 整单折扣」前缀
    final rm = src.remark ?? '';
    final cleaned = rm
        .split('　')
        .where((s) => !s.startsWith('结算方式：') && !s.startsWith('整单折扣'))
        .join('　');
    if (cleaned.trim().isNotEmpty) _remarkCtrl.text = cleaned.trim();
    // 明细
    final allProducts = await ProductService.list(_shopId!);
    final byId = <String, Product>{for (final p in allProducts) p.id: p};
    final drafts = <_Draft>[];
    for (final it in src.items) {
      final prod = byId[it.productId];
      if (prod == null) continue;
      final d = _Draft(prod, color: it.spec);
      d.qty = it.qty;
      d.price = it.price;
      drafts.add(d);
    }
    _items = drafts;
    if (mounted) setState(() {});
  }

  Future<void> _loadRecent() async {
    if (_shopId == null) return;
    try {
      final all = await BillService.list(_shopId!, type: widget.type);
      final list = all.take(6).toList(growable: false);
      if (mounted) setState(() => _recent = list);
    } catch (_) {}
  }

  String _ocrErrorMsg() {
    final e = OcrService.lastError ?? '';
    if (e == 'CAMERA_UNAVAILABLE') return '相机不可用，请改用「从相册选择」';
    if (e.startsWith('GALLERY_FAIL')) return '相册打开失败，请重试';
    if (e == 'NO_TEXT') return '图片里没找到文字，请换一张更清晰的图';
    if (e.startsWith('OCR_FAIL')) return '识别失败，请重试或换图';
    return '未识别到文字，请换一张更清晰的图片';
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ---------------- 选商品 ----------------
  /// 选择颜色 / 规格（无颜色商品直接返回 null）
  /// 返回：规格 -> 销售数量（同一弹窗内可为每个规格分别加减数量）
  Future<Map<String, int>?> _pickColor(Product p) async {
    // 无颜色/规格的商品：直接按 1 件加入，不走弹窗
    if (p.colors.isEmpty) return <String, int>{'': 1};
    final qtyMap = <String, int>{};
    for (final c in p.colors) {
      qtyMap[c] = 0;
    }
    var selected = p.colors.first;
    final result = await showDialog<Map<String, int>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setSt) => Align(
          alignment: const Alignment(0, -0.45),
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 330,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.18),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "选择颜色 / 规格 - ${p.name}",
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: p.colors.map((c) {
                          final q = qtyMap[c] ?? 0;
                          final isSel = c == selected;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: InkWell(
                              onTap: () => setSt(() => selected = c),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: isSel
                                      ? const Color(0xFFEFF6FF)
                                      : const Color(0xFFF7F8FA),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: isSel
                                        ? const Color(0xFFE11D2E)
                                        : const Color(0xFFE5E7EB),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        c,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: isSel
                                              ? const Color(0xFFE11D2E)
                                              : const Color(0xFF111827),
                                        ),
                                      ),
                                    ),
                                    _qtyStep(
                                      minus: true,
                                      enabled: q > 0,
                                      onTap: () => setSt(() {
                                        selected = c;
                                        qtyMap[c] = (qtyMap[c] ?? 0) - 1;
                                        if (qtyMap[c]! < 0) qtyMap[c] = 0;
                                      }),
                                    ),
                                    Container(
                                      width: 34,
                                      alignment: Alignment.center,
                                      child: Text(
                                        '$q',
                                        style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    _qtyStep(
                                      minus: false,
                                      enabled: true,
                                      onTap: () => setSt(() {
                                        selected = c;
                                        qtyMap[c] = (qtyMap[c] ?? 0) + 1;
                                      }),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: TextButton(
                          onPressed: () => Navigator.pop(ctx, null),
                          child: const Text('取消',
                              style: TextStyle(color: Color(0xFF6B7280))),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFE11D2E),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed: () {
                            final picked = <String, int>{};
                            qtyMap.forEach((k, v) {
                              if (v > 0) picked[k] = v;
                            });
                            if (picked.isEmpty) {
                              // 没点数量时，默认把当前选中的规格加 1
                              picked[selected] = 1;
                            }
                            Navigator.pop(ctx, picked);
                          },
                          child: const Text('确定添加',
                              style: TextStyle(
                                  fontSize: 14, fontWeight: FontWeight.w600)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return result;
  }

  Widget _qtyStep(
      {required bool minus,
      required bool enabled,
      required VoidCallback onTap}) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: enabled ? Colors.white : const Color(0xFFF0F0F0),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFD1D5DB)),
        ),
        child: Icon(
          minus ? Icons.remove : Icons.add,
          size: 16,
          color: enabled ? const Color(0xFFE11D2E) : const Color(0xFFC0C0C0),
        ),
      ),
    );
  }

  /// 按规格数量加入明细
  Future<void> _addProductByColors(Product p) async {
    // 退货：只能退该客户买过且未退完的商品
    double? cap;
    if (_isReturn) {
      if (_partner == null) {
        _toast('请先选择客户');
        return;
      }
      final sold = await BillService.soldItemsOfPartner(_shopId!, _partner!.id);
      final info = sold[p.id];
      final remain = (info?['remain'] ?? 0).toDouble();
      if (info == null || remain <= 0) {
        _toast('${p.name} 不是该客户买过的商品，不能退');
        return;
      }
      cap = remain;
    }
    final qtyByColor = await _pickColor(p);
    if (qtyByColor == null || qtyByColor.isEmpty) return;
    if (cap != null) {
      final already = _items
          .where((d) => d.product.id == p.id)
          .fold<double>(0, (s, d) => s + d.qty);
      final add =
          qtyByColor.values.fold<double>(0, (s, v) => s + (v <= 0 ? 0 : v));
      if (already + add > cap + 1e-9) {
        final left = (cap - already).clamp(0, cap);
        _toast(
            '${p.name} 最多可退 ${Fmt.qty(left)}${p.unit}（已在明细 ${Fmt.qty(already)}）');
        return;
      }
    }
    setState(() {
      qtyByColor.forEach((color, addQty) {
        if (addQty <= 0) return;
        final c = color.isEmpty ? null : color;
        final key = "${p.id}#${c ?? ""}";
        final exist = _items.where((d) => d.key == key).toList();
        if (exist.isNotEmpty) {
          exist.first.qty += addQty;
        } else {
          final d = _Draft(p, color: c);
          final locked = _histPrice[p.id];
          if ((_isSale || _isReturn) && locked != null && locked > 0) {
            // 该客户以前买过这个商品：沿用第一次下单时锁定的单价
            d.price = locked;
          } else {
            d.price = (_isSale || _isReturn)
                ? (p.wholesalePrice > 0 ? p.wholesalePrice : p.salePrice)
                : p.purchasePrice;
          }
          d.qty = addQty.toDouble();
          _items.add(d);
        }
      });
    });
    _recalcGift();
  }

  // ---------------- 套餐 ----------------
  /// 选套餐：把套餐明细逐件展开成普通商品行，单价按「明细单价 × 折扣率」，
  /// 尾差补到最后一行，保证行金额合计 = 套餐价。
  Future<void> _pickCombo() async {
    if (_shopId == null) return;
    if (!_isSale) {
      _toast('只有销售单可以加套餐');
      return;
    }
    final combos = await ComboService.list(_shopId!, onlyActive: true);
    if (combos.isEmpty) {
      _toast('还没有套餐，请先到「套餐」页新建');
      return;
    }
    final picked = await showModalBottomSheet<Combo>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ComboPickerSheet(combos: combos),
    );
    if (picked == null) return;
    await _addCombo(picked);
  }

  /// 把一个套餐加入明细
  Future<void> _addCombo(Combo combo) async {
    if (combo.items.isEmpty) {
      _toast('该套餐没有商品明细');
      return;
    }
    final prods = await ProductService.list(_shopId!, onlyActive: false);
    final byId = <String, Product>{for (final p in prods) p.id: p};
    // 缺货提示（不阻止）
    final short = <String>[];
    for (final it in combo.items) {
      final p = byId[it.productId];
      if (p == null) continue;
      final have = it.spec != null && it.spec!.isNotEmpty
          ? p.stockOf(it.spec!)
          : p.specStockTotal;
      if (have < it.qty) short.add('${p.name} 仅剩 ${Fmt.qty(have)}${p.unit}');
    }
    // 计算每行分摊单价（明细单价 × 折扣率）
    final priced = <MapEntry<ComboItem, double>>[];
    double sum = 0;
    for (final it in combo.items) {
      if (!byId.containsKey(it.productId)) continue;
      final up = ((it.price * combo.discount) * 100).round() / 100;
      priced.add(MapEntry(it, up));
      sum += up * it.qty;
    }
    if (priced.isEmpty) {
      _toast('该套餐内商品已全部被删除');
      return;
    }
    // 尾差补到最后一行
    final target = combo.price;
    final diff = ((target - sum) * 100).round() / 100;
    if (diff.abs() >= 0.01) {
      final last = priced.last;
      priced[priced.length - 1] =
          MapEntry(last.key, ((last.value + diff / last.key.qty) * 100).round() / 100);
    }
    setState(() {
      for (final e in priced) {
        final it = e.key;
        final p = byId[it.productId]!;
        final c = (it.spec != null && it.spec!.isNotEmpty) ? it.spec : null;
        final key = "${p.id}#${c ?? ""}";
        final exist = _items.where((d) => d.key == key).toList();
        if (exist.isNotEmpty) {
          exist.first.qty += it.qty;
        } else {
          final d = _Draft(p, color: c);
          d.price = e.value;
          d.qty = it.qty;
          d.discount = 1; // 折扣已计入单价
          d.isComboItem = true; // 套餐展开行：不参与赠品抵扣
          _items.add(d);
        }
      }
    });
    // 注意：套餐行不触发几赠几自动规则
    if (short.isNotEmpty) {
      _toast('套餐已加入（${short.join("、")}）');
    } else {
      _toast('套餐「${combo.name}」已加入，共 ${combo.items.length} 件商品');
    }
  }

  Future<void> _pickProduct() async {
    if (_shopId == null) return;
    Set<String>? allowed;
    Map<String, double>? remain;
    if (_isReturn) {
      if (_partner == null) {
        _toast('请先选择客户，才能退该客户买过的商品');
        return;
      }
      final sold = await BillService.soldItemsOfPartner(_shopId!, _partner!.id);
      allowed = sold.keys.toSet();
      remain = sold.map((k, v) => MapEntry(k, (v['remain'] ?? 0).toDouble()));
    }
    final picked = await showModalBottomSheet<List<Product>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ProductPickerSheet(
        shopId: _shopId!,
        partnerId: _isReturn ? null : _partner?.id,
        allowedIds: allowed,
        remainOf: remain,
        onlySellable: _isReturn,
      ),
    );
    if (picked == null || picked.isEmpty) return;
    var ok = 0;
    for (final p in picked) {
      final before = _items.length;
      await _addProductByColors(p);
      if (_items.length > before) {
        ok++;
      } else if (p.colors.isNotEmpty) {
        // 有颜色商品：可能只是累加到已有明细行，也算成功
        final has = _items.any((d) => d.product.id == p.id);
        if (has) ok++;
      }
    }
    if (ok == 0) {
      _toast('没有商品被加入，请重试');
    } else if (ok > 1) {
      _toast("已添加 $ok 种商品");
    }
  }

  /// 扫码加商品
  Future<void> _scanAdd() async {
    if (_shopId == null) return;
    final code = await _askBarcode();
    if (code == null || code.trim().isEmpty) return;
    try {
      final p = await ProductService.findByBarcode(_shopId!, code.trim());
      if (p == null) {
        _toast('未找到条码：$code');
        return;
      }
      await _addProductByColors(p);
    } catch (e) {
      _toast('查询失败：$e');
    }
  }

  Future<String?> _askBarcode() async {
    final r = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const ScanPage()),
    );
    return r;
  }

  // ---------------- 选往来单位 ----------------
  Future<void> _pickPartner() async {
    if (_partners.isEmpty) {
      final added = await _addPartner();
      if (added == null) return;
      setState(() => _partner = added);
      await _refreshDebt();
      return;
    }
    final p = await showModalBottomSheet<Partner>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PartnerPickerSheet(
        partners: _partners,
        debtOf: _debtOf,
        isSale: _isSale,
        isReturn: _isReturn,
        onAdd: () async {
          final np = await _addPartner();
          return np;
        },
      ),
    );
    if (p == null) {
      setState(() {
        _partner = null;
        _partnerDebt = 0;
        _histPrice = <String, double>{};
      });
      return;
    }
    if (!_partners.any((e) => e.id == p.id)) _partners.add(p);
    setState(() => _partner = p);
    await _refreshDebt();
  }

  double _debtOf(Partner p) {
    final row = LocalDb.I.findById('partners', p.id);
    final v = row?['balance'];
    if (v is num) return v.toDouble();
    return double.tryParse('${v ?? 0}') ?? 0;
  }

  Future<void> _refreshDebt() async {
    final p = _partner;
    if (p == null) {
      if (mounted) {
        setState(() {
          _partnerDebt = 0;
          _histPrice = <String, double>{};
        });
      }
      return;
    }
    final d = _debtOf(p);
    // 同步加载该客户每个商品的首次成交价（锁定价格）
    Map<String, double> hp = <String, double>{};
    if (_shopId != null) {
      try {
        hp = await BillService.firstPricesOfPartner(_shopId!, p.id);
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _partnerDebt = d;
        _histPrice = hp;
      });
    }
  }

  Future<Partner?> _addPartner() async {
    final ctrl = TextEditingController();
    final contactCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addrCtrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: Text(_isSale ? '新增客户' : '新增供应商'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.document_scanner_outlined, size: 18),
                label: const Text('扫描识别客户信息'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFE11D2E),
                  side: const BorderSide(color: Color(0xFFE11D2E)),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                onPressed: () async {
                  final r = await _scanForPartner(dlgCtx);
                  if (r == null) return;
                  if (r['name']!.isNotEmpty) ctrl.text = r['name']!;
                  if ((r['contact'] ?? '').isNotEmpty)
                    contactCtrl.text = r['contact']!;
                  if (r['phone']!.isNotEmpty) phoneCtrl.text = r['phone']!;
                  if ((r['address'] ?? '').isNotEmpty)
                    addrCtrl.text = r['address']!;
                  setState(() {});
                },
              ),
            ),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: '名称'),
            ),
            TextField(
              controller: contactCtrl,
              decoration: const InputDecoration(labelText: '联系人（可选）'),
            ),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: '电话（可选）'),
            ),
            TextField(
              controller: addrCtrl,
              decoration: const InputDecoration(labelText: '地址（可选）'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(ctrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) {
      _laterDispose(ctrl);
      _laterDispose(contactCtrl);
      _laterDispose(phoneCtrl);
      _laterDispose(addrCtrl);
      return null;
    }
    try {
      final p = await PartnerService.create(
        _shopId!,
        Partner(
          id: '',
          shopId: _shopId!,
          type: (_isSale || _isReturn) ? 'customer' : 'supplier',
          name: name,
          contact:
              contactCtrl.text.trim().isEmpty ? null : contactCtrl.text.trim(),
          phone: phoneCtrl.text.trim().isEmpty ? null : phoneCtrl.text.trim(),
          address: addrCtrl.text.trim().isEmpty ? null : addrCtrl.text.trim(),
        ),
      );
      _partners.add(p);
      return p;
    } catch (e) {
      _toast('新增失败：$e');
      return null;
    } finally {
      _laterDispose(ctrl);
      _laterDispose(contactCtrl);
      _laterDispose(phoneCtrl);
      _laterDispose(addrCtrl);
    }
  }

  /// 扫描识别客户信息：弹选择拍照/相册 → OCR → 解析名称与电话
  Future<Map<String, String>?> _scanForPartner(BuildContext dlgCtx) async {
    final src = await showModalBottomSheet<String>(
      context: dlgCtx,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.document_scanner_outlined),
              title: const Text('扫描识别文字/数字'),
              subtitle: const Text("自动识别名称、联系人、电话、地址"),
              onTap: () => Navigator.of(sheetCtx).pop('textscan'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('拍照识别'),
              onTap: () => Navigator.of(sheetCtx).pop('camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('从相册选择'),
              onTap: () => Navigator.of(sheetCtx).pop('gallery'),
            ),
          ],
        ),
      ),
    );
    if (src == null) return null;
    if (src == 'textscan') {
      final text = await Navigator.of(dlgCtx).push<String>(
        MaterialPageRoute(
            builder: (_) => const TextScanPage(title: '扫描识别客户信息')),
      );
      if (text == null || text.trim().isEmpty) return null;
      final r = OcrService.parsePartner(text);
      _toast("识别完成：" +
          (r["name"] ?? "") +
          " " +
          (r["contact"] ?? "") +
          " " +
          (r["phone"] ?? ""));
      return r;
    }
    _toast('正在识别中…');
    final text = src == 'camera'
        ? await OcrService.captureAndRecognize()
        : await OcrService.pickAndRecognize();
    if (text == null || text.trim().isEmpty) {
      _toast(_ocrErrorMsg());
      return null;
    }
    final r = OcrService.parsePartner(text);
    _toast("识别完成：" +
        (r["name"] ?? "") +
        " " +
        (r["contact"] ?? "") +
        " " +
        (r["phone"] ?? ""));
    return r;
  }

  /// 延迟一帧再 dispose，避免弹窗路由卸载期间 EditableText 还持有引用导致断言
  void _laterDispose(TextEditingController c) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        c.dispose();
      } catch (_) {}
    });
  }

  // ---------------- 明细编辑 ----------------
  void _stepQty(_Draft d, double delta) {
    if (d.isGift) return;
    final v = d.qty + delta;
    if (v <= 0) return;
    setState(() => d.qty = v);
    _recalcGift();
  }

  Future<void> _editQty(_Draft d) async {
    if (d.isGift) return;
    final r = await _askNumber('数量（${d.product.unit}）', d.qty, decimal: true);
    if (r == null || r <= 0) return;
    setState(() => d.qty = r);
    _recalcGift();
  }

  // ---------------- 几赠几：自动计算赠品行 ----------------
  /// 按商品档案里的「买满 N 件送 M 件」重新计算赠品行。
  /// 若该行已手动点「赠送」填过数量，则以手动值为准，不再自动改。
  void _recalcGift() {
    for (final d in _items) {
      if (d.isGift) continue;
      if (d.isComboItem) continue; // 套餐展开行不参与几赠几
      if (d.giftQty > 0) continue; // 手动填过，跳过自动规则
      final rule = d.product.giftFor(d.qty);
      if (rule > 0) {
        d.giftQty = rule.toDouble();
        _syncGiftRow(d);
      }
    }
  }
Future<void> _editPrice(_Draft d) async {
    final r = await _askNumber('单价', d.price, decimal: true);
    if (r == null || r < 0) return;
    setState(() => d.price = r);
  }

  // ---------------- 赠送（手动填写赠送数量） ----------------
  Future<void> _editGift(_Draft d) async {
    final r = await _askNumber('赠送数量（${d.product.unit}）', 0,
        decimal: true);
    if (r == null) return;
    setState(() => d.giftQty = r < 0 ? 0 : r);
    _syncGiftRow(d);
  }

  /// 根据主行填写的赠送数量，同步对应的赠品行（0 元、照扣库存）
  void _syncGiftRow(_Draft d) {
    final key = d.key;
    _items.removeWhere((x) => x.isGift && x.giftOf == key && d.giftQty <= 0);
    if (d.giftQty <= 0) return;
    final exist = _items.where((x) => x.isGift && x.giftOf == key).toList();
    if (exist.isNotEmpty) {
      exist.first.qty = d.giftQty;
    } else {
      final g = _Draft(d.product, color: d.color);
      g.isGift = true;
      g.giftOf = key;
      g.price = 0;
      g.qty = d.giftQty;
      _items.add(g);
    }
  }


  /// 单品折扣（管家婆的叫法：折扣）
  Future<void> _editDiscount(_Draft d) async {
    final cur = (d.discount * 100).round();
    final r = await showModalBottomSheet<int>(
      context: context,
      builder: (dlgCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  const Text('单品折扣',
                      style:
                          TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Text(d.product.name,
                      style:
                          TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                ],
              ),
            ),
            const Divider(height: 1),
            for (final v in [100, 98, 95, 90, 88, 85, 80, 70])
              RadioListTile<int>(
                dense: true,
                value: v,
                // ignore: deprecated_member_use
                groupValue: cur,
                title: Text('$v 折（${v}%）'),
                // ignore: deprecated_member_use
                onChanged: (x) => Navigator.of(dlgCtx).pop(x),
              ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.edit, size: 18),
              title: const Text('自定义折扣…'),
              onTap: () async {
                Navigator.of(dlgCtx).pop();
                final n = await _askNumber('折扣（1~100）', cur.toDouble());
                if (n == null) return;
                final pct = n.clamp(0, 100) / 100;
                setState(() => d.discount = pct);
              },
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
    if (r != null) setState(() => d.discount = r / 100);
  }

  /// 整单折扣
  Future<void> _pickOrderDiscount() async {
    final cur = ((_discountRate * 100) * 10).round() / 10;
    final r = await showModalBottomSheet<double>(
      context: context,
      builder: (dlgCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('整单折扣',
                    style:
                        TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              ),
            ),
            const Divider(height: 1),
            for (final v in [100.0, 98.0, 95.0, 90.0, 85.0, 80.0])
              ListTile(
                dense: true,
                title: Text(v == 100
                    ? '不打折（100%）'
                    : '${v.toInt()}%（减 ${(100 - v).toInt()}%）'),
                trailing: (cur - v).abs() < 0.01
                    ? const Icon(Icons.check, size: 18, color: Colors.blue)
                    : null,
                onTap: () => Navigator.of(dlgCtx).pop(v),
              ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.edit, size: 18),
              title: const Text('自定义折扣…'),
              onTap: () async {
                Navigator.of(dlgCtx).pop();
                final n = await _askNumber('折扣百分比（1~100）', cur);
                if (n == null) return;
                final pct = n.clamp(0, 100);
                _discountCtrl.text = pct == pct.roundToDouble()
                    ? pct.toInt().toString()
                    : '$pct';
                setState(() {});
              },
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
    if (r != null) {
      _discountCtrl.text = r == r.roundToDouble() ? r.toInt().toString() : '$r';
      setState(() {});
    }
  }

  Future<void> _pickPayType() async {
    final r = await showModalBottomSheet<String>(
      context: context,
      builder: (dlgCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('结算方式',
                    style:
                        TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              ),
            ),
            const Divider(height: 1),
            for (final t in _payTypes)
              ListTile(
                dense: true,
                title: Text(t),
                trailing: t == _payType
                    ? const Icon(Icons.check, size: 18, color: Colors.blue)
                    : null,
                onTap: () => Navigator.of(dlgCtx).pop(t),
              ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
    if (r != null) setState(() => _payType = r);
  }

  Future<double?> _askNumber(String label, double init,
      {bool decimal = true}) async {
    final ctrl = TextEditingController(
      text: init <= 0
          ? ''
          : (init == init.roundToDouble()
              ? init.toInt().toString()
              : init.toString()),
    );
    ctrl.selection =
        TextSelection(baseOffset: 0, extentOffset: ctrl.text.length);
    final r = await showDialog<double>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: Text(label),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.numberWithOptions(decimal: decimal),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
          ],
          onSubmitted: (v) => Navigator.of(dlgCtx).pop(double.tryParse(v)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dlgCtx).pop(double.tryParse(ctrl.text)),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    // 不在弹窗路由卸载期间立即 dispose（会导致 EditableText deactivate 时碰
    // _dependents.isEmpty 断言），延迟到下一帧之后释放。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ctrl.dispose();
    });
    return r;
  }

  Future<bool> _confirmDialog(String title, String content,
      {String ok = '确定'}) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(true),
            child: Text(ok),
          ),
        ],
      ),
    );
    return r == true;
  }

  // ---------------- 保存 ----------------
  Future<void> _save() async {
    if (_items.isEmpty) {
      _toast('请先添加商品');
      return;
    }
    if (_isSale) {
      // 库存不足也允许开单（先出库后补货），仅做提醒，不阻断保存
      final shortList = _items.where((d) => d.qty > d.product.stock).toList();
      if (shortList.isNotEmpty) {
        final names = shortList
            .map((d) =>
                '${d.product.name}（库存 ${Fmt.qty(d.product.stock)}${d.product.unit}）')
            .join('、');
        final ok = await _confirmDialog(
          '库存不足提醒',
          '以下商品库存不够：\n$names\n\n仍要开单吗？（开单后库存会变为负数）',
        );
        if (!ok) return;
      }
    }
    // 采购入库：若商品当前库存为负，入库数量会自动抵扣负库存
    if (widget.type == 'purchase') {
      final negLines = <String>[];
      // 按商品聚合（同商品多规格会拆成多行，需要累加数量后统一计算）
      final agg = <String, List<dynamic>>{};
      for (final d in _items) {
        final key = d.product.id;
        final row = agg[key];
        if (row == null) {
          agg[key] = [d.product, d.qty];
        } else {
          row[1] = (row[1] as double) + d.qty;
        }
      }
      for (final row in agg.values) {
        final prod = row[0];
        final qty = row[1] as double;
        final stock = (prod.stock as num).toDouble();
        if (stock < 0) {
          final after = stock + qty;
          final offset = stock.abs() > qty ? qty : stock.abs();
          negLines.add('${prod.name} 现负库存 '
              '${Fmt.qty(stock)}${prod.unit}，'
              '入库 ${Fmt.qty(qty)}${prod.unit}（其中 ${Fmt.qty(offset)}${prod.unit} 用于抵扣），'
              '入库后库存 ${Fmt.qty(after)}${prod.unit}');
        }
      }
      if (negLines.isNotEmpty) {
        final ok = await _confirmDialog(
          '负库存抵扣提醒',
          negLines.join('\n') + '\n\n入库数量会先抵扣负库存，多出的部分才计入正库存。\n确认入库吗？',
          ok: '确认入库',
        );
        if (!ok) return;
      }
    }
    if (_paid > _total + 0.001) {
      _toast(
          '${(_isSale || _isReturn) ? '已退' : '已付'}金额不能大于退货金额 ¥${Fmt.money(_total)}');
      return;
    }
    // 没选客户却有欠款 —— 提醒（否则这笔欠款不属于任何人）
    if (_unpaid > 0.001 && _partner == null) {
      final ok = await _confirmDialog(
        (_isSale || _isReturn) ? '客户未指定' : '供应商未指定',
        '本单还有欠款 ¥${Fmt.money(_unpaid)}。\n'
        '不指定${(_isSale || _isReturn) ? '客户' : '供应商'}的话，这笔欠款不会记到任何往来账上。\n\n'
        '要返回去选一个${(_isSale || _isReturn) ? '客户' : '供应商'}吗？',
        ok: '仍要继续保存',
      );
      if (!ok) return;
    }
    setState(() => _saving = true);
    try {
      final remarkParts = <String>[
        '结算方式：$_payType',
        if (_discountRate < 0.9999)
          '整单折扣 ${(_discountRate * 100).toStringAsFixed(1)}%',
        if (_remarkCtrl.text.trim().isNotEmpty) _remarkCtrl.text.trim(),
      ];
      // 修改订单：先作废旧单（自动回滚库存与欠款），再按当前内容生成新单
      if (widget.editBill != null) {
        await BillService.voidBill(widget.editBill!.id);
      }
      final bill = await BillService.createBill(
        shopId: _shopId!,
        type: widget.type,
        partnerId:
            (_partner == null || _partner!.id.isEmpty) ? null : _partner!.id,
        paidAmount: _paid,
        remark: remarkParts.join('　'),
        items: _items
            .map(
              (d) => BillItem(
                billId: '',
                productId: d.product.id,
                productName: d.product.name,
                spec: (d.color != null && d.color!.isNotEmpty)
                    ? d.color
                    : d.product.spec,
                unit: d.product.unit,
                qty: d.qty,
                price: (d.price * d.discount * 100).round() / 100,
                isGift: d.isGift,
              ),
            )
            .toList(),
      );
      await _applyTotals(bill);
      await _loadRecent();
      if (!mounted) return;
      await _showSavedDialog(bill);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _toast('保存失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 把整单折扣后的金额写回单据，并把欠款累加到往来单位的 balance
  Future<void> _applyTotals(Bill bill) async {
    try {
      if ((bill.totalAmount - _total).abs() > 0.005) {
        await LocalDb.I.update('bills', bill.id, {'total_amount': _total});
      }
      final pid = _partner?.id;
      if (pid != null && pid.isNotEmpty && _unpaid > 0.001) {
        final row = LocalDb.I.findById('partners', pid);
        final old = row?['balance'];
        final oldV =
            old is num ? old.toDouble() : double.tryParse('${old ?? 0}') ?? 0;
        // 退货单不影响客户账户欠款（退货金额单独统计）；只有销售/采购单才累加欠款
        final newV = _isReturn ? oldV : oldV + _unpaid;
        await LocalDb.I.update('partners', pid, {
          'balance': (newV * 100).round() / 100,
        });
      }
    } catch (e) {
      debugPrint('[bill] applyTotals fail: $e');
    }
  }

  /// 保存后的单据文本（可复制/发给客户）
  String _billText(Bill bill) {
    final b = StringBuffer();
    b.writeln(_isReturn ? '　　　退 货 单' : (_isSale ? '　　　销 售 单' : '　　　采 购 单'));
    b.writeln('────────────────');
    b.writeln('单号：${bill.billNo}');
    b.writeln('日期：${Fmt.dateTime(bill.createdAt)}');
    b.writeln(
        '${(_isSale || _isReturn) ? '客户' : '供应商'}：${_partner?.name ?? '散客/未指定'}');
    b.writeln('────────────────');
    var i = 0;
    for (final d in _items) {
      i += 1;
      final name = d.displayName;
      final unitPrice = (d.price * d.discount * 100).round() / 100;
      b.writeln('$i. $name');
      b.writeln(
          '   ${Fmt.qty(d.qty)}${d.product.unit} × ¥${Fmt.money(unitPrice)} = ¥${Fmt.money(d.amount)}');
    }
    b.writeln('────────────────');
    if (_discountOff > 0.005) {
      b.writeln('商品合计：¥${Fmt.money(_subTotal)}');
      b.writeln(
          '整单折扣：${(_discountRate * 100).toStringAsFixed(1)}%  -¥${Fmt.money(_discountOff)}');
    }
    b.writeln(
        '${_isReturn ? '应退' : (_isSale ? '应收' : '应付')}金额：¥${Fmt.money(_total)}');
    b.writeln(
        '已${_isReturn ? '退' : (_isSale ? '收' : '付')}：¥${Fmt.money(_paid)}（$_payType）');
    if (_isReturn) {
      if (_unpaid > 0.005) {
        b.writeln('尚未退金额：¥${Fmt.money(_unpaid)}');
      }
    } else if (_unpaid > 0.005) {
      b.writeln('本单欠款：¥${Fmt.money(_unpaid)}');
      if (_partner != null) {
        b.writeln('累计欠款：¥${Fmt.money(_partnerDebt + _unpaid)}');
      }
    }
    b.writeln('────────────────');
    b.write('合计 ${Fmt.qty(_qtyTotal)} 件');
    return b.toString();
  }

  Future<void> _showSavedDialog(Bill bill) async {
    final text = _billText(bill);
    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.check_circle, color: Colors.green, size: 20),
            const SizedBox(width: 6),
            Expanded(
              child: Text('已保存 ${bill.billNo}',
                  style: const TextStyle(fontSize: 15)),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F8FA),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.grey.shade300),
            ),
            child: SelectableText(
              text,
              contextMenuBuilder: noShareEditableMenu,
              style: const TextStyle(
                fontSize: 13,
                height: 1.45,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              _toast('单据已复制，可直接粘贴发给客户');
            },
            child: const Text('复制单据'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dlgCtx).pop(),
            child: const Text('完成'),
          ),
        ],
      ),
    );
  }

// ---------------- UI ----------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_pageTitle),
        actions: [
          IconButton(
            tooltip: '扫码加商品',
            icon: const Icon(Icons.qr_code_scanner),
            onPressed: _loading ? null : _scanAdd,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                _headBar(),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                    children: [
                      _partnerRow(),
                      const SizedBox(height: 6),
                      _itemsHeader(),
                      if (_items.isEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 28),
                          alignment: Alignment.center,
                          child: Column(
                            children: [
                              Icon(Icons.shopping_cart_outlined,
                                  size: 36, color: Colors.grey.shade400),
                              const SizedBox(height: 6),
                              Text(
                                '还没有商品，点下方「加商品」添加',
                                style: TextStyle(color: Colors.grey.shade600),
                              ),
                            ],
                          ),
                        )
                      else
                        ..._items
                            .where((d) => !d.isGift)
                            .toList()
                            .asMap()
                            .entries
                            .map(
                              (e) => _itemCard(e.value),
                            ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: _addProductButton()),
                          if (_isSale) ...[
                            const SizedBox(width: 8),
                            Expanded(child: _addComboButton()),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      _summaryCard(),
                    ],
                  ),
                ),
                _bottomBar(),
              ],
            ),
    );
  }

  /// 顶部单据信息条（单号 / 日期 / 品种件数）
  Widget _headBar() {
    final now = DateTime.now();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: const Color(0xFFF0F4FF),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.blue.shade700,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              _typeCode,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '自动编号',
            style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
          ),
          const Spacer(),
          Text(
            Fmt.date(now),
            style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
          ),
          const SizedBox(width: 10),
          Text(
            '${_kindCount} 种 ${Fmt.qty(_qtyTotal)} 件',
            style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
          ),
        ],
      ),
    );
  }

  Widget _partnerRow() {
    final debtTxt =
        _partnerDebt > 0 ? '　上期欠 ¥${Fmt.moneyShort(_partnerDebt)}' : '';
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      child: ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        leading: Icon(
            (_isSale || _isReturn) ? Icons.person : Icons.local_shipping,
            color: Colors.blue.shade700),
        title: Text(
          _partner?.name ??
              ((_isSale || _isReturn) ? '选择客户（可跳过）' : '选择供应商（可跳过）'),
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        subtitle: (_partner == null || debtTxt.isEmpty)
            ? null
            : Text(
                debtTxt.trim(),
                style: const TextStyle(fontSize: 11, color: Colors.red),
              ),
        trailing: const Icon(Icons.chevron_right, size: 18),
        onTap: _pickPartner,
      ),
    );
  }

  Widget _itemsHeader() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4, left: 4, top: 2),
      child: Row(
        children: [
          Text(
            '商品明细（${_kindCount}）',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const Spacer(),
          Text(
            '小计 ¥${Fmt.money(_subTotal)}',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 12,
              color: Colors.grey.shade700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _itemCard(_Draft d) {
    final unitPrice = (d.price * d.discount * 100).round() / 100;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 第 1 行：图片 / 名称规格 / 库存 / 金额 / 删除
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ProductThumb(
                  imageName: d.product.image,
                  name: d.product.name,
                  size: 38,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.isGift ? '${d.displayName}（赠品）' : d.displayName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: d.isGift ? const Color(0xFFEA580C) : null),
                      ),
                      if (d.isGift)
                        Text(
                          '赠送 ${Fmt.qty(d.qty)}${d.product.unit}（0 元）',
                          style: const TextStyle(
                              fontSize: 11, color: Color(0xFFEA580C)),
                        ),
                      // 赠品合并显示：主行下直接用橙字标出「共赠送 N 单位」
                      if (false && !d.isGift && d.giftQty > 0)
                        Text(
                          '赠送 ${Fmt.qty(d.giftQty)}${d.product.unit}',
                          style: const TextStyle(
                              fontSize: 11, color: Color(0xFFEA580C)),
                        ),
                      Text(
                        '库存 ${Fmt.qty(d.product.stock)}${d.product.unit}',
                        style: TextStyle(
                            fontSize: 11, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '¥${Fmt.money(d.amount)}',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    SizedBox(
                      height: 26,
                      width: 30,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        iconSize: 16,
                        tooltip: '删除',
                        icon: Icon(Icons.close, color: Colors.grey.shade500),
                        onPressed: () => setState(() {
                          _items.remove(d);
                          _items.removeWhere(
                              (x) => x.isGift && x.giftOf == d.key);
                        }),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 4),
            // 第 2 行：数量加减 / 单价 / 折扣
            Row(
              children: [
                _stepBtn(Icons.remove, () => _stepQty(d, -1)),
                InkWell(
                  onTap: () => _editQty(d),
                  child: Container(
                    width: 52,
                    height: 32,
                    alignment: Alignment.center,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade300),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      Fmt.qty(d.qty),
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                _stepBtn(Icons.add, () => _stepQty(d, 1)),
                const SizedBox(width: 4),
                Text(
                  d.product.unit,
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
                const SizedBox(width: 8),
                // 单价
                Expanded(
                  child: InkWell(
                    onTap: () => _editPrice(d),
                    child: Container(
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade50,
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('¥',
                              style: TextStyle(
                                  fontSize: 11, color: Colors.grey.shade600)),
                          Flexible(
                            child: Text(
                              Fmt.money(unitPrice),
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // 赠送（原「折扣」位置，点开自己填赠送数量）
                InkWell(
                  onTap: d.isGift ? null : () => _editGift(d),
                  child: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: d.isGift ? Colors.orange.shade50 : Colors.grey.shade50,
                      border: Border.all(
                        color: d.isGift
                            ? Colors.orange.shade300
                            : Colors.grey.shade300,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      d.isGift ? '赠${Fmt.qty(d.qty)}' : '赠送',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: d.isGift
                            ? Colors.orange.shade800
                            : Colors.grey.shade700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _stepBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.blue.shade50,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Icon(icon, size: 18, color: Colors.blue.shade700),
      ),
    );
  }

  Widget _summaryCard() {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          children: [
            _moneyRow('商品小计', '¥${Fmt.money(_subTotal)}'),
            const SizedBox(height: 8),
            // 整单折扣
            Row(
              children: [
                const Text('整单折扣', style: TextStyle(fontSize: 13)),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        SizedBox(
                          width: 62,
                          child: TextField(
                            controller: _discountCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9.]')),
                            ],
                            textAlign: TextAlign.end,
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w600),
                            decoration: const InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.zero,
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const Text('%', style: TextStyle(fontSize: 13)),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: _pickOrderDiscount,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.blue.shade50,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '选',
                              style: TextStyle(
                                  fontSize: 12, color: Colors.blue.shade700),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (_discountOff > 0.005)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    const Spacer(),
                    Text(
                      '优惠 -¥${Fmt.money(_discountOff)}',
                      style: TextStyle(
                          fontSize: 12, color: Colors.orange.shade800),
                    ),
                  ],
                ),
              ),
            const Divider(height: 14),
            _moneyRow(
              _isReturn ? '应退金额' : (_isSale ? '应收金额' : '应付金额'),
              '¥${Fmt.money(_total)}',
              bold: true,
            ),
            const SizedBox(height: 6),
            // 已收金额
            Row(
              children: [
                Text(_isReturn ? '已退金额' : (_isSale ? '已收金额' : '已付金额'),
                    style: const TextStyle(fontSize: 13)),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _paidCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                    ],
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: '0',
                      contentPadding: EdgeInsets.zero,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: () {
                    _paidCtrl.text = _total.toStringAsFixed(2);
                    setState(() {});
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '全额',
                      style:
                          TextStyle(fontSize: 12, color: Colors.green.shade700),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // 结算方式
            Row(
              children: [
                const Text('结算方式', style: TextStyle(fontSize: 13)),
                const Spacer(),
                InkWell(
                  onTap: _pickPayType,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade300),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _payType,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        const Icon(Icons.arrow_drop_down, size: 18),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 14),
            // 应收欠款（退货单不产生欠款，改显示退货金额）
            if (_isReturn)
              Row(
                children: [
                  const Text('退货金额', style: TextStyle(fontSize: 13)),
                  const Spacer(),
                  Text(
                    '¥${Fmt.money(_total)}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                ],
              )
            else
              Row(
                children: [
                  Text(_isSale ? '本单欠款' : '本单欠款',
                      style: const TextStyle(fontSize: 13)),
                  const Spacer(),
                  Text(
                    '¥${Fmt.money(_unpaid)}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: _unpaid > 0.005 ? Colors.red : Colors.grey,
                    ),
                  ),
                ],
              ),
            if (!_isReturn && _partner != null && _partnerDebt > 0) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  const Spacer(),
                  Text(
                    '加上本单，累计欠 ¥${Fmt.money(_partnerDebt + _unpaid)}',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              controller: _remarkCtrl,
              maxLines: 2,
              style: const TextStyle(fontSize: 13),
              decoration: const InputDecoration(
                labelText: '备注（可选）',
                isDense: true,
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _moneyRow(String label, String value, {bool bold = false}) {
    return Row(
      children: [
        Text(label, style: const TextStyle(fontSize: 13)),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            fontSize: bold ? 16 : 13,
            fontWeight: bold ? FontWeight.bold : FontWeight.w600,
            color: bold ? Colors.blue.shade800 : null,
          ),
        ),
      ],
    );
  }

  /// 搜索关键词（用于最近单据过滤）
  String _q = '';

  List<Bill> get _recentFiltered {
    final k = _q.trim().toLowerCase();
    if (k.isEmpty) return _recent;
    return _recent.where((b) {
      final no = b.billNo.toLowerCase();
      final pn = (b.partnerName ?? '').toLowerCase();
      final itemHit =
          b.items.any((i) => i.productName.toLowerCase().contains(k));
      return no.contains(k) || pn.contains(k) || itemHit;
    }).toList();
  }

  /// 按日期分组，保持原顺序
  List<MapEntry<String, List<Bill>>> _recentGrouped(List<Bill> list) {
    final map = <String, List<Bill>>{};
    for (final b in list) {
      final key = Fmt.date(b.createdAt);
      map.putIfAbsent(key, () => []).add(b);
    }
    return map.entries.toList();
  }

  /// 最近单据区：与「单据查询」列表页同一套样式
  Widget _recentCard() {
    // 销售退货单：即使没有历史单据也保留入口，方便进入退货单列表
    if (_recent.isEmpty && !_isReturn) return const SizedBox.shrink();
    final list = _recentFiltered;
    final groups = _recentGrouped(list);
    final sum = list.fold<double>(0, (s, b) => s + b.totalAmount);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F4F9),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 标题行
          InkWell(
            onTap: _openBillList,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
              child: Row(
                children: [
                  Icon(
                      (_isSale || _isReturn)
                          ? Icons.receipt_long
                          : Icons.inventory_2,
                      size: 16,
                      color: const Color(0xFFE11D2E)),
                  const SizedBox(width: 6),
                  Text(
                    _isReturn ? '最近退货单据' : (_isSale ? '最近销售单据' : '最近采购单据'),
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  Text(
                    '共' + list.length.toString() + '单',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right,
                      size: 18, color: Colors.grey.shade500),
                ],
              ),
            ),
          ),

          // 搜索框
          Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            height: 40,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                Icon(Icons.search, size: 18, color: Colors.grey.shade500),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    onChanged: (v) => setState(() => _q = v),
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: _isSale
                          ? '输入单据号、客户名、商品'
                          : (_isReturn ? '输入单据号、客户名、商品' : '输入单据号、供应商、商品'),
                      hintStyle:
                          TextStyle(fontSize: 13, color: Colors.grey.shade400),
                    ),
                  ),
                ),
                if (_q.isNotEmpty)
                  InkWell(
                    onTap: () => setState(() => _q = ''),
                    child: Icon(Icons.close,
                        size: 16, color: Colors.grey.shade500),
                  ),
              ],
            ),
          ),

          // 分组 + 卡片
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 18),
              child: Center(
                child: Text(
                  '没有匹配的单据',
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
                ),
              ),
            )
          else
            ...groups.expand((g) => [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
                    child: Row(
                      children: [
                        Container(
                          width: 3,
                          height: 11,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE11D2E),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          g.key,
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade700),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          g.value.length.toString() + '单',
                          style: TextStyle(
                              fontSize: 11, color: Colors.grey.shade500),
                        ),
                      ],
                    ),
                  ),
                  ...g.value.map(_recentBillCard),
                ]),

          // 底部小结
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 12),
            child: Row(
              children: [
                Text(
                  '共' + list.length.toString() + '单',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
                const Spacer(),
                Text(
                  '金额合计 ¥' + Fmt.money(sum),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 单张单据卡片（与列表页一致）
  Widget _recentBillCard(Bill b) {
    final voided = b.status == 'void';
    final qty = b.items.fold<double>(0, (s, i) => s + i.qty);
    final hasName = b.partnerName != null && b.partnerName!.isNotEmpty;
    final partner = hasName
        ? b.partnerName!
        : (_isReturn ? '散客/未指定客户' : (_isSale ? '散客/未指定客户' : '未指定供应商'));
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _openRecentDetail(b),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: b.isSale
                          ? const Color(0xFFE11D2E).withOpacity(0.10)
                          : const Color(0xFFEA580C).withOpacity(0.10),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      b.isSale ? '销' : '购',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: b.isSale
                            ? const Color(0xFFE11D2E)
                            : const Color(0xFFEA580C),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      partner,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _recentStatusChip(b),
                ],
              ),
              const SizedBox(height: 7),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(voided ? '金额' : '应收金额',
                      style:
                          TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                  const SizedBox(width: 6),
                  Text(
                    '¥' + Fmt.money(b.totalAmount),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: voided ? Colors.grey : const Color(0xFF111827),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    b.billNo,
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Icon(Icons.access_time,
                      size: 12, color: Colors.grey.shade500),
                  const SizedBox(width: 3),
                  Text(
                    Fmt.hm(b.createdAt),
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                  ),
                  if (!voided && b.unpaid > 0.001) ...[
                    const SizedBox(width: 10),
                    Text(
                      '欠款 ¥' + Fmt.money(b.unpaid),
                      style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFFDC2626),
                          fontWeight: FontWeight.w500),
                    ),
                  ] else if (!voided) ...[
                    const SizedBox(width: 10),
                    const Text('已结清',
                        style:
                            TextStyle(fontSize: 11, color: Color(0xFF16A34A))),
                  ],
                ],
              ),
              const SizedBox(height: 7),
              Divider(height: 1, color: Colors.grey.shade200),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(
                    '金额合计 ¥' + Fmt.money(b.totalAmount),
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '数量合计 ' + Fmt.qty(qty),
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                  ),
                  const Spacer(),
                  if (b.items.any((i) => !i.isGift))
                    Text(
                      b.items.where((i) => !i.isGift).length.toString() + '种商品',
                      style:
                          TextStyle(fontSize: 11, color: Colors.grey.shade500),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _recentStatusChip(Bill b) {
    if (b.status == 'void') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.grey.shade200,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text('已作废',
            style: TextStyle(fontSize: 10, color: Colors.grey.shade700)),
      );
    }
    final unpaid = b.unpaid > 0.001;
    final color = unpaid ? const Color(0xFFDC2626) : const Color(0xFF16A34A);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Text(
        unpaid ? '未结清' : '已过账',
        style:
            TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w500),
      ),
    );
  }

  Future<void> _openRecentDetail(Bill b) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => BillDetailPage(bill: b)),
    );
    if (changed == true) await _loadRecent();
  }

  Future<void> _openBillList() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => BillListPage(type: widget.type)),
    );
    await _loadRecent();
  }

  /// 正文里的「加商品」大按钮（原右下角按钮移到这里）
  Widget _addProductButton() {
    return SizedBox(
      width: double.infinity,
      height: 46,
      child: OutlinedButton.icon(
        onPressed: (_loading || _saving) ? null : _pickProduct,
        icon: const Icon(Icons.add_circle_outline, size: 20),
        label: const Text('加商品',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFFE11D2E),
          side: const BorderSide(color: Color(0xFFE11D2E), width: 1.2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
    );
  }

  Widget _addComboButton() {
    return SizedBox(
      height: 46,
      child: OutlinedButton.icon(
        onPressed: (_loading || _saving) ? null : _pickCombo,
        icon: const Icon(Icons.card_giftcard, size: 19),
        label: const Text('加套餐',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFFF59E0B),
          side: const BorderSide(color: Color(0xFFF59E0B), width: 1.2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
    );
  }

  Widget _bottomBar() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border(top: BorderSide(color: Colors.grey.shade300)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '合计 ¥${Fmt.money(_total)}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '${_kindCount} 种　${Fmt.qty(_qtyTotal)} 件'
                    '${_unpaid > 0.005 ? '　欠 ¥${Fmt.moneyShort(_unpaid)}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color:
                          _unpaid > 0.005 ? Colors.red : Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 116,
              height: 44,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: _saving
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(_isReturn ? '确认退货' : (_isSale ? '确认出库' : '确认入库'),
                        style: const TextStyle(fontSize: 14)),
              ),
            ),
          ],
        ),
      ),
    );
  }
} // ---------------- 客户/供应商选择面板（支持打字搜索） ----------------

class _PartnerPickerSheet extends StatefulWidget {
  final List<Partner> partners;
  final double Function(Partner) debtOf;
  final bool isSale;
  final bool isReturn;
  final Future<Partner?> Function() onAdd;

  const _PartnerPickerSheet({
    required this.partners,
    required this.debtOf,
    required this.isSale,
    this.isReturn = false,
    required this.onAdd,
  });

  @override
  State<_PartnerPickerSheet> createState() => _PartnerPickerSheetState();
}

class _PartnerPickerSheetState extends State<_PartnerPickerSheet> {
  final _searchCtrl = TextEditingController();
  String _kw = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<Partner> get _filtered {
    final kw = _kw.trim().toLowerCase();
    if (kw.isEmpty) return widget.partners;
    return widget.partners.where((e) {
      final name = e.name.toLowerCase();
      final phone = (e.phone ?? '').toLowerCase();
      return name.contains(kw) || phone.contains(kw);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 标题栏
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 4),
              child: Row(
                children: [
                  Text(
                    (widget.isSale || widget.isReturn) ? '选择客户' : '选择供应商',
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 15),
                  ),
                  const Spacer(),
                  Text(
                    '共 ${widget.partners.length} 个',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            // 搜索框
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: TextField(
                controller: _searchCtrl,
                autofocus: false,
                textInputAction: TextInputAction.search,
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: widget.isSale ? '输入客户名称或电话搜索' : '输入供应商名称或电话搜索',
                  hintStyle:
                      TextStyle(fontSize: 13, color: Colors.grey.shade500),
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _kw.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _kw = '');
                          },
                        ),
                  filled: true,
                  fillColor: Colors.grey.shade100,
                  contentPadding:
                      const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                ),
                onChanged: (v) => setState(() => _kw = v),
              ),
            ),
            const Divider(height: 1),
            // 列表
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.55,
                ),
                child: list.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 26),
                        child: Column(
                          children: [
                            Icon(Icons.search_off,
                                size: 32, color: Colors.grey.shade400),
                            const SizedBox(height: 6),
                            Text(
                              _kw.trim().isEmpty
                                  ? '暂无记录'
                                  : '没有找到「${_kw.trim()}」',
                              style: TextStyle(
                                  fontSize: 13, color: Colors.grey.shade600),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        itemCount: list.length,
                        itemBuilder: (_, i) {
                          final e = list[i];
                          final debt = widget.debtOf(e);
                          return ListTile(
                            dense: true,
                            leading: CircleAvatar(
                              radius: 16,
                              backgroundColor: widget.isSale
                                  ? Colors.blue.shade50
                                  : Colors.orange.shade50,
                              child: Text(
                                e.name.isEmpty ? '?' : e.name.substring(0, 1),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: widget.isSale
                                      ? Colors.blue.shade700
                                      : Colors.orange.shade800,
                                ),
                              ),
                            ),
                            title: Text(
                              e.name,
                              style: const TextStyle(
                                  fontSize: 14, fontWeight: FontWeight.w600),
                            ),
                            subtitle: (e.phone == null || e.phone!.isEmpty)
                                ? null
                                : Text(e.phone!,
                                    style: const TextStyle(fontSize: 11)),
                            trailing: debt > 0
                                ? Text(
                                    '欠 ¥${Fmt.moneyShort(debt)}',
                                    style: const TextStyle(
                                        fontSize: 12,
                                        color: Colors.red,
                                        fontWeight: FontWeight.w600),
                                  )
                                : null,
                            onTap: () => Navigator.pop(context, e),
                          );
                        },
                      ),
              ),
            ),
            const Divider(height: 1),
            // 底部操作
            ListTile(
              dense: true,
              leading: const Icon(Icons.person_off_outlined, size: 20),
              title: const Text('不指定（散客）', style: TextStyle(fontSize: 14)),
              onTap: () => Navigator.pop(context),
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.add, color: Colors.blue, size: 20),
              title: Text(
                (widget.isSale || widget.isReturn) ? '新增客户' : '新增供应商',
                style: const TextStyle(color: Colors.blue, fontSize: 14),
              ),
              onTap: () async {
                final np = await widget.onAdd();
                if (np != null && context.mounted) {
                  Navigator.pop(context, np);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- 套餐选择面板 ----------------
class _ComboPickerSheet extends StatefulWidget {
  final List<Combo> combos;
  const _ComboPickerSheet({required this.combos});

  @override
  State<_ComboPickerSheet> createState() => _ComboPickerSheetState();
}

class _ComboPickerSheetState extends State<_ComboPickerSheet> {
  final _searchCtrl = TextEditingController();
  String _kw = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<Combo> get _filtered {
    final kw = _kw.trim().toLowerCase();
    if (kw.isEmpty) return widget.combos;
    return widget.combos.where((e) {
      return e.name.toLowerCase().contains(kw) ||
          (e.remark ?? '').toLowerCase().contains(kw) ||
          e.items.any((it) => it.name.toLowerCase().contains(kw));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.62,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 8, 4),
                child: Row(
                  children: [
                    const Text('选择套餐',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 15)),
                    const Spacer(),
                    Text('共 ${widget.combos.length} 个',
                        style: TextStyle(
                            fontSize: 11, color: Colors.grey.shade600)),
                    IconButton(
                      icon: const Icon(Icons.close, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: TextField(
                  controller: _searchCtrl,
                  autofocus: false,
                  textInputAction: TextInputAction.search,
                  style: const TextStyle(fontSize: 14),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '输入套餐名称或商品搜索',
                    hintStyle:
                        TextStyle(fontSize: 13, color: Colors.grey.shade500),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _kw.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _kw = '');
                            },
                          ),
                    filled: true,
                    fillColor: Colors.grey.shade100,
                    contentPadding: const EdgeInsets.symmetric(
                        vertical: 10, horizontal: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onChanged: (v) => setState(() => _kw = v),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: list.isEmpty
                    ? Center(
                        child: Text('没有匹配的套餐',
                            style: TextStyle(
                                fontSize: 13, color: Colors.grey.shade500)),
                      )
                    : ListView.separated(
                        padding: EdgeInsets.zero,
                        itemCount: list.length,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1, indent: 14, endIndent: 14),
                        itemBuilder: (_, i) => _tile(list[i]),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tile(Combo c) {
    final parts = c.items
        .map((it) => '${it.name}×${Fmt.qty(it.qty)}')
        .take(3)
        .join('、');
    final more = c.items.length > 3 ? ' 等${c.items.length}种' : '';
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: const Color(0xFFFFF1F2),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Icon(Icons.card_giftcard,
            size: 20, color: Color(0xFFE11D2E)),
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              c.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: const Color(0xFFE11D2E),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              '${c.discountPct}%',
              style: const TextStyle(
                  fontSize: 10,
                  color: Colors.white,
                  fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 2),
          Text(
            '$parts$more',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Text(
                '¥${Fmt.money(c.price)}',
                style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFFE11D2E),
                    fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 6),
              Text(
                '共 ${Fmt.qty(c.totalQty)} 件',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              ),
              if (c.save > 0.005) ...[
                const SizedBox(width: 6),
                Text(
                  '省 ¥${Fmt.money(c.save)}',
                  style: TextStyle(
                      fontSize: 11, color: Colors.orange.shade700),
                ),
              ],
            ],
          ),
        ],
      ),
      onTap: () => Navigator.pop(context, c),
    );
  }
}
