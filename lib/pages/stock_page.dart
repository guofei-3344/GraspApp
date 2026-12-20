import 'package:flutter/material.dart';
import '../services/local_db.dart';

import '../models/product.dart';
import '../services/product_service.dart';
import '../services/report_service.dart';
import '../services/shop_service.dart';
import '../utils/format.dart';

/// 库存查询：当前库存 / 出入库流水
class StockPage extends StatefulWidget {
  const StockPage({super.key});

  @override
  State<StockPage> createState() => _StockPageState();
}

class _StockPageState extends State<StockPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tab = TabController(length: 2, vsync: this);

  final _searchCtrl = TextEditingController();

  String? _shopId;
  List<Product> _products = [];
  List<Map<String, dynamic>> _logs = [];
  bool _loading = true;
  bool _onlyLow = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tab.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 下拉刷新：先跟云端同步一次（顺带把本地改动推上去），
  /// 再重读本地数据刷新界面。网络失败也不影响本地刷新。
  Future<void> _refreshFromCloud() async {
    await LocalDb.I.refreshFromCloud();
    await _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _shopId = await ShopService.requireShopId();
      final kw = _searchCtrl.text.trim();
      _products = await ProductService.list(
        _shopId!,
        keyword: kw.isEmpty ? null : kw,
      );
      _logs = await ReportService.stockLogs(_shopId!, limit: 100);
    } catch (e) {
      _toast('加载失败：$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  List<Product> get _shown {
    if (!_onlyLow) return _products;
    return _products.where((p) => p.isLowStock).toList();
  }

  double get _totalValue =>
      _products.fold<double>(0, (s, p) => s + p.stock * p.purchasePrice);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('库存查询'),
        bottom: TabBar(
          controller: _tab,
          tabs: const [
            Tab(text: '当前库存'),
            Tab(text: '出入库流水'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tab,
        children: [
          _stockTab(),
          _logTab(),
        ],
      ),
    );
  }

  // ---------- 库存 ----------

  Widget _stockTab() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: '搜索名称 / 条码',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onSubmitted: (_) => _load(),
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('只看预警'),
                selected: _onlyLow,
                onSelected: (v) => setState(() => _onlyLow = v),
              ),
            ],
          ),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            '共 ${_products.length} 种商品　库存成本约 ¥${Fmt.money(_totalValue)}',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refreshFromCloud,
            child: _shown.isEmpty
                ? ListView(
                    children: const [
                      SizedBox(height: 100),
                      Center(child: Text('没有数据')),
                    ],
                  )
                : ListView.separated(
                    itemCount: _shown.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) => _stockTile(_shown[i]),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _stockTile(Product p) {
    final low = p.isLowStock;
    return ListTile(
      title: Text(
        p.spec != null && p.spec!.isNotEmpty
            ? '${p.name}（${p.spec}）'
            : p.name,
        style: const TextStyle(fontSize: 14),
      ),
      subtitle: Text(
        '库存 ${Fmt.qty(p.stock)}${p.unit}',
        style: TextStyle(
          fontSize: 12,
          color: low ? Colors.red : Colors.grey.shade600,
        ),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            Fmt.qty(p.stock),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: low ? Colors.red : Colors.black87,
            ),
          ),
          Text(
            p.unit,
            style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }

  // ---------- 流水 ----------

  Widget _logTab() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_logs.isEmpty) {
      return RefreshIndicator(
        onRefresh: _refreshFromCloud,
        child: ListView(
          children: const [
            SizedBox(height: 100),
            Center(child: Text('还没有出入库记录')),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _refreshFromCloud,
      child: ListView.separated(
        itemCount: _logs.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (_, i) => _logTile(_logs[i]),
      ),
    );
  }

  Widget _logTile(Map<String, dynamic> r) {
    // 本地库字段：change_qty / stock_after / note / products{}
    final qty = double.tryParse('${r['change_qty'] ?? 0}') ?? 0;
    final isIn = qty >= 0;
    final prod = r['products'] as Map<String, dynamic>?;
    final name = (prod?['name'] ?? '未知商品').toString();
    final unit = (prod?['unit'] ?? '').toString();
    final after = double.tryParse('${r['stock_after'] ?? ''}');
    final created = DateTime.tryParse('${r['created_at']}')?.toLocal();
    final note = (r['note'] ?? '').toString();

    return ListTile(
      leading: Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: (isIn ? Colors.green : Colors.orange).withOpacity(0.12),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          isIn ? '入' : '出',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: isIn ? Colors.green : Colors.orange,
          ),
        ),
      ),
      title: Text(name, style: const TextStyle(fontSize: 14)),
      subtitle: Text(
        '${note.isEmpty ? (isIn ? '入库' : '出库') : note}'
        '${created != null ? '　${Fmt.dateTime(created)}' : ''}'
        '${after != null ? '　结存 ${Fmt.qty(after)}$unit' : ''}',
        style: const TextStyle(fontSize: 11),
      ),
      trailing: Text(
        '${isIn ? '+' : ''}${Fmt.qty(qty)}$unit',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 15,
          color: isIn ? Colors.green : Colors.orange,
        ),
      ),
    );
  }
}