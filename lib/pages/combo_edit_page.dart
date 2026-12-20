import 'package:flutter/material.dart';
import '../models/combo.dart';
import '../models/product.dart';
import '../services/combo_service.dart';
import '../services/shop_service.dart';
import '../utils/format.dart';
import '../widgets/picker_sheet.dart';

/// 新建 / 编辑套餐。
/// 套餐价 = 明细单品售价合计 × 折扣率，实时显示。
class ComboEditPage extends StatefulWidget {
  const ComboEditPage({super.key, this.shopId, this.combo});
  final String? shopId;
  final Combo? combo;

  @override
  State<ComboEditPage> createState() => _ComboEditPageState();
}

class _ComboEditPageState extends State<ComboEditPage> {
  final _nameCtrl = TextEditingController();
  final _remarkCtrl = TextEditingController();
  double _discount = 1.0; // 0.01 ~ 1
  final List<ComboItem> _items = [];
  String _shopId = 'local-shop-0001';
  bool _saving = false;

  bool get _isEdit => widget.combo != null;

  @override
  void initState() {
    super.initState();
    final c = widget.combo;
    if (widget.shopId != null && widget.shopId!.isNotEmpty) {
      _shopId = widget.shopId!;
    }
    if (c != null) {
      _shopId = c.shopId;
      _nameCtrl.text = c.name;
      _remarkCtrl.text = c.remark ?? '';
      _discount = c.discount <= 0 ? 1 : c.discount;
      _items.addAll(c.items);
    }
    _loadShop();
  }

  Future<void> _loadShop() async {
    try {
      final id = await ShopService.requireShopId();
      if (mounted) setState(() => _shopId = id);
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _remarkCtrl.dispose();
    super.dispose();
  }

  double get _listTotal =>
      _items.fold<double>(0, (s, it) => s + it.price * it.qty);
  double get _comboPrice => (_listTotal * _discount * 100).round() / 100;
  double get _saveMoney =>
      ((_listTotal - _comboPrice) * 100).round() / 100;

  Future<void> _addProducts() async {
    final picked = await showModalBottomSheet<List<Product>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ProductPickerSheet(shopId: _shopId),
    );
    if (picked == null || picked.isEmpty) return;
    setState(() {
      for (final p in picked) {
        final exists = _items.any((it) =>
            it.productId == p.id && (it.spec ?? '') == (p.colors.isNotEmpty ? p.colors.first : ''));
        if (exists) {
          // 已在套餐里，数量 +1
          final i = _items.indexWhere((it) => it.productId == p.id);
          if (i >= 0) {
            _items[i] = ComboItem(
              productId: _items[i].productId,
              name: _items[i].name,
              spec: _items[i].spec,
              unit: _items[i].unit,
              price: _items[i].price,
              qty: _items[i].qty + 1,
            );
          }
        } else {
          _items.add(ComboItem(
            productId: p.id,
            name: p.name,
            spec: null,
            unit: p.unit,
            price: p.salePrice,
            qty: 1,
          ));
        }
      }
    });
  }

  void _setQty(int index, double qty) {
    if (qty < 0.01) return;
    setState(() {
      final it = _items[index];
      _items[index] = ComboItem(
        productId: it.productId,
        name: it.name,
        spec: it.spec,
        unit: it.unit,
        price: it.price,
        qty: qty,
      );
    });
  }

