import 'package:flutter/material.dart';
import '../services/local_db.dart';
import '../models/product.dart';
import '../services/shop_service.dart';
import '../services/product_service.dart';
import '../services/archive_service.dart';
import '../utils/format.dart';
import '../utils/exp_util.dart';
import '../widgets/product_thumb.dart';
import 'product_edit_page.dart';
import 'product_detail_page.dart';
import 'archive_page.dart';
import '../widgets/no_share_menu.dart';

class ProductListPage extends StatefulWidget {
  const ProductListPage({super.key});

  @override
  State<ProductListPage> createState() => _ProductListPageState();
}

class _ProductListPageState extends State<ProductListPage> {
  final _search = TextEditingController();
  List<Product> _all = [];
  bool _loading = true;
  String? _shopId;
  String? _filterCategory;
  static const String _kAllCat = '__ALL__';
  static const String _kNoCat = '__NONE__';
  /// 分类选项 = 档案分类 ∪ 商品已用分类（去空、去重、排序）
  List<String> get _allCategories {
    final set = <String>{};
    try {
      for (final n in ArchiveService.names(ArchiveService.kindCategory)) {
        final t = n.trim();
        if (t.isNotEmpty) set.add(t);
      }
    } catch (_) {}
    for (final p in _all) {
      final t = (p.category ?? '').trim();
      if (t.isNotEmpty) set.add(t);
    }
    final list = set.toList()..sort();
    final hasNone = _all.any((p) => (p.category ?? '').trim().isEmpty);
    if (hasNone) list.add(_kNoCat);
    return list;
  }
  String? _filterStatus; // null / 已上架 / 未上架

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

