import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../models/bill.dart';
import '../models/product.dart';
import '../services/bill_service.dart';
import '../services/receipt_service.dart';
import '../services/shop_service.dart';
import '../services/product_service.dart';
import '../services/local_db.dart';
import '../widgets/product_thumb.dart';
import '../utils/format.dart';
import 'bill_create_page.dart';
import 'product_detail_page.dart';
import '../widgets/no_share_menu.dart';

/// 单据查询：按日期分组的单据列表 + 详情 + 分享
class BillListPage extends StatefulWidget {
  const BillListPage({super.key, this.type});

  /// null=全部，'sale'=销售，'purchase'=采购
  final String? type;

  @override
  State<BillListPage> createState() => _BillListPageState();
}

/// 排序方式
enum _SortBy { dateDesc, dateAsc, amountDesc, amountAsc }

class _BillListPageState extends State<BillListPage> {
  List<Bill> _bills = [];
  bool _loading = true;
  String? _shopId;
  Map<String, dynamic>? _shop;

  final TextEditingController _searchCtrl = TextEditingController();
  String _keyword = '';
  _SortBy _sortBy = _SortBy.dateDesc;
  bool _onlyUnpaid = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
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
      _shop = await ShopService.myShop();
      _shopId = _shop?['id'] as String?;
      if (_shopId != null) {
        _bills = await BillService.list(_shopId!, type: widget.type);
      }
    } catch (e) {
      _toast('加载失败：' + e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String get _pageTitle {
    if (widget.type == 'purchase') return '采购单列表';
    if (widget.type == 'return') return '退货单列表';
    return '销售单列表';
  }

  /// 过滤 + 排序后的单据
  List<Bill> get _visible {
    final want = widget.type;
    var list = _bills.where((b) {
      // 销保底：指定了单据类型时，严格只保留该类型（销售单列表不放退货单/采购单）
      if (want != null && b.type != want) return false;
      if (_onlyUnpaid) {
        if (b.status == 'void' || b.unpaid <= 0.001) return false;
      }
      if (_keyword.trim().isEmpty) return true;
      final k = _keyword.trim().toLowerCase();
      final no = b.billNo.toLowerCase();
      final pn = (b.partnerName ?? '').toLowerCase();
      final goods = b.items.map((e) => e.productName.toLowerCase()).join(' ');
      return no.contains(k) || pn.contains(k) || goods.contains(k);
    }).toList();

    switch (_sortBy) {
      case _SortBy.dateDesc:
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        break;
      case _SortBy.dateAsc:
        list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        break;
      case _SortBy.amountDesc:
        list.sort((a, b) => b.totalAmount.compareTo(a.totalAmount));
        break;
      case _SortBy.amountAsc:
        list.sort((a, b) => a.totalAmount.compareTo(b.totalAmount));
        break;
    }
    return list;
  }

  /// 按日期分组（保持排序结果顺序）
  List<MapEntry<String, List<Bill>>> _grouped(List<Bill> list) {
    final map = <String, List<Bill>>{};
    for (final b in list) {
      final key = Fmt.date(b.createdAt);
      map.putIfAbsent(key, () => []).add(b);
    }
    return map.entries.toList();
  }

  /// 新建单据
  Future<void> _createNew() async {
    final type = widget.type ?? 'sale';
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => BillCreatePage(type: type)),
    );
    if (ok == true) _load();
  }

  void _showMoreMenu() {
    showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (_) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.add_circle_outline,
                  color: Color(0xFFE11D2E)),
              title: Text(widget.type == 'purchase'
                  ? '新建采购单'
                  : (widget.type == 'return' ? '新建退货单' : '新建销售单')),
              onTap: () => Navigator.pop(context, 'new'),
            ),
            ListTile(
              leading: const Icon(Icons.sort, color: Color(0xFF7C3AED)),
              title: const Text('排序'),
              onTap: () => Navigator.pop(context, 'sort'),
            ),
            ListTile(
              leading: const Icon(Icons.filter_alt_outlined,
                  color: Color(0xFFEA580C)),
              title: Text(_onlyUnpaid ? '显示全部单据' : '只看欠款单据'),
              onTap: () => Navigator.pop(context, 'filter'),
            ),
            ListTile(
              leading: const Icon(Icons.refresh, color: Color(0xFF0891B2)),
              title: const Text('刷新'),
              onTap: () => Navigator.pop(context, 'refresh'),
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    ).then((v) {
      if (!mounted) return;
      if (v == 'new') _createNew();
      if (v == 'sort') _showSortSheet();
      if (v == 'filter') setState(() => _onlyUnpaid = !_onlyUnpaid);
      if (v == 'refresh') _load();
    });
  }

  void _showSortSheet() {
    showModalBottomSheet<_SortBy>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (_) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Row(children: [
                Icon(Icons.sort, size: 18),
                SizedBox(width: 6),
                Text('排序方式',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              ]),
            ),
            _sortTile('日期从新到旧', _SortBy.dateDesc),
            _sortTile('日期从旧到新', _SortBy.dateAsc),
            _sortTile('金额从大到小', _SortBy.amountDesc),
            _sortTile('金额从小到大', _SortBy.amountAsc),
            const SizedBox(height: 6),
          ],
        ),
      ),
    ).then((v) {
      if (v != null && mounted) setState(() => _sortBy = v);
    });
  }

  Widget _sortTile(String label, _SortBy v) {
    final sel = _sortBy == v;
    return ListTile(
      dense: true,
      leading: Icon(
        sel ? Icons.radio_button_checked : Icons.radio_button_unchecked,
        size: 20,
        color: sel ? const Color(0xFFE11D2E) : Colors.grey,
      ),
      title: Text(label),
      onTap: () => Navigator.pop(context, v),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _visible;
    final groups = _grouped(list);
    final sumAmount = list.fold<double>(0, (s, b) => s + b.totalAmount);

    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        title: Text(_pageTitle,
            style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: Colors.black87)),
        actions: [
          IconButton(
            tooltip: '新建',
            icon: const Icon(Icons.add, size: 28, color: Color(0xFFE11D2E)),
            onPressed: _createNew,
          ),
          IconButton(
            tooltip: '更多',
            icon: const Icon(Icons.more_vert, color: Colors.black87),
            onPressed: _showMoreMenu,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          _searchBar(),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _refreshFromCloud,
                    child: groups.isEmpty
                        ? ListView(
                            children: [
                              const SizedBox(height: 100),
                              Center(
                                child: Text(
                                  _keyword.isEmpty && !_onlyUnpaid
                                      ? '还没有单据，点右上角 + 开一张'
                                      : '没有符合条件的单据',
                                  style: TextStyle(color: Colors.grey.shade600),
                                ),
                              ),
                            ],
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.only(bottom: 12),
                            itemCount: groups.length,
                            itemBuilder: (_, gi) {
                              final g = groups[gi];
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _dateHeader(g.key, g.value),
                                  ...g.value.map(_card),
                                ],
                              );
                            },
                          ),
                  ),
          ),
          _bottomBar(list.length, sumAmount),
        ],
      ),
    );
  }

  Widget _searchBar() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: const Color(0xFFF2F3F5),
          borderRadius: BorderRadius.circular(20),
        ),
        child: TextField(
          contextMenuBuilder: noShareEditableMenu,
          controller: _searchCtrl,
          onChanged: (v) => setState(() => _keyword = v),
          style: const TextStyle(fontSize: 14),
          decoration: InputDecoration(
            isDense: true,
            hintText: '输入单据号、客户名、商品',
            hintStyle: TextStyle(fontSize: 13, color: Colors.grey.shade500),
            prefixIcon:
                Icon(Icons.search, size: 20, color: Colors.grey.shade500),
            suffixIcon: _keyword.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() => _keyword = '');
                    },
                  ),
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 11),
          ),
        ),
      ),
    );
  }

  Widget _dateHeader(String date, List<Bill> bills) {
    final total = bills.fold<double>(0, (s, b) => s + b.totalAmount);
    return Container(
      color: const Color(0xFFF2F3F5),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 8),
      child: Row(
        children: [
          Text(date,
              style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.black54)),
          const SizedBox(width: 10),
          Text(bills.length.toString() + '单',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
          const Spacer(),
          Text('日销售合计:¥' + Fmt.money(total),
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey.shade600)),
        ],
      ),
    );
  }

  Widget _card(Bill b) {
    final voided = b.status == 'void';
    final qty = b.items.fold<double>(0, (s, i) => s + i.qty);
    final hasName = b.partnerName != null && b.partnerName!.isNotEmpty;
    final partner = hasName ? b.partnerName! : '散客/未指定客户';
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => _openDetail(b),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          partner,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color:
                                voided ? Colors.grey : const Color(0xFF222222),
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _statusChip(b),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(voided ? '金额' : '应收金额',
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade500)),
                      const SizedBox(width: 4),
                      Text(
                        '¥' + Fmt.money(b.totalAmount),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: voided ? Colors.grey : const Color(0xFF333333),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        Fmt.hm(b.createdAt),
                        style: TextStyle(
                            fontSize: 11, color: Colors.grey.shade400),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '电话号码 ' +
                        ((b.partnerPhone != null &&
                                b.partnerPhone!.trim().isNotEmpty)
                            ? b.partnerPhone!
                            : '未填写'),
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Text('业务员',
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade500)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          (_shop?['owner_name'] ?? _shop?['name'] ?? '默认')
                              .toString(),
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        b.billNo,
                        style: TextStyle(
                            fontSize: 11, color: Colors.grey.shade400),
                      ),
                    ],
                  ),
                  if (!voided && b.unpaid > 0.001) ...[
                    const SizedBox(height: 4),
                    Text(
                      '欠款 ¥' + Fmt.money(b.unpaid),
                      style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFFDC2626),
                          fontWeight: FontWeight.w500),
                    ),
                  ],
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              decoration: BoxDecoration(
                color: const Color(0xFFF7F8FA),
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(6),
                ),
              ),
              child: Row(
                children: [
                  Text(
                    '金额合计¥' + Fmt.money(b.totalAmount),
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '数量合计' + Fmt.qty(qty),
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                  ),
                  const Spacer(),
                  Text(
                    '打印次数 0次',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade400),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusChip(Bill b) {
    if (b.status == 'void') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.grey.shade400),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text('已作废',
            style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
      );
    }
    final unpaid = b.unpaid > 0.001;
    final color = unpaid ? const Color(0xFFDC2626) : const Color(0xFF16A34A);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: color.withOpacity(0.55)),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        unpaid ? '未结清' : '已过账',
        style:
            TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w500),
      ),
    );
  }

  Widget _bottomBar(int count, double sum) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Colors.grey.shade300)),
        ),
        child: Row(
          children: [
            _barBtn(Icons.sort, '排序', _showSortSheet),
            _barBtn(Icons.add_circle_outline, '新增', _createNew, primary: true),
          ],
        ),
      ),
    );
  }

  Widget _barBtn(IconData icon, String label, VoidCallback onTap,
      {bool active = false, bool primary = false}) {
    final color = primary
        ? const Color(0xFFE11D2E)
        : (active ? const Color(0xFFE11D2E) : Colors.grey.shade700);
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 19, color: color),
              const SizedBox(height: 1),
              Text(label, style: TextStyle(fontSize: 11, color: color)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openDetail(Bill b) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => BillDetailPage(bill: b, shop: _shop),
      ),
    );
    if (changed == true) _load();
  }
}

