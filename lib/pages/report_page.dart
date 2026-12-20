import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/shop_service.dart';
import '../services/report_service.dart';

class ReportPage extends StatefulWidget {
  const ReportPage({super.key});

  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  bool _loading = true;
  String? _error;
  int _days = 7;

  Map<String, num> _dash = {};
  List<MapEntry<String, double>> _trend = [];
  List<Map<String, dynamic>> _top = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final shopId = await ShopService.requireShopId();
      final dash = await ReportService.dashboard(shopId);
      final trend = await ReportService.salesTrend(shopId, days: _days);
      final top = await _loadTopProducts(shopId);
      if (!mounted) return;
      setState(() {
        _dash = dash;
        _trend = trend;
        _top = top;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<List<Map<String, dynamic>>> _loadTopProducts(String shopId) async {
    final db = Supabase.instance.client;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: _days - 1));
    final rows = await db
        .from('bill_items')
        .select('product_name, unit, qty, amount, bills!inner(shop_id, type, status, created_at)')
        .eq('bills.shop_id', shopId)
        .eq('bills.type', 'sale')
        .eq('bills.status', 'done')
        .gte('bills.created_at', start.toIso8601String());
    final agg = <String, Map<String, dynamic>>{};
    for (final r in rows as List) {
      final name = '${r['product_name']}';
      final unit = '${r['unit'] ?? ''}';
      final qty = (r['qty'] as num?)?.toDouble() ?? 0;
      final amt = (r['amount'] as num?)?.toDouble() ?? 0;
      final cur = agg[name] ?? {'name': name, 'unit': unit, 'qty': 0.0, 'amount': 0.0};
      cur['qty'] = (cur['qty'] as double) + qty;
      cur['amount'] = (cur['amount'] as double) + amt;
      agg[name] = cur;
    }
    final list = agg.values.toList()
      ..sort((a, b) => (b['amount'] as double).compareTo(a['amount'] as double));
    return list.take(10).toList();
  }

  String _money(num v) {
    final s = v.toStringAsFixed(2);
    return s.endsWith('.00') ? s.substring(0, s.length - 3) : s;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('经营报表'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _errorView()
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                    children: [
                      _dashCards(),
                      const SizedBox(height: 16),
                      _trendCard(),
                      const SizedBox(height: 16),
                      _topCard(),
                    ],
                  ),
                ),
    );
  }

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.cloud_off, size: 48, color: Colors.grey),
            const SizedBox(height: 12),
            Text(_error ?? '加载失败', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      ),
    );
  }

  Widget _dashCards() {
    final widgets = <Widget>[
      _statCard('今日销售额', '¥${_money(_dash['todaySales'] ?? 0)}', Colors.blue),
      _statCard('今日采购额', '¥${_money(_dash['todayPurchases'] ?? 0)}', Colors.orange),
      _statCard('库存市值', '¥${_money(_dash['stockValue'] ?? 0)}', Colors.green),
      _statCard('在售商品', '${_dash['productCount'] ?? 0} 种', Colors.purple),
    ];
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.75,
      children: widgets,
    );
  }

  Widget _statCard(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: color)),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _trendCard() {
    final maxV = _trend.isEmpty
        ? 0.0
        : _trend.map((e) => e.value).reduce((a, b) => a > b ? a : b);
    final total = _trend.fold<double>(0, (s, e) => s + e.value);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text('销售趋势',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                const Spacer(),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 7, label: Text('近7天')),
                    ButtonSegment(value: 30, label: Text('近30天')),
                  ],
                  selected: {_days},
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  onSelectionChanged: (v) {
                    setState(() => _days = v.first);
                    _load();
                  },
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '合计 ¥${_money(total)}',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 140,
              child: _trend.isEmpty
                  ? const Center(child: Text('暂无数据'))
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: _trend.map((e) {
                        final h = maxV <= 0 ? 0.0 : (e.value / maxV) * 100;
                        return Expanded(
                          child: Tooltip(
                            message: '${e.key}  ¥${_money(e.value)}',
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Container(
                                    height: h < 2 ? 2 : h,
                                    decoration: BoxDecoration(
                                      color: Colors.blue.shade400,
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(3),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  if (_days <= 7)
                                    Text(
                                      e.key,
                                      style: const TextStyle(fontSize: 9),
                                    )
                                  else
                                    const SizedBox(height: 11),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _topCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '热销 Top10（近$_days天）',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (_top.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    '该时间段暂无销售记录',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ),
              )
            else
              ...List.generate(_top.length, (i) {
                final r = _top[i];
                final qty = (r['qty'] as double);
                final amt = (r['amount'] as double);
                final q = qty == qty.roundToDouble()
                    ? qty.toInt().toString()
                    : qty.toStringAsFixed(2);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      _rankBadge(i),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${r['name']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14),
                            ),
                            Text(
                              '销量 $q${r['unit'] ?? ''}',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '¥${_money(amt)}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _rankBadge(int i) {
    final Color c;
    if (i == 0) {
      c = const Color(0xFFEAB308);
    } else if (i == 1) {
      c = const Color(0xFF94A3B8);
    } else if (i == 2) {
      c = const Color(0xFFB45309);
    } else {
      c = Colors.grey.shade400;
    }
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.withOpacity(0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '${i + 1}',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: c,
        ),
      ),
    );
  }
}