  /// 下拉刷新：先跟云端同步一次（顺带把本地改动推上去），
  /// 再重读本地数据刷新界面。网络失败也不影响本地刷新。
  Future<void> _refreshFromCloud() async {
    await LocalDb.I.refreshFromCloud();
    await _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _shopId ??= await ShopService.requireShopId();
      _all = await ProductService.list(_shopId!);
    } catch (e) {
      _toast('$e');
    }
    if (mounted) setState(() => _loading = false);
  }

  List<Product> get _items {
    final k = _search.text.trim().toLowerCase();
    final list = _all.where((p) {
      if (_filterCategory != null) {
        final c = (p.category ?? '').trim();
        if (_filterCategory == _kNoCat) {
          if (c.isNotEmpty) return false;
        } else if (c != _filterCategory) {
          return false;
        }
      }
      if (_filterStatus != null) {
        final up = p.isActive;
        if (_filterStatus == '已上架' && !up) return false;
        if (_filterStatus == '未上架' && up) return false;
      }
      if (k.isEmpty) return true;
      final name = p.name.toLowerCase();
      final code = (p.code ?? '').toLowerCase();
      final bar = (p.barcode ?? '').toLowerCase();
      final brand = (p.brand ?? '').toLowerCase();
      final model = (p.model ?? '').toLowerCase();
      return name.contains(k) || code.contains(k) || bar.contains(k) || brand.contains(k) || model.contains(k);
    }).toList();
    // 临期排序：已过期的排最前，其次按剩余天数从小到大，其余保持原顺序
    final idx = <Product, int>{};
    for (var i = 0; i < list.length; i++) {
      idx[list[i]] = i;
    }
    list.sort((a, b) {
      final da = _expDays(a);
      final db = _expDays(b);
      final pa = (da != null && da < 0) ? 0 : 1;
      final pb = (db != null && db < 0) ? 0 : 1;
      if (pa != pb) return pa - pb;
      if (pa == 0) return da!.compareTo(db!);
      return (idx[a] ?? 0) - (idx[b] ?? 0);
    });
    return list;
  }
  /// 该商品最紧急的剩余天数（库存为 0 或未设置返回 null）
  int? _expDays(Product p) {
    final stock = p.hasSpecStock ? p.specStockTotal : p.stock;
    if (stock <= 0) return null;
    return ExpUtil.soonestDays(p);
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

  Future<void> _openDetail(Product p) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ProductDetailPage(product: p)),
    );
    if (changed == true) _load();
  }
  double get _totalStockValue =>
      _all.fold(0.0, (s, p) => s + p.stock * p.purchasePrice);

  double get _totalStock => _all.fold(0.0, (s, p) => s + p.stock);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: const Text('商品档案'),
        backgroundColor: Colors.white,
        elevation: 0.5,
        actions: [
          IconButton(
            tooltip: '商品设置',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ArchivePage()),
              );
              _load();
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('新增商品'),
      ),
      body: Column(
        children: [
          _searchBar(),
          _filterBar(),
          _totalBar(),
          Expanded(child: _bodyContent()),
        ],
      ),
    );
  }

  Widget _searchBar() => Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: TextField(
          contextMenuBuilder: noShareEditableMenu,
          controller: _search,
          decoration: InputDecoration(
            hintText: '请输入商品名称、编码、助记符、品牌',
            hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
            prefixIcon: const Icon(Icons.search, size: 20),
            isDense: true,
            filled: true,
            fillColor: const Color(0xFFF1F5F9),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(20),
              borderSide: BorderSide.none,
            ),
          ),
          onChanged: (_) => setState(() {}),
        ),
      );

  Widget _dropBtnLabel(String label) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label,
              style: const TextStyle(fontSize: 13.5, color: Color(0xFF334155))),
          const Icon(Icons.arrow_drop_down, size: 20, color: Color(0xFF64748B)),
        ]),
      );
  Widget _dropBtn(String label, VoidCallback onTap) =>
      InkWell(onTap: onTap, child: _dropBtnLabel(label));

  Widget _filterBar() {
    final cats = _allCategories;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
      child: Row(children: [
        PopupMenuButton<String>(
          onSelected: (v) => setState(() {
            _filterCategory = v == _kAllCat ? null : v;
          }),
          itemBuilder: (c) => [
            if (_filterCategory == null)
              const CheckedPopupMenuItem<String>(
                value: _kAllCat,
                checked: true,
                child: Text('全部分类'),
              )
            else
              const PopupMenuItem<String>(
                value: _kAllCat,
                child: Text('全部分类'),
              ),
            ...cats.map((n) {
              final label = n == _kNoCat ? '未分类' : n;
              return _filterCategory == n
                  ? CheckedPopupMenuItem<String>(
                      value: n, checked: true, child: Text(label))
                  : PopupMenuItem<String>(value: n, child: Text(label));
            }),
          ],
          child: _dropBtnLabel(
            _filterCategory == null
                ? '全部分类'
                : (_filterCategory == _kNoCat ? '未分类' : _filterCategory!),
          ),
        ),
        PopupMenuButton<String>(
          onSelected: (v) => setState(() => _filterStatus = v == '全部' ? null : v),
          itemBuilder: (c) => const [
            PopupMenuItem<String>(value: '全部', child: Text('全部')),
            PopupMenuItem<String>(value: '已上架', child: Text('已上架')),
            PopupMenuItem<String>(value: '未上架', child: Text('未上架')),
          ],
          child: _dropBtnLabel('全部仓库'),
        ),
        Expanded(child: Container()),
        _dropBtn(
          '筛选',
          () => showModalBottomSheet(
            context: context,
            builder: (c) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ListTile(
                  title: const Text('全部商品'),
                  trailing: _filterStatus == null ? const Icon(Icons.check) : null,
                  onTap: () {
                    setState(() => _filterStatus = null);
                    Navigator.pop(c);
                  },
                ),
                ListTile(
                  title: const Text('已上架'),
                  trailing: _filterStatus == '已上架' ? const Icon(Icons.check) : null,
                  onTap: () {
                    setState(() => _filterStatus = '已上架');
                    Navigator.pop(c);
                  },
                ),
                ListTile(
                  title: const Text('未上架'),
                  trailing: _filterStatus == '未上架' ? const Icon(Icons.check) : null,
                  onTap: () {
                    setState(() => _filterStatus = '未上架');
                    Navigator.pop(c);
                  },
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _totalBar() => Container(
        color: const Color(0xFFF8FAFC),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(children: [
          Text(
            '库存总数:${Fmt.qty(_totalStock)}',
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
          ),
        ]),
      );

  Widget _bodyContent() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final items = _items;
    if (items.isEmpty) {
      return const Center(child: Text('还没有商品，点右下角新增'));
    }
    return RefreshIndicator(
      onRefresh: _refreshFromCloud,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 110),
        itemCount: items.length + 1,
        itemBuilder: (_, i) {
          if (i == items.length) return _totalRow();
          return _card(items[i]);
        },
      ),
    );
  }

  Widget _totalRow() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: Text(
            '库存总金额:${Fmt.money(_totalStockValue)}',
            style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
          ),
        ),
      );

  Widget _kv(String label, String? value, {Color? color, bool bold = false}) {
    final v = (value == null || value.trim().isEmpty) ? '' : value;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        v.isEmpty ? '$label:' : '$label:$v',
        style: TextStyle(
          fontSize: 12,
          height: 1.35,
          color: color ?? (v.isEmpty ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
          fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _card(Product p) {
    final low = p.stockWarn > 0 && p.stock <= p.stockWarn;
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => _openDetail(p),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 71,
                height: 71,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: ProductThumb(
                    imageName: p.image,
                    name: p.name,
                    size: 71,
                    radius: 4,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(width: 0.5, color: const Color(0xFFE2E8F0)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.25),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    _kv('规格', p.spec),
                    _kv('批发价',
                        p.wholesalePrice > 0 ? '￥${Fmt.money(p.wholesalePrice)}' : null),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: p.hasSpecStock
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '库存数量:合计 ${Fmt.qty(p.specStockTotal)}${p.unit}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: low
                                        ? const Color(0xFFDC2626)
                                        : const Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: p.specStocks.entries.map((e) {
                                    final neg = e.value <= 0;
                                    return Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: neg
                                            ? const Color(0xFFFEF2F2)
                                            : const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: neg
                                              ? const Color(0xFFFCA5A5)
                                              : const Color(0xFFE2E8F0),
                                        ),
                                      ),
                                      child: Text(
                                        '${e.key} ${Fmt.qty(e.value)}${p.unit}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: neg
                                              ? const Color(0xFFDC2626)
                                              : const Color(0xFF334155),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                            )
                          : Text(
                              '库存数量:${Fmt.qty(p.stock)}${p.unit}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: low
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFF0F172A),
                              ),
                            ),
                    ),
                    _expTip(p),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
  /// 列表卡片上的到期提示（库存为 0 或剩余 >548 天不显示）
  Widget _expTip(Product p) {
    final d = _expDays(p);
    if (d == null || !ExpUtil.show(d)) return const SizedBox.shrink();
    final col = ExpUtil.colorOf(d)!;
    final e = ExpUtil.soonestExpire(p);
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Text(
        (e == null ? '' : '到期 ' + Fmt.date(e) + ' · ') + ExpUtil.text(d),
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: col,
        ),
      ),
    );
  }
}
