import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/bill.dart';
import '../models/partner.dart';
import '../models/product.dart';
import '../services/bill_service.dart';
import '../services/partner_service.dart';
import '../services/product_service.dart';
import '../services/shop_service.dart';
import '../utils/format.dart';

/// 一行草稿明细
class _Draft {
  _Draft(this.product);
  final Product product;
  double qty = 1;
  double price = 0;
  double get amount => qty * price;
}

/// 开单页：销售出库 / 采购入库
class BillCreatePage extends StatefulWidget {
  const BillCreatePage({super.key, this.type = 'sale'});

  /// 'sale' 销售 | 'purchase' 采购
  final String type;

  @override
  State<BillCreatePage> createState() => _BillCreatePageState();
}

class _BillCreatePageState extends State<BillCreatePage> {
  final _paidCtrl = TextEditingController(text: '0');
  final _remarkCtrl = TextEditingController();

  String? _shopId;
  List<_Draft> _items = [];
  List<Partner> _partners = [];
  Partner? _partner;
  bool _loading = true;
  bool _saving = false;

  bool get _isSale => widget.type == 'sale';
  String get _title => _isSale ? '销售出库' : '采购入库';

  double get _total =>
      _items.fold<double>(0, (s, d) => s + d.amount);

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _paidCtrl.dispose();
    _remarkCtrl.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    try {
      _shopId = await ShopService.requireShopId();
      _partners = await PartnerService.list(
        _shopId!,
        type: _isSale ? 'customer' : 'supplier',
      );
    } catch (e) {
      _toast('初始化失败：$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ---------------- 选商品 ----------------

  Future<void> _pickProduct() async {
    if (_shopId == null) return;
    final p = await showModalBottomSheet<Product>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ProductPickerSheet(shopId: _shopId!),
    );
    if (p == null) return;
    final exist = _items.where((d) => d.product.id == p.id).toList();
    setState(() {
      if (exist.isNotEmpty) {
        exist.first.qty += 1;
      } else {
        final d = _Draft(p);
        d.price = _isSale ? p.salePrice : p.purchasePrice;
        _items.add(d);
      }
    });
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
      final exist = _items.where((d) => d.product.id == p.id).toList();
      setState(() {
        if (exist.isNotEmpty) {
          exist.first.qty += 1;
        } else {
          final d = _Draft(p);
          d.price = _isSale ? p.salePrice : p.purchasePrice;
          _items.add(d);
        }
      });
    } catch (e) {
      _toast('查询失败：$e');
    }
  }