/// 单据详情（管家婆样式）
class BillDetailPage extends StatefulWidget {
  const BillDetailPage({super.key, required this.bill, this.shop});

  final Bill bill;
  final Map<String, dynamic>? shop;

  @override
  State<BillDetailPage> createState() => _BillDetailPageState();
}

class _BillDetailPageState extends State<BillDetailPage> {
  Map<String, dynamic> _shop = {};
  bool _busy = false;

  /// 原生分享通道（发微信文字）
  static const MethodChannel _shareChannel =
      MethodChannel('com.grasp.lite/share');

  /// 明细默认折叠（截图里是「展开明细」按钮）
  bool _expanded = false;

  /// 已展开「展示明细」的商品名（多规格品类）
  final Set<String> _openSpec = <String>{};

  /// 商品图片映射 productId -> image 文件名
  Map<String, String?> _images = {};
  /// 商品档案里的规格标签集合（productId -> 规格名集合），判断是否多规格商品
  Map<String, Set<String>> _archiveSpecs = {};

  String? _partnerAddress;
  String? _partnerPhone;

  @override
  void initState() {
    super.initState();
    _shop = widget.shop ?? {};
    // 退货单明细直接展开，重点看退的是哪些商品
    _expanded = widget.bill.type == 'return';
    if (_shop.isEmpty) _loadShop();
    _loadPartner();
    _loadImages();
  }