  void _removeItem(int index) {
    setState(() => _items.removeAt(index));
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      _toast('请填写套餐名称');
      return;
    }
    if (_items.isEmpty) {
      _toast('请至少添加一件商品');
      return;
    }
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (_isEdit) {
        await ComboService.update(
          widget.combo!.id,
          name: name,
          remark: _remarkCtrl.text,
          discount: _discount,
          items: _items,
        );
      } else {
        await ComboService.create(
          _shopId,
          name: name,
          remark: _remarkCtrl.text,
          discount: _discount,
          items: _items,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      _toast('保存失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F4F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Text(_isEdit ? '编辑套餐' : '新建套餐',
            style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0F172A))),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? '保存中…' : '保存',
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFE11D2E))),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
        children: [
          _card(
            title: '基本信息',
            child: Column(
              children: [
                _field('套餐名称', _nameCtrl, hint: '如：护肤三件套'),
                const SizedBox(height: 10),
                _field('备注', _remarkCtrl, hint: '选填，如：限时特惠', maxLines: 2),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _card(
            title: '套餐商品',
            trailing: TextButton.icon(
              onPressed: _addProducts,
              icon: const Icon(Icons.add, size: 16, color: Color(0xFFE11D2E)),
              label: const Text('添加商品',
                  style: TextStyle(fontSize: 13, color: Color(0xFFE11D2E))),
            ),
            child: _items.isEmpty
                ? Container(
                    padding: const EdgeInsets.symmetric(vertical: 26),
                    alignment: Alignment.center,
                    child: const Text('还没有商品，点右上角「添加商品」',
                        style: TextStyle(
                            fontSize: 13, color: Color(0xFF94A3B8))),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < _items.length; i++)
                        _itemRow(i),
                    ],
                  ),
          ),
          const SizedBox(height: 10),
          _card(
            title: '折扣设置',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Slider(
                        value: _discount.clamp(0.01, 1.0),
                        min: 0.3,
                        max: 1.0,
                        divisions: 70, // 每档 1%
                        activeColor: const Color(0xFFE11D2E),
                        inactiveColor: const Color(0xFFE2E8F0),
                        onChanged: (v) => setState(
                            () => _discount = (v * 100).round() / 100),
                      ),
                    ),
                    Container(
                      width: 58,
                      alignment: Alignment.center,
                      child: Text('${(_discount * 100).round()}%',
                          style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFE11D2E))),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _sumLine('单品合计', Fmt.money(_listTotal),
                        color: const Color(0xFF64748B)),
                    _sumLine('套餐价', '¥${Fmt.money(_comboPrice)}',
                        color: const Color(0xFFE11D2E), bold: true),
                    _sumLine(
                        '省',
                        '¥${Fmt.money(_saveMoney)}',
                        color: const Color(0xFF059669)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        padding: EdgeInsets.fromLTRB(
            12, 10, 12, 10 + MediaQuery.of(context).padding.bottom),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('套餐价 ¥${Fmt.money(_comboPrice)}',
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFE11D2E))),
                  Text('共 ${_items.length} 种 · ${Fmt.qty(_items.fold<double>(0, (s, it) => s + it.qty))} 件',
                      style: const TextStyle(
                          fontSize: 11.5, color: Color(0xFF94A3B8))),
                ],
              ),
            ),
            SizedBox(
              height: 44,
              child: ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFE11D2E),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(horizontal: 34),
                ),
                child: Text(_isEdit ? '保存修改' : '创建套餐',
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(
      {required String title, Widget? child, Widget? trailing}) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A))),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 8),
          child ?? const SizedBox.shrink(),
        ],
      ),
    );
  }

  Widget _field(String label, TextEditingController ctrl,
      {String? hint, int maxLines = 1}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(label,
                style: const TextStyle(
                    fontSize: 13, color: Color(0xFF475569))),
          ),
        ),
        Expanded(
          child: TextField(
            controller: ctrl,
            maxLines: maxLines,
            style: const TextStyle(fontSize: 13.5),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(
                  fontSize: 13, color: Color(0xFFB6C0CC)),
              isDense: true,
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _itemRow(int index) {
    final it = _items[index];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(it.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF0F172A))),
                const SizedBox(height: 3),
                Text(
                    '¥${Fmt.money(it.price)} / ${it.unit}'
                    '${it.spec != null && it.spec!.isNotEmpty ? ' · ${it.spec}' : ''}',
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFF94A3B8))),
              ],
            ),
          ),
          _stepBtn(Icons.remove, () => _setQty(index, it.qty - 1)),
          Container(
            width: 42,
            alignment: Alignment.center,
            child: Text(Fmt.qty(it.qty),
                style: const TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w600)),
          ),
          _stepBtn(Icons.add, () => _setQty(index, it.qty + 1)),
          const SizedBox(width: 2),
          IconButton(
            onPressed: () => _removeItem(index),
            icon: const Icon(Icons.close, size: 17),
            color: const Color(0xFF94A3B8),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            padding: EdgeInsets.zero,
          ),
        ],
      ),
    );
  }

  Widget _stepBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Icon(icon, size: 15, color: const Color(0xFF475569)),
      ),
    );
  }

  Widget _sumLine(String label, String value,
      {Color color = const Color(0xFF0F172A), bool bold = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
        const SizedBox(height: 2),
        Text(value,
            style: TextStyle(
                fontSize: bold ? 16 : 13.5,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
                color: color)),
      ],
    );
  }
}
