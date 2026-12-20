import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../services/shop_service.dart';
import 'login_page.dart';
import 'setup_page.dart';
import 'product_list_page.dart';
import 'bill_list_page.dart';
import 'bill_create_page.dart';
import 'stock_page.dart';
import 'report_page.dart';
import 'settings_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _loading = true;
  Map<String, dynamic>? _shop;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _shop = await ShopService.myShop();
      _err = null;
    } catch (e) {
      _err = '$e';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _logout() async {
    await AuthService.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginPage()),
      (_) => false,
    );
  }

  void _go(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    if (_err != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('出错了'), actions: [
          IconButton(onPressed: _logout, icon: const Icon(Icons.logout)),
        ]),
        body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_err!))),
      );
    }

    final shop = _shop;
    if (shop == null) {
      return const SetupPage();
    }

    final tiles = <_Tile>[
      _Tile('开销售单', Icons.point_of_sale, const Color(0xFF0F62FE), () => _go(const BillCreatePage(type: 'sale'))),
      _Tile('采购入库', Icons.arrow_downward, const Color(0xFF16A34A), () => _go(const BillCreatePage(type: 'purchase'))),
      _Tile('单据查询', Icons.receipt_long, const Color(0xFF7C3AED), () => _go(const BillListPage())),
      _Tile('商品档案', Icons.inventory_2_outlined, const Color(0xFFEA580C), () => _go(const ProductListPage())),
      _Tile('库存查询', Icons.warehouse_outlined, const Color(0xFF0891B2), () => _go(const StockPage())),
      _Tile('经营报表', Icons.bar_chart, const Color(0xFFDB2777), () => _go(const ReportPage())),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(shop['name']?.toString() ?? '我的店铺', style: const TextStyle(fontSize: 18)),
            Text(AuthService.currentUser?.email ?? '', style: const TextStyle(fontSize: 11)),
          ],
        ),
        actions: [
          IconButton(tooltip: '设置', icon: const Icon(Icons.settings), onPressed: () => _go(const SettingsPage())),
          IconButton(tooltip: '退出', icon: const Icon(Icons.logout), onPressed: _logout),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              children: tiles.map((t) {
                return InkWell(
                  onTap: t.onTap,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    decoration: BoxDecoration(
                      color: t.color.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: t.color.withOpacity(0.25)),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(t.icon, color: t.color, size: 30),
                        const SizedBox(height: 8),
                        Text(t.label, style: TextStyle(color: t.color, fontWeight: FontWeight.w600, fontSize: 13)),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tile {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  _Tile(this.label, this.icon, this.color, this.onTap);
}
