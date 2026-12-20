import 'package:flutter/material.dart';
import '../models/product.dart';
import '../services/shop_service.dart';
import '../services/product_service.dart';

class ProductEditPage extends StatefulWidget {
  final Product? product;
  const ProductEditPage({super.key, this.product});

  @override
  State<ProductEditPage> createState() => _ProductEditPageState();
}

class _ProductEditPageState extends State<ProductEditPage> {
  late final TextEditingController _name;
  late final TextEditingController _code;
  late final TextEditingController _barcode;
  late final TextEditingController _spec;
  late final TextEditingController _unit;
  late final TextEditingController _buy;
  late final TextEditingController _sale;
  late final TextEditingController _warn;

  bool _busy = false;

  bool get isEdit => widget.product != null;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _name = TextEditingController(text: p?.name ?? '');
    _code = TextEditingController(text: p?.code ?? '');
    _barcode = TextEditingController(text: p?.barcode ?? '');
    _spec = TextEditingController(text: p?.spec ?? '');
    _unit = TextEditingController(text: p?.unit ?? '个');
    _buy = TextEditingController(text: p == null ? '' : p.purchasePrice.toString());
    _sale = TextEditingController(text: p == null ? '' : p.salePrice.toString());
    _warn = TextEditingController(text: p == null ? '' : p.stockWarn.toString());
  }

  @override
  void dispose() {
    for (final c in [_name, _code, _barcode, _spec, _unit, _buy, _sale, _warn]) {
      c.dispose();
    }
    super.dispose();
  }

  double _d(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return _toast('请填商品名称');
    setState(() => _busy = true);
    try {
      final data = <String, dynamic>{
        'name': _name.text.trim(),
        'code': _code.text.trim().isEmpty ? null : _code.text.trim(),
        'barcode': _barcode.text.trim().isEmpty ? null : _barcode.text.trim(),
        'spec': _spec.text.trim().isEmpty ? null : _spec.text.trim(),
        'unit': _unit.text.trim().isEmpty ? '个' : _unit.text.trim(),
        'purchase_price': _d(_buy),
        'sale_price': _d(_sale),
        'stock_warn': _d(_warn),
      };
      if (isEdit) {
        data['updated_at'] = DateTime.now().toIso8601String();
        await ProductService.update(widget.product!.id, data);
      } else {
        final shopId = await ShopService.requireShopId();
        await ProductService.create(shopId, data);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      _toast('保存失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('删除商品'),
        content: const Text('确定删除该商品吗？已产生的单据不会受影响。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('删除')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await ProductService.remove(widget.product!.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      _toast('删除失败：$e');
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? '编辑商品' : '新增商品'),
        actions: [
          if (isEdit)
            IconButton(onPressed: _busy ? null : _delete, icon: const Icon(Icons.delete_outline)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(controller: _name, decoration: const InputDecoration(labelText: '商品名称 *')),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: TextField(controller: _code, decoration: const InputDecoration(labelText: '编号/货号'))),
            const SizedBox(width: 12),
            Expanded(child: TextField(controller: _barcode, decoration: const InputDecoration(labelText: '条码'))),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: TextField(controller: _spec, decoration: const InputDecoration(labelText: '规格'))),
            const SizedBox(width: 12),
            Expanded(child: TextField(controller: _unit, decoration: const InputDecoration(labelText: '单位'))),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _buy,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '进价'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _sale,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '售价'),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _warn,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '库存预警下限（0 表示不预警）'),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: _busy ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('保存'),
          ),
          if (isEdit) ...[
            const SizedBox(height: 8),
            Text(
              '当前库存：${widget.product!.stock}  ${widget.product!.unit}（由单据自动变动）',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ],
      ),
    );
  }
}