  Future<String?> _askBarcode() async {
    final ctrl = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('输入条码'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(hintText: '扫码或手动输入'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, ctrl.text),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return r;
  }

  // ---------------- 选客户 ----------------

  Future<void> _pickPartner() async {
    if (_partners.isEmpty) {
      final added = await _addPartner();
      if (added == null) return;
      setState(() => _partner = added);
      return;
    }
    final p = await showModalBottomSheet<Partner>(
      context: context,
      builder: (_) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.person_off_outlined),
              title: const Text('不指定'),
              onTap: () => Navigator.pop(context),
            ),
            ..._partners.map(
              (e) => ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(e.name),
                subtitle: e.phone != null ? Text(e.phone!) : null,
                onTap: () => Navigator.pop(context, e),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.add, color: Colors.blue),
              title: const Text('新增往来单位', style: TextStyle(color: Colors.blue)),
              onTap: () async {
                final np = await _addPartner();
                if (np != null && mounted) Navigator.pop(context, np);
              },
            ),
          ],
        ),
      ),
    );
    if (p == null) {
      // 用户点了“不指定”
      setState(() => _partner = null);
      return;
    }
    if (!_partners.any((e) => e.id == p.id)) _partners.add(p);
    setState(() => _partner = p);
  }

  Future<Partner?> _addPartner() async {
    final ctrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(_isSale ? '新增客户' : '新增供应商'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: '名称'),
            ),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: '电话（可选）'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, ctrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) {
      ctrl.dispose();
      phoneCtrl.dispose();
      return null;
    }
    try {
      final p = await PartnerService.create(
        _shopId!,
        Partner(
          id: '',
          shopId: _shopId!,
          type: _isSale ? 'customer' : 'supplier',
          name: name,
          phone: phoneCtrl.text.trim().isEmpty ? null : phoneCtrl.text.trim(),
        ),
      );
      _partners.add(p);
      return p;
    } catch (e) {
      _toast('新增失败：$e');
      return null;
    } finally {
      ctrl.dispose();
      phoneCtrl.dispose();
    }
  }

  // ---------------- 明细编辑 ----------------

  Future<void> _editQty(_Draft d) async {
    final r = await _askNumber('数量', d.qty, decimal: true);
    if (r == null || r <= 0) return;
    setState(() => d.qty = r);
  }

  Future<void> _editPrice(_Draft d) async {
    final r = await _askNumber('单价', d.price, decimal: true);
    if (r == null || r < 0) return;
    setState(() => d.price = r);
  }

  Future<double?> _askNumber(String label, double init,
      {bool decimal = true}) async {
    final ctrl = TextEditingController(
      text: init == init.roundToDouble()
          ? init.toInt().toString()
          : init.toString(),
    );
    final r = await showDialog<double>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(label),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType:
              TextInputType.numberWithOptions(decimal: decimal),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
          ],
          onSubmitted: (v) => Navigator.pop(context, double.tryParse(v)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(context, double.tryParse(ctrl.text)),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return r;
  }

  // ---------------- 保存 ----------------

  Future<void> _save() async {
    if (_items.isEmpty) {
      _toast('请先添加商品');
      return;
    }
    if (_isSale) {
      for (final d in _items) {
        if (d.qty > d.product.stock) {
          _toast('${d.product.name} 库存不足（现有 ${Fmt.qty(d.product.stock)}）');
          return;
        }
      }
    }
    final paid = double.tryParse(_paidCtrl.text.trim()) ?? 0;
    if (paid > _total) {
      _toast('已收/已付金额不能大于合计');
      return;
    }
    setState(() => _saving = true);
    try {
      final bill = await BillService.createBill(
        shopId: _shopId!,
        type: widget.type,
        partnerId: _partner?.id.isEmpty == true ? null : _partner?.id,
        paidAmount: paid,
        remark: _remarkCtrl.text.trim().isEmpty
            ? null
            : _remarkCtrl.text.trim(),
        items: _items
            .map(
              (d) => BillItem(
                billId: '',
                productId: d.product.id,
                productName: d.product.name,
                spec: d.product.spec,
                unit: d.product.unit,
                qty: d.qty,
                price: d.price,
              ),
            )
            .toList(),
      );
      _toast('已保存：${bill.billNo}');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _toast('保存失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ---------------- UI ----------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_title),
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
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    children: [
                      _partnerRow(),
                      const SizedBox(height: 8),
                      _itemsHeader(),
                      if (_items.isEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          alignment: Alignment.center,
                          child: Text(
                            '还没有商品，点右下角添加',
                            style: TextStyle(color: Colors.grey.shade600),
                          ),
                        )
                      else
                        ..._items.asMap().entries.map(
                              (e) => _itemCard(e.key, e.value),
                            ),
                      const SizedBox(height: 12),
                      _summaryCard(),
                    ],
                  ),
                ),
                _bottomBar(),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _loading ? null : _pickProduct,
        icon: const Icon(Icons.add),
        label: const Text('添加商品'),
      ),
    );
  }

  Widget _partnerRow() {
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: ListTile(
        dense: true,
        leading: Icon(_isSale ? Icons.person : Icons.local_shipping),
        title: Text(_partner?.name ?? (_isSale ? '选择客户（可跳过）' : '选择供应商（可跳过）')),
        trailing: const Icon(Icons.chevron_right, size: 18),
        onTap: _pickPartner,
      ),
    );
  }

  Widget _itemsHeader() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4, left: 4),
      child: Row(
        children: [
          Text(
            '商品明细（${_items.length}）',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const Spacer(),
          Text(
            '合计 ¥${Fmt.money(_total)}',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: Colors.blue,
            ),
          ),
        ],
      ),
    );
  }

  Widget _itemCard(int index, _Draft d) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    d.product.spec != null && d.product.spec!.isNotEmpty
                        ? '${d.product.name}（${d.product.spec}）'
                        : d.product.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: () => setState(() => _items.removeAt(index)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                _kvButton(
                  '数量',
                  '${Fmt.qty(d.qty)}${d.product.unit}',
                  () => _editQty(d),
                ),
                const SizedBox(width: 8),
                _kvButton(
                  '单价',
                  '¥${Fmt.money(d.price)}',
                  () => _editPrice(d),
                ),
                const Spacer(),
                Text(
                  '¥${Fmt.money(d.amount)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '当前库存 ${Fmt.qty(d.product.stock)}${d.product.unit}',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kvButton(String label, String value, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$label ', style: const TextStyle(fontSize: 12)),
            Text(
              value,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Icon(Icons.edit, size: 12, color: Colors.grey),
          ],
        ),
      ),
    );
  }

  Widget _summaryCard() {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Text(_isSale ? '已收金额' : '已付金额',
                    style: const TextStyle(fontSize: 13)),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _paidCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                    ],
                    textAlign: TextAlign.end,
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: '0',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const Divider(height: 12),
            Row(
              children: [
                Text(_isSale ? '应收欠款' : '应付欠款',
                    style: const TextStyle(fontSize: 13)),
                const Spacer(),
                Text(
                  '¥${Fmt.money(_unpaid)}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: _unpaid > 0 ? Colors.red : Colors.grey,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _remarkCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: '备注（可选）',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  double get _unpaid {
    final paid = double.tryParse(_paidCtrl.text.trim()) ?? 0;
    final v = _total - paid;
    return v < 0 ? 0 : v;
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
                    '${_items.length} 种商品',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 130,
              height: 44,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(_isSale ? '确认出库' : '确认入库'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 商品选择底部弹层
class _ProductPickerSheet extends StatefulWidget {
  const _ProductPickerSheet({required this.shopId});

  final String shopId;

  @override
  State<_ProductPickerSheet> createState() => _ProductPickerSheetState();
}

class _ProductPickerSheetState extends State<_ProductPickerSheet> {
  final _ctrl = TextEditingController();
  List<Product> _list = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _list = await ProductService.list(
        widget.shopId,
        keyword: _ctrl.text.trim().isEmpty ? null : _ctrl.text.trim(),
      );
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.of(context).size.height * 0.8;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SizedBox(
        height: maxH,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
              child: TextField(
                controller: _ctrl,
                autofocus: false,
                decoration: InputDecoration(
                  hintText: '搜索商品名称 / 条码',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onChanged: (_) => _load(),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _list.isEmpty
                      ? const Center(child: Text('没有商品，请先去商品档案新增'))
                      : ListView.separated(
                          itemCount: _list.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final p = _list[i];
                            return ListTile(
                              title: Text(p.name),
                              subtitle: Text(
                                '库存 ${Fmt.qty(p.stock)}${p.unit}'
                                '　销价 ¥${Fmt.money(p.salePrice)}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: const Icon(Icons.add_circle_outline),
                              onTap: () => Navigator.pop(context, p),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
