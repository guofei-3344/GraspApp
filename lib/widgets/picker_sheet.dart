import 'package:flutter/material.dart';
import '../models/product.dart';
import '../services/product_service.dart';
import '../services/bill_service.dart';
import '../utils/format.dart';
import '../utils/exp_util.dart';
import '../widgets/product_thumb.dart';
import '../pages/scan_page.dart';

/// 商品选择弹层：支持搜索、多选、带图片缩略图。
/// 返回值：选中的商品列表（可多选），或 null 表示取消。
class ProductPickerSheet extends StatefulWidget {
  const ProductPickerSheet({super.key, required this.shopId, this.partnerId, this.allowedIds, this.remainOf, this.onlySellable = false});
  final String shopId;
  /// 当前所选客户 id：不为空时，把该客户买过的商品排在最前并标注买过次数
  final String? partnerId;
  /// 白名单：不为 null 时只显示这些商品 id（退货用）
  final Set<String>? allowedIds;
  /// 每个商品的可退余量
  final Map<String, double>? remainOf;
  /// true 时副标题显示「可退 X」而非库存
  final bool onlySellable;

  @override
  State<ProductPickerSheet> createState() => _ProductPickerSheetState();
}

class _ProductPickerSheetState extends State<ProductPickerSheet> {
  final _ctrl = TextEditingController();
  List<Product> _list = [];
  final Set<String> _selected = {};
  bool _loading = true;
  /// product_id -> {qty, times, last}：该客户历史购买记录
  Map<String, Map<String, dynamic>> _hist = {};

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
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      _list = await ProductService.list(
        widget.shopId,
        keyword: _ctrl.text.trim().isEmpty ? null : _ctrl.text.trim(),
      );
    } catch (_) {}
    final allow = widget.allowedIds;
    if (allow != null) {
      _list = _list.where((p) => allow.contains(p.id)).toList(growable: false);
    }
    _hist = <String, Map<String, dynamic>>{};
    final pid = (widget.partnerId ?? '').trim();
    if (pid.isNotEmpty) {
      try {
        _hist = await BillService.purchaseHistoryOfPartner(widget.shopId, pid);
      } catch (_) {
        _hist = <String, Map<String, dynamic>>{};
      }
    }
    if (_hist.isNotEmpty) {
      final rest = <Product>[];
      final bought = <Product>[];
      for (final p in _list) {
        (_hist.containsKey(p.id) ? bought : rest).add(p);
      }
      // 买过的：按最近购买时间倒序；其余保持原有顺序
      bought.sort((a, b) {
        final la = (_hist[a.id]?['last'] ?? '').toString();
        final lb = (_hist[b.id]?['last'] ?? '').toString();
        return lb.compareTo(la);
      });
      _list = [...bought, ...rest];
    }
    if (mounted) setState(() => _loading = false);
  }

  /// 距今天数：last 形如 2026-12-11T21:05:00.000 或 2026-12-11 21:05
  int _daysAgo(Object? last) {
    final s = (last ?? '').toString().trim();
    if (s.isEmpty) return -1;
    final d = DateTime.tryParse(s.replaceFirst(' ', 'T'));
    if (d == null) return -1;
    final diff = DateTime.now().difference(d).inDays;
    return diff < 0 ? 0 : diff;
  }

  void _toggle(Product p) {
    setState(() {
      if (_selected.contains(p.id)) {
        _selected.remove(p.id);
      } else {
        _selected.add(p.id);
      }
    });
  }

  void _confirm() {
    final picked =
        _list.where((p) => _selected.contains(p.id)).toList(growable: false);
    Navigator.pop(context, picked);
  }

  /// 扫产品条形码：扫码 → 按条码/名称匹配商品 → 自动勾选
  Future<void> _scanProduct() async {
    // 提前拿到 messenger，避免异步返回后 context 失效导致红屏
    final messenger = ScaffoldMessenger.maybeOf(context);
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => const ScanPage(title: '扫产品条形码'),
      ),
    );
    if (!mounted) return;
    final barcode = (code ?? '').trim();
    if (barcode.isEmpty) return;

    // 先在全量商品里按条码精确匹配，再退化为名称/条码模糊匹配
    List<Product> all = [];
    try {
      all = await ProductService.list(widget.shopId, onlyActive: false);
    } catch (_) {}
    if (!mounted) return;

    Product? hit;
    for (final p in all) {
      final bc = (p.barcode ?? '').trim();
      if (bc.isNotEmpty && bc == barcode) {
        hit = p;
        break;
      }
    }
    if (hit == null) {
      for (final p in all) {
        final bc = (p.barcode ?? '').trim();
        if (bc.contains(barcode) || p.name.contains(barcode)) {
          hit = p;
          break;
        }
      }
    }

    if (hit == null) {
      // 没匹配到商品：把条码填进搜索框，让用户自己确认
      _ctrl.text = barcode;
      _load();
      messenger?.showSnackBar(
        SnackBar(content: Text('未找到条码对应的商品：$barcode')),
      );
      return;
    }

    // 命中：加入已选，并刷新列表保证可见
    _selected.add(hit.id);
    _ctrl.clear();
    await _load();
    if (!mounted) return;
    messenger?.showSnackBar(
      SnackBar(content: Text('已勾选：${hit.name}')),
    );
  }

  /// 临期小标签（剩余 >548 天 / 未设置 / 库存为 0 不显示）
  List<Widget> _expTag(Product p) {
    final stock = p.hasSpecStock ? p.specStockTotal : p.stock;
    if (stock <= 0) return const <Widget>[];
    final d = ExpUtil.soonestDays(p);
    if (d == null || !ExpUtil.show(d)) return const <Widget>[];
    final col = ExpUtil.colorOf(d)!;
    return <Widget>[
      const SizedBox(width: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: col.withValues(alpha:0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          ExpUtil.text(d),
          style: TextStyle(
            fontSize: 11,
            color: col,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ];
  }
  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.of(context).size.height * 0.85;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: maxH,
        child: Column(
          children: [
            // 顶部标题条
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
              child: Row(
                children: [
                  const Text(
                    '选择商品',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 8),
                  if (_selected.isNotEmpty)
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '已选 ${_selected.length}',
                        style: const TextStyle(fontSize: 12, color: Colors.blue),
                      ),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                ],
              ),
            ),
            // 搜索框 + 扫产品条形码
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      autofocus: false,
                      decoration: InputDecoration(
                        hintText: '搜索商品名称 / 条码',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        suffixIcon: _ctrl.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  _ctrl.clear();
                                  _load();
                                },
                              ),
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onChanged: (_) => _load(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // 扫产品条形码：扫到后按条码自动勾选商品
                  SizedBox(
                    height: 48,
                    width: 52,
                    child: FilledButton(
                      onPressed: _scanProduct,
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Icon(Icons.qr_code_scanner, size: 24),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            // 商品列表
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _list.isEmpty
                      ? Center(
                          child: Text(widget.allowedIds != null
                              ? '该客户还没有可退的商品（未销售过或已全部退完）'
                              : '没有商品，请先去商品档案新增'),
                        )
                      : ListView.separated(
                          itemCount: _list.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final p = _list[i];
                            final checked = _selected.contains(p.id);
                            final h = _hist[p.id];
                            final times = h == null ? 0 : (h['times'] ?? 0) as int;
                            final histQty =
                                h == null ? 0.0 : ((h['qty'] ?? 0) as num).toDouble();
                            final daysAgo = h == null ? -1 : _daysAgo(h['last']);
                            return ListTile(
                              leading: ProductThumb(
                                imageName: p.image,
                                name: p.name,
                                size: 42,
                              ),
                              title: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      p.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (times > 0) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFF1E0),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        '买过$times次共${Fmt.qty(histQty)}${p.unit}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFFE06A00),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                  ..._expTag(p),
                                ],
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (daysAgo >= 0)
                                    Text(
                                      daysAgo == 0
                                          ? '今天买过'
                                          : '$daysAgo天前买过',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFFE06A00),
                                      ),
                                    ),
                                  Text(
                                    widget.onlySellable
                                        ? '可退 ${Fmt.qty(widget.remainOf?[p.id] ?? 0)}${p.unit}'
                                            '　销价 ¥${Fmt.money(p.salePrice)}'
                                        : '库存 ${Fmt.qty(p.stock)}${p.unit}'
                                            '　销价 ¥${Fmt.money(p.salePrice)}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ],
                              ),
                              trailing: Icon(
                                checked
                                    ? Icons.check_circle
                                    : Icons.radio_button_unchecked,
                                color: checked
                                    ? Theme.of(context).colorScheme.primary
                                    : Colors.grey.shade400,
                              ),
                              onTap: () => _toggle(p),
                            );
                          },
                        ),
            ),
            // 底部确认条
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _selected.isEmpty
                            ? null
                            : () => setState(() => _selected.clear()),
                        child: const Text('清空'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: _selected.isEmpty ? null : _confirm,
                        child: Text(
                          _selected.isEmpty
                              ? '请勾选商品'
                              : '确定添加 ${_selected.length} 种',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