  /// 载入本单商品的图片
  Future<void> _loadImages() async {
    try {
      final shopId = await ShopService.requireShopId();
      final list = await ProductService.list(shopId);
      final map = <String, String?>{};
      final specMap = <String, Set<String>>{};
      for (final p in list) {
        map[p.id] = p.image;
        final set = <String>{};
        for (final c in p.colors) {
          final t = c.trim();
          if (t.isNotEmpty) set.add(t);
        }
        for (final k in p.specStocks.keys) {
          final t = k.trim();
          if (t.isNotEmpty) set.add(t);
        }
        specMap[p.id] = set;
      }
      if (!mounted) return;
      setState(() {
        _images = map;
        _archiveSpecs = specMap;
      });
    } catch (_) {}
  }

  Future<void> _loadShop() async {
    try {
      final s = await ShopService.myShop();
      if (s != null && mounted) setState(() => _shop = s);
    } catch (_) {}
  }

  /// 客户地址/电话（截图里的「地址信息」）
  Future<void> _loadPartner() async {
    final pid = widget.bill.partnerId;
    if (pid == null) return;
    try {
      final row = LocalDb.I.findById('partners', pid.toString());
      if (row == null) return;
      final addr = row['address']?.toString();
      final ph = row['phone']?.toString();
      if (!mounted) return;
      setState(() {
        _partnerAddress = (addr == null || addr.isEmpty) ? null : addr;
        _partnerPhone = (ph == null || ph.isEmpty) ? null : ph;
      });
    } catch (_) {}
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// 点单品名 → 打开该商品的档案详情页
  Future<void> _openProduct(String productId, String fallbackName) async {
    if (productId.isEmpty) {
      _toast('该商品不存在');
      return;
    }
    try {
      final shopId = await ShopService.requireShopId();
      final list = await ProductService.list(shopId, onlyActive: false);
      Product? target;
      for (final p in list) {
        if (p.id == productId) {
          target = p;
          break;
        }
      }
      if (!mounted) return;
      if (target == null) {
        _toast('该商品已删除' +
            (fallbackName.isEmpty ? '' : '（' + fallbackName + '）'));
        return;
      }
      final picked = target;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ProductDetailPage(product: picked)),
      );
      if (mounted) _loadImages();
    } catch (e) {
      if (mounted) _toast('打开商品详情失败');
    }
  }

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    _toast(label + '已复制');
  }

  Future<void> _shareText() async {
    try {
      final copied =
          await ReceiptService.shareAsText(bill: widget.bill, shop: _shop);
      if (mounted && copied) {
        _toast('文字账单已复制，粘贴到微信或短信发给客户即可');
      }
    } catch (e) {
      _toast('分享文字失败：' + e.toString());
    }
  }

  Future<void> _void() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('作废单据'),
        content: const Text('作废后将自动回滚库存，且无法恢复。确定继续？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确定作废', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await BillService.voidBill(widget.bill.id);
      _toast('已作废');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _toast('作废失败：' + e.toString());
    }
  }

  /// 删除已作废单据（不可恢复）
  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('删除单据'),
        content: Text('删除后该单据及明细将彻底移除，无法恢复。\n单号：${widget.bill.billNo}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确定删除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await BillService.deleteBill(widget.bill.id);
      _toast('已删除');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _toast('删除失败：' + e.toString());
    }
  }

  /// 标记货款已结清
  Future<void> _settle() async {
    final b = widget.bill;
    final unpaid = b.unpaid;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('结清货款'),
        content: Text(
            '确认客户已付清 ${Fmt.money(unpaid > 0 ? unpaid : 0)} 元？\n结清后本单显示为已结清。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child:
                const Text('确认结清', style: TextStyle(color: Color(0xFF16A34A))),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await BillService.settleBill(b.id);
      _toast('已结清货款');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _toast('结清失败：' + e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 右上角菜单
  void _showMenu() {
    showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (_) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.cancel_outlined, color: Colors.red),
              title: const Text('此单作废'),
              onTap: () => Navigator.pop(context, 'void'),
            ),
            ListTile(
              leading: const Icon(Icons.share, color: Color(0xFF16A34A)),
              title: const Text('发微信给客户'),
              onTap: () => Navigator.pop(context, 'share'),
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    ).then((v) async {
      if (!mounted) return;
      if (v == 'void') await _void();
      if (v == 'share') await _shareToCustomer();
    });
  }

  /// 修改订单：带原单内容进开单页，保存时作废旧单再生成新单
  Future<void> _editOrder() async {
    if (_busy) return;
    final b = widget.bill;
    if (b.status == 'void') {
      _toast('已作废的单据不能修改');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('修改销售单'),
        content: Text('将打开 ${b.billNo} 的内容供你修改。\n\n'
            '保存后：原单据自动作废并回滚库存，再按修改后的内容生成一张新单据。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child:
                const Text('开始修改', style: TextStyle(color: Color(0xFF0EA5E9))),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (!mounted) return;
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => BillCreatePage(type: b.type, editBill: b),
      ),
    );
    if (done == true && mounted) {
      Navigator.pop(context, true);
    }
  }

  /// 把单据生成一张图片（PNG）发给微信客户
  // ignore: unused_element
  Future<void> _shareImage() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bill = widget.bill;
      final shop = _shop ?? <String, dynamic>{};
      final png =
          await ReceiptService.buildBillImageFile(bill: bill, shop: shop);
      if (png == null) {
        if (!mounted) return;
        _toast('图片生成失败，请重试');
        return;
      }
      bool ok = false;
      try {
        ok = await _shareChannel.invokeMethod<bool>(
              'sendFileToWechat',
              <String, dynamic>{
                'path': png,
                'title': '${bill.typeLabel}-${bill.billNo}',
              },
            ) ??
            false;
      } catch (e) {
        ok = false;
      }
      if (!mounted) return;
      _toast(ok ? '图片单已发送，选好友发送即可' : '发送失败，请重试');
    } catch (e) {
      if (mounted) _toast('发送失败：' + e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 一键把单据以「文字 + 网页链接」形式发给微信客户
  Future<void> _shareToCustomer() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bill = widget.bill;
      final shop = _shop ?? <String, dynamic>{};
      final text = ReceiptService.buildShareLink(bill: bill, shop: shop);

      // 先把文字放剪贴板兜底
      try {
        await Clipboard.setData(ClipboardData(text: text));
      } catch (_) {}

      bool ok = false;
      // 优先发「卡片图片」（店名/数量/客户/红色金额 + 链接）
      final card =
          await ReceiptService.buildShareCardFile(bill: bill, shop: shop);
      if (card != null) {
        try {
          ok = await _shareChannel.invokeMethod<bool>(
                'sendFileToWechat',
                <String, dynamic>{
                  'path': card,
                  'title': '${bill.typeLabel}-${bill.billNo}',
                },
              ) ??
              false;
        } catch (e) {
          ok = false;
        }
      }
      // 卡片图发出后，紧接着自动补发一条「文字 + 蓝色链接」
      bool textOk = false;
      if (ok) {
        // 先等分享面板交出去，再拉起微信发文字
        await Future.delayed(const Duration(milliseconds: 900));
      }
      try {
        textOk = await _shareChannel.invokeMethod<bool>(
              'sendToWechat',
              <String, dynamic>{'text': text},
            ) ??
            false;
      } catch (e) {
        textOk = false;
      }
      ok = ok || textOk;
      if (!mounted) return;
      if (ok) {
        _toast('已打开微信，选好友发送即可');
      } else {
        _toast('链接已复制，打开微信粘贴发送即可');
      }
    } catch (e) {
      _toast('分享失败：' + e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  @override
  Widget build(BuildContext context) {
    final b = widget.bill;
    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        title: Text(
            b.type == 'purchase'
                ? '采购单详情'
                : (b.type == 'return' ? '退货单详情' : '销售单详情'),
            style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: Colors.black87)),
        actions: [
          IconButton(
            tooltip: '更多',
            icon: const Icon(Icons.more_vert, color: Colors.black87),
            onPressed: _showMenu,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
              child: RepaintBoundary(
                key: ReceiptService.captureKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _headCard(b),
                    const SizedBox(height: 8),
                    _infoCard(b),
                    const SizedBox(height: 8),
                    _goodsCard(b),
                    const SizedBox(height: 8),
                    _sumCard(b),
                  ],
                ),
              ),
            ),
          ),
          _bottomBar(b),
        ],
      ),
    );
  }

  // ============ 状态角标 ============
  Widget _chip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: color.withOpacity(0.6)),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(text,
          style: TextStyle(
              fontSize: 11, color: color, fontWeight: FontWeight.w500)),
    );
  }

  // ============ 顶部：单号 + 应收金额 ============
  Widget _headCard(Bill b) {
    final voided = b.status == 'void';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        b.billNo,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: voided ? Colors.grey : const Color(0xFF222222),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () => _copy(b.billNo, '单号'),
                      borderRadius: BorderRadius.circular(3),
                      child: const Padding(
                        padding: EdgeInsets.all(2),
                        child: Text('复制',
                            style: TextStyle(
                                fontSize: 11, color: Color(0xFFE11D2E))),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              voided
                  ? _chip('已作废', Colors.grey.shade600)
                  : (b.unpaid > 0.001
                      ? _chip('未结清', const Color(0xFFDC2626))
                      : _chip('已过账', const Color(0xFF16A34A))),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text('应收金额',
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade500)),
              const SizedBox(width: 8),
              Text(
                '¥' + Fmt.money(b.totalAmount),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: voided ? Colors.grey : const Color(0xFF222222),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ============ 基本信息 ============
  Widget _row(String label, String value,
      {Color? valueColor, bool bold = false, Widget? tail}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(label,
                style: TextStyle(fontSize: 13, color: Colors.grey.shade500)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                color: valueColor ?? const Color(0xFF333333),
                fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          if (tail != null) tail,
        ],
      ),
    );
  }

  Widget _cardWrap(String title, List<Widget> children) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 3,
                height: 13,
                decoration: BoxDecoration(
                  color: const Color(0xFFE11D2E),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 6),
              Text(title,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF222222))),
            ],
          ),
          const SizedBox(height: 6),
          ...children,
        ],
      ),
    );
  }

  Widget _infoCard(Bill b) {
    final partner = (b.partnerName == null || b.partnerName!.isEmpty)
        ? '散客/未指定客户'
        : b.partnerName!;
    final staff = (_shop['owner_name'] ?? _shop['name'] ?? '默认').toString();
    final addr = _partnerAddress ??
        (_shop['address'] == null || _shop['address'].toString().isEmpty
            ? '未填写'
            : _shop['address'].toString());
    final phone = _partnerPhone ?? '';
    final r0 = b.type == 'return';
    return _cardWrap('基本信息', [
      _row('单据编号', b.billNo, tail: _copyBtn(b.billNo)),
      _row(r0 ? '退货客户' : '客户名称', partner),
      _row(r0 ? '应退金额' : '累计应收', '¥' + Fmt.money(b.totalAmount),
          valueColor: const Color(0xFFDC2626), bold: true),
      _row('电话号码', phone.isEmpty ? '未填写' : phone),
      _row(
        '地址信息',
        addr,
        tail: phone.isEmpty ? null : _copyBtn(phone),
      ),
      _row('单据时间', Fmt.dateTime(b.createdAt)),
      _row('业务员', staff),
      _row(
          '单据状态',
          b.status == 'void'
              ? '已作废'
              : (r0
                  ? ((b.totalAmount - b.paidAmount) > 0.001 ? '未退清' : '已退货')
                  : (b.unpaid > 0.001 ? '未结清' : '已过账')),
          valueColor: b.status == 'void'
              ? Colors.grey
              : (b.unpaid > 0.001
                  ? const Color(0xFFDC2626)
                  : const Color(0xFF16A34A))),
      if (b.remark != null && b.remark!.trim().isNotEmpty)
        _row('备注', b.remark!),
    ]);
  }

  Widget _copyBtn(String text) {
    return InkWell(
      onTap: () => _copy(text, '内容'),
      borderRadius: BorderRadius.circular(3),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text('复制',
            style: TextStyle(fontSize: 11, color: Color(0xFFE11D2E))),
      ),
    );
  }

  // ============ 销售商品（可展开明细）============
  Widget _goodsCard(Bill b) {
    final qty = b.items.fold<double>(0, (s, i) => s + i.qty);
    final isRet = b.type == 'return';
    return _cardWrap(
        b.type == 'purchase' ? '采购商品' : (isRet ? '退货明细' : '销售商品'), [
      Row(
        children: [
          Text('金额合计 ¥' + Fmt.money(b.totalAmount),
              style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
          const SizedBox(width: 12),
          Text('数量合计 ' + Fmt.qty(qty),
              style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
        ],
      ),
      const SizedBox(height: 4),
      if (b.items.isEmpty)
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFF7F8FA),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Icon(Icons.info_outline, size: 16, color: Colors.grey.shade500),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                    isRet
                        ? '这笔退货没有记录到具体商品，仅有金额 ¥' +
                            Fmt.money(b.totalAmount) +
                            '（可能是旧数据）'
                        : '无明细',
                    style:
                        TextStyle(fontSize: 12, color: Colors.grey.shade600)),
              ),
            ],
          ),
        )
      else if (_expanded || _mergeGiftRows(b.items, isRet).length <= 5)
        ..._mergeGiftRows(b.items, isRet).map((e) => _itemRowWithSpec(e.item,
            isReturn: isRet, giftQty: e.giftQty, totalQty: e.qty, totalAmount: e.amount))
      else
        // 超过 5 种时，先展示前 5 种，其余点「展开明细」查看
        ..._mergeGiftRows(b.items, isRet)
            .take(5)
            .map((e) => _itemRowWithSpec(e.item,
                isReturn: isRet,
                giftQty: e.giftQty,
                totalQty: e.qty,
                totalAmount: e.amount)),
      if (!_expanded && _mergeGiftRows(b.items, isRet).length > 5)
        InkWell(
          onTap: () => setState(() => _expanded = true),
          borderRadius: BorderRadius.circular(4),
          child: Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 2),
            child: Text.rich(
              TextSpan(
                style: TextStyle(fontSize: 12, color: Colors.grey.shade400),
                children: [
                  TextSpan(
                      text: '还有 ' +
                          (_mergeGiftRows(b.items, isRet).length - 5)
                              .toString() +
                          ' 种商品，点'),
                  const TextSpan(
                    text: '「展开明细」',
                    style: TextStyle(
                        color: Color(0xFFE11D2E), fontWeight: FontWeight.w600),
                  ),
                  const TextSpan(text: '查看全部'),
                ],
              ),
            ),
          ),
        ),
    ]);
  }

  /// 把同一商品（同名）的全部明细行（含赠品行）合并成一行：
  /// 外层只出一行，数量/金额为该商品全部规格（含赠品）的合计。
  List<_MergedItem> _mergeGiftRows(List<BillItem> items, bool isReturn) {
    final order = <String>[];
    final groups = <String, _MergedItem>{};
    for (final it in items) {
      final k = it.productName;
      final cur = groups[k];
      if (cur == null) {
        order.add(k);
        groups[k] = _MergedItem(it, 0, qty: it.qty, amount: it.amount);
      } else {
        groups[k] = _MergedItem(
          cur.item,
          cur.giftQty + (it.isGift ? it.qty : 0),
          qty: cur.qty + it.qty,
          amount: cur.amount + it.amount,
        );
      }
    }
    // 补记每个商品里赠品行的累计数量（用于橙字「共赠送」）
    final giftTotals = <String, double>{};
    for (final it in items) {
      if (it.isGift) giftTotals[it.productName] = (giftTotals[it.productName] ?? 0) + it.qty;
    }
    final out = <_MergedItem>[];
    for (final k in order) {
      final g = groups[k]!;
      out.add(_MergedItem(g.item, giftTotals[k] ?? 0, qty: g.qty, amount: g.amount));
    }
    return out;
  }
  /// 当前单据里「同名商品」对应的全部明细行（按规格区分，含赠品行）
  List<BillItem> _specSiblings(String productName) {
    final out = <BillItem>[];
    for (final it in widget.bill.items) {
      if (it.productName == productName) out.add(it);
    }
    return out;
  }

  /// 是否为该同名商品在单据里出现的第一行（只在第一行显示「展示明细」入口）
  bool _isFirstSpecRow(BillItem it) {
    final rows = _specSiblings(it.productName);
    if (rows.isEmpty) return true;
    return identical(rows.first, it) || rows.first == it;
  }

  /// 该商品下面是否挂了赠品行（赠品单独算展示，不占规格数）
  bool _hasGiftRow(String productName) {
    for (final r in _specSiblings(productName)) {
      if (r.isGift) return true;
    }
    return false;
  }

  /// 该商品档案里是否是多规格商品（档案规格 > 1 个）
  bool _isMultiSpecProduct(String productName) {
    for (final r in _specSiblings(productName)) {
      final id = r.productId;
      if (id == null) continue;
      final set = _archiveSpecs[id];
      if (set != null && set.length > 1) return true;
    }
    return false;
  }

  /// 是否要出「展示规格」入口：商品档案多规格，或者本单该商品带赠品行，都显示
  bool _hasMultiSpec(String productName) =>
      _isMultiSpecProduct(productName) || _hasGiftRow(productName);

  /// 该同名商品在「本单」里实际下单的非赠品规格数量（已去重、空规格不计）
  int _specCount(String productName) => _specNames(productName).where((s) => s.isNotEmpty).length;

  /// 按钮文字：显示本单实际下单的规格数（N个规格）
  String _specCountText(String productName) {
    var n = _specCount(productName);
    if (n < 1) n = 1;
    return '（' + n.toString() + '个规格）';
  }

  /// 非赠品行里去重后的规格名集合
  Set<String> _specNames(String productName) {
    final specs = <String>{};
    for (final r in _specSiblings(productName)) {
      if (r.isGift) continue;
      final s = (r.spec ?? '').trim();
      if (s.isEmpty) continue;
      specs.add(s);
    }
    return specs;
  }

  /// 多规格展示明细：只列 规格 / 单价 / 数量 / 金额
  /// 版式：左侧「规格」保持不动，右侧「单价 / 数量 / 金额」整组右对齐顶到卡片右边沿
  Widget _specTable(List<BillItem> rows,
      {bool isReturn = false, double? maxWidth}) {
    const grey = Color(0xFF888888);
    const ink = Color(0xFF333333);
    final head = TextStyle(fontSize: 10.5, color: grey);
    final specNames = <String>{};
    for (final r in rows) {
      if (r.isGift) continue; // 赠品不计入规格
      specNames.add((r.spec ?? '').trim());
    }

    // 版式：不留缩略图占位，规格列从灰框最左边横排撑满剩余宽度，
    // 单价 / 数量 / 金额固定靠右，金额右缘贴到框右边缘。

    Widget flexCell(String t,
        {TextAlign align = TextAlign.right,
        TextStyle? style}) {
      return Text(
        t,
        textAlign: align,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: style ?? const TextStyle(fontSize: 11.5, color: ink),
      );
    }

    // 列宽按可用宽度自适应，避免小屏溢出（原固定 92/54/96 共 242 会挤出屏幕）
    Widget buildRow({required Widget specCell, required Widget priceCell,
        required Widget qtyCell, required Widget amountCell}) {
      // 灰色框左 8 右 2 内边距，共 10
      final avail = (maxWidth != null ? maxWidth! - 10.0 : 262.0);
      // 单价 / 数量 / 金额三列整体右移并贴到卡片右边缘。
      // 宽度改成按屏宽比例自适应（华为 P60 这类窄屏不再挤在一起）：
      // 每列 = avail * 比例，列间固定留 gap 空隙，规格列占剩下的宽度。
      const gap = 8.0;
      // 三列宽度按「内容最远需要的宽度」给足，不再按比例留空，
      // 剩下的宽度全给规格列 —— 这样金额右缘刚好贴到灰框右内边，
      // 规格名也能一行写完（格子按实际文字宽度算）。
      double wPrice = avail * 0.22;
      double wQty = avail * 0.13;
      double wAmt = avail * 0.26;
      // 大屏上限
      if (wPrice > 96) wPrice = 96;
      if (wQty > 56) wQty = 56;
      if (wAmt > 104) wAmt = 104;
      // 小屏下限（金额/单价不断行）
      if (wPrice < 58) wPrice = 58;
      if (wQty < 38) wQty = 38;
      if (wAmt < 70) wAmt = 70;
      // 规格列吃掉剩余全部宽度 → 金额右缘正好贴到灰框右内边（右侧空白用完）。
      // 用 OverflowBox 让规格名一行写完，即使稍微超出也不折行、不省略。
      double wSpec = avail - wPrice - wQty - wAmt - gap * 2;
      if (wSpec < 40) wSpec = 40;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: specCell),
          SizedBox(width: wPrice, child: priceCell),
          const SizedBox(width: gap),
          SizedBox(width: wQty, child: qtyCell),
          const SizedBox(width: gap),
          SizedBox(width: wAmt, child: amountCell),
        ],
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(8, 6, 2, 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF2F3F5),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Column(
        children: [
          buildRow(
            specCell: Text('规格', style: head),
            priceCell: flexCell('单价', style: head),
            qtyCell: flexCell('数量', style: head),
            amountCell: flexCell('金额', style: head),
          ),
          ...rows.map((r) {
            final sp = (r.spec ?? '').trim();
            final gift = r.isGift || r.amount.abs() < 0.005;
            return Padding(
              padding: const EdgeInsets.only(top: 5),
              child: buildRow(
                specCell: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: sp.isEmpty ? '—' : sp),
                      if (gift)
                        const TextSpan(
                          text: '（赠）',
                          style: TextStyle(
                              fontSize: 10,
                              color: Color(0xFFE11D2E),
                              fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                  textAlign: TextAlign.left,
                  softWrap: false,
                  maxLines: 1,
                  overflow: TextOverflow.visible,
                  style: const TextStyle(fontSize: 11.5, color: ink),
                ),
                priceCell: flexCell('¥' + Fmt.money(r.price)),
                qtyCell: flexCell(Fmt.qty(r.qty)),
                amountCell: flexCell(
                  '¥' + Fmt.money(r.amount),
                  style: TextStyle(
                      fontSize: 11.5,
                      color: isReturn ? const Color(0xFFDC2626) : ink,
                      fontWeight: FontWeight.w600),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  /// 整行宽度的规格表：与商品行同宽（不再被 44px 缩略图缩进），
  /// 灰框右侧可以真正顶到卡片右内边。
  Widget _specTableFull(BillItem it, {bool isReturn = false}) {
    return LayoutBuilder(
      builder: (ctx, cons) => _specTable(
          _specSiblings(it.productName),
          isReturn: isReturn,
          maxWidth: cons.maxWidth),
    );
  }

  /// 商品行 + 其后的整行规格表（展开时）
  Widget _itemRowWithSpec(BillItem it,
      {bool isReturn = false,
      double giftQty = 0,
      double totalQty = 0,
      double totalAmount = 0}) {
    final row = _itemRow(it,
        isReturn: isReturn,
        giftQty: giftQty,
        totalQty: totalQty,
        totalAmount: totalAmount);
    if (_hasMultiSpec(it.productName) &&
        _isFirstSpecRow(it) &&
        _openSpec.contains(it.productName)) {
      return SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [row, _specTableFull(it, isReturn: isReturn)],
        ),
      );
    }
    return row;
  }

  Widget _itemRow(BillItem it,
      {bool isReturn = false,
      double giftQty = 0,
      double totalQty = 0,
      double totalAmount = 0}) {
    final q = totalQty > 0 ? totalQty : it.qty;
    final amt = totalAmount.abs() > 0.004 ? totalAmount : it.amount;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F8FA),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _openProduct(it.productId, it.productName),
                    child: ProductThumb(
                      imageName: _images[it.productId],
                      name: it.productName,
                      size: 44,
                      radius: 6,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (isReturn)
                      Container(
                        margin: const EdgeInsets.only(right: 5),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEE2E2),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: const Text('退货',
                            style: TextStyle(
                                fontSize: 9.5,
                                color: Color(0xFFDC2626),
                                fontWeight: FontWeight.w600)),
                      ),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: it.productName.isEmpty
                                  ? '未知商品'
                                  : it.productName,
                            ),
                          ],
                        ),
                        style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF222222)),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '¥' +
                      Fmt.money(it.price) +
                      '/' +
                      it.unit +
                      '　' +
                      (isReturn ? '退 ' : '× ') +
                      Fmt.qty(q) +
                      it.unit,
                  style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                ),
                // 赠品提示
                if (false && !it.isGift && giftQty > 0)
                  Text(
                    '赠送 ' + Fmt.qty(giftQty) + it.unit,
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFFEA580C)),
                  ),
                // 赠品提示
                if (false && !it.isGift && giftQty > 0)
                  Text(
                    '赠送 ' + Fmt.qty(giftQty) + it.unit,
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFFEA580C)),
                  ),
                if (_hasMultiSpec(it.productName) && _isFirstSpecRow(it))
                  InkWell(
                    onTap: () => setState(() {
                      if (_openSpec.contains(it.productName)) {
                        _openSpec.remove(it.productName);
                      } else {
                        _openSpec.add(it.productName);
                      }
                    }),
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            (_openSpec.contains(it.productName) ? '收起规格' : '展示规格') +
                                _specCountText(it.productName),
                            style: const TextStyle(
                                fontSize: 11, color: Color(0xFFE11D2E)),
                          ),
                          Icon(
                            _openSpec.contains(it.productName)
                                ? Icons.expand_less
                                : Icons.expand_more,
                            size: 15,
                            color: const Color(0xFFE11D2E),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
                ],
              ),
          ),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (isReturn)
                const Text('应退',
                    style: TextStyle(fontSize: 9.5, color: Color(0xFFDC2626))),
              Text(
                '¥' + Fmt.money(amt),
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: isReturn
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF333333)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ============ 合计 ============
  Widget _sumCard(Bill b) {
    final lives = b.items.where((i) => !i.isGift).toList();
    final qty = b.items.fold<double>(0, (s, i) => s + i.qty);
    final kinds = lives.length;
    final isRet = b.type == 'return';
    return _cardWrap(isRet ? '退货合计' : '合计', [
      _row(isRet ? '退货数量' : '数量合计', Fmt.qty(qty)),
      _row('品类合计', kinds.toString()),
      _row(isRet ? '应退金额' : '金额合计', '¥' + Fmt.money(b.totalAmount),
          bold: true, valueColor: isRet ? const Color(0xFFDC2626) : null),
      _row(isRet ? '已退金额' : '已收金额', '¥' + Fmt.money(b.paidAmount)),
      if (!isRet && b.unpaid > 0.001)
        _row('未收金额', '¥' + Fmt.money(b.unpaid),
            valueColor: const Color(0xFFDC2626), bold: true),
      if (isRet && (b.totalAmount - b.paidAmount) > 0.001)
        _row('尚未退金额', '¥' + Fmt.money(b.totalAmount - b.paidAmount),
            valueColor: const Color(0xFFDC2626), bold: true),
    ]);
  }

  // ============ 底部操作 ============
  Widget _bottomBar(Bill b) {
    final voided = b.status == 'void';
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Colors.grey.shade300)),
        ),
        child: Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _busy ? null : _shareToCustomer,
                icon: const Icon(Icons.send, size: 16),
                label: const Text('发微信',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFE11D2E),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 46),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            if (!voided && b.unpaid > 0.001) ...[
              const SizedBox(width: 6),
              Expanded(
                child: FilledButton(
                  onPressed: _busy ? null : _settle,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text('已结清货款',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ),
            ],
            const SizedBox(width: 6),
            Expanded(
              child: voided
                  ? FilledButton(
                      onPressed: _busy ? null : _delete,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text('删除',
                          style: TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                    )
                  : FilledButton.icon(
                      onPressed: _busy ? null : _editOrder,
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('修改销售单',
                          style: TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFEA580C),
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 详情页明细行合并后的一行：主商品行 + 该行累计赠送数量
class _MergedItem {
  final BillItem item;
  final double giftQty;
  final double qty;
  final double amount;
  _MergedItem(this.item, this.giftQty, {double? qty, double? amount})
      : qty = qty ?? item.qty,
        amount = amount ?? item.amount;
}
