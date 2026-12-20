import 'package:flutter/material.dart';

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
            onRefresh: _load,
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
        '成本 ¥${Fmt.money(p.purchasePrice)}　售价 ¥${Fmt.money(p.salePrice)}'
        '${low ? '　预警线 ${Fmt.qty(p.stockWarn)}' : ''}',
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
        onRefresh: _load,
        child: ListView(
          children: const [
            SizedBox(height: 100),
            Center(child: Text('还没有出入库记录')),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        itemCount: _logs.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (_, i) => _logTile(_logs[i]),
      ),
    );
  }

  Widget _logTile(Map<String, dynamic> r) {
    final qty = (r['qty'] as num?)?.toDouble() ?? 0;
    final isIn = qty >= 0;
    final prod = r['products'] as Map<String, dynamic>?;
    final name = (prod?['name'] as String?) ?? '未知商品';
    final unit = (prod?['unit'] as String?) ?? '';
    final created = DateTime.tryParse('${r['created_at']}')?.toLocal();

    return ListTile(
      leading: Text(
        isIn ? '入' : '出',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.bold,
          color: isIn ? Colors.green : Colors.orange,
        ),
      ),
      title: Text(name, style: const TextStyle(fontSize: 14)),
      subtitle: Text(
        '${r['reason'] ?? ''}'
        '${created != null ? '　${Fmt.dateTime(created)}' : ''}',
        style: const TextStyle(fontSize: 11),
      ),
      trailing: Text(
        '${isIn ? '+' : ''}${Fmt.qty(qty)}$unit',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: isIn ? Colors.green : Colors.orange,
        ),
      ),
    );
  }
}
