import 'package:flutter/material.dart';
import '../models/product.dart';
import '../services/shop_service.dart';
import '../services/product_service.dart';
import '../utils/format.dart';
import 'product_edit_page.dart';

class ProductListPage extends StatefulWidget {
  const ProductListPage({super.key});

  @override
  State<ProductListPage> createState() => _ProductListPageState();
}

class _ProductListPageState extends State<ProductListPage> {
  final _search = TextEditingController();
  List<Product> _items = [];
  bool _loading = true;
  String? _shopId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _shopId ??= await ShopService.requireShopId();
      _items = await ProductService.list(_shopId!, keyword: _search.text.trim());
    } catch (e) {
      _toast('$e');
    }
    if (mounted) setState(() => _loading = false);
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _edit([Product? p]) async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ProductEditPage(product: p)),
    );
    if (ok == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('商品档案'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _load(),
              decoration: InputDecoration(
                hintText: '搜索名称/编号/条码',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(icon: const Icon(Icons.clear), onPressed: () {
                  _search.clear();
                  _load();
                }),
              ),
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('新增商品'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? const Center(child: Text('还没有商品，点右下角新增'))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    itemCount: _items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final p = _items[i];
                      final low = p.stockWarn > 0 && p.stock <= p.stockWarn;
                      return ListTile(
                        title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          [
                            if (p.code != null && p.code!.isNotEmpty) '编号 ${p.code}',
                            if (p.spec != null && p.spec!.isNotEmpty) p.spec!,
                            '售价 ${Fmt.money(p.salePrice)}',
                          ].join(' | '),
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('库存 ${Fmt.qty(p.stock)}${p.unit}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: low ? Colors.red : Colors.green.shade700,
                                )),
                            if (low) const Text('预警', style: TextStyle(fontSize: 10, color: Colors.red)),
                          ],
                        ),
                        onTap: () => _edit(p),
                      );
                    },
                  ),
                ),
    );
  }
}
