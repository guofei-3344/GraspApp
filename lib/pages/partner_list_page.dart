import 'package:flutter/material.dart';
import '../services/local_db.dart';

import '../models/partner.dart';
import '../services/partner_service.dart';
import '../services/shop_service.dart';
import '../utils/format.dart';
import 'partner_bills_page.dart';
import '../widgets/no_share_menu.dart';
import '../widgets/partner_editor_sheet.dart';

/// 客户 / 供应商资料
class PartnerListPage extends StatefulWidget {
  const PartnerListPage({super.key, this.initialType = 'customer'});

  /// 'customer' 客户 | 'supplier' 供应商
  final String initialType;

  @override
  State<PartnerListPage> createState() => _PartnerListPageState();
}

class _PartnerListPageState extends State<PartnerListPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tab =
      TabController(length: 2, vsync: this, initialIndex: widget.initialType == 'supplier' ? 1 : 0);

  final _searchCtrl = TextEditingController();

  String? _shopId;
  bool _loading = true;
  List<Partner> _all = [];
  Map<String, Map<String, double>> _stats = {};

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
      _all = await PartnerService.list(_shopId!);
      _stats = PartnerService.statsByPartner();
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

  List<Partner> _filtered(String type) {
    final kw = _searchCtrl.text.trim().toLowerCase();
    final list = _all.where((p) {
      if (p.type != type) return false;
      if (kw.isEmpty) return true;
      final hay = '${p.name} ${p.phone ?? ''} ${p.contact ?? ''}'.toLowerCase();
      return hay.contains(kw);
    }).toList();
    return _sortByDebtThenHistory(list);
  }

  /// 客户排序：
  /// 1) 有欠款的排前面，按欠款金额从大到小；
  /// 2) 其余按进货总金额从大到小，金额相同再按进货次数（频率）从多到少；
  /// 3) 仍然相同则按最近开单时间从新到旧，最后保持原顺序。
  List<Partner> _sortByDebtThenHistory(List<Partner> src) {
    final indexed = src.asMap().entries.toList();
    indexed.sort((a, b) {
      final sa = _stats[a.value.id] ?? const <String, double>{};
      final sb = _stats[b.value.id] ?? const <String, double>{};
      final da = sa['debt'] ?? 0;
      final db = sb['debt'] ?? 0;
      final hasA = da > 0.001;
      final hasB = db > 0.001;
      if (hasA != hasB) return hasA ? -1 : 1;
      if (hasA && hasB) {
        final c = db.compareTo(da);
        if (c != 0) return c;
      } else {
        // 都不欠款：先比进货总金额，再比进货频率，再看最近开单时间
        final na = sa['net'] ?? 0;
        final nb = sb['net'] ?? 0;
        final c = nb.compareTo(na);
        if (c != 0) return c;
        final ca = sa['count'] ?? 0;
        final cb = sb['count'] ?? 0;
        final c2 = cb.compareTo(ca);
        if (c2 != 0) return c2;
        final la = sa['last'] ?? 0;
        final lb = sb['last'] ?? 0;
        final c3 = lb.compareTo(la);
        if (c3 != 0) return c3;
      }
      return a.key.compareTo(b.key);
    });
    return indexed.map((e) => e.value).toList();
  }

  Future<void> _openBills(Partner p) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PartnerBillsPage(partner: p)),
    );
    if (mounted) _load();
  }

  Future<void> _openEditor({Partner? partner, String type = 'customer'}) async {
    if (_shopId == null) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => PartnerEditorSheet(shopId: _shopId!, partner: partner, type: type),
    );
    if (saved == true) _load();
  }

  Future<void> _delete(Partner p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('删除确认'),
        content: Text('确定删除「${p.name}」吗？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await PartnerService.remove(p.id);
      _toast('已删除');
      _load();
    } catch (e) {
      _toast('删除失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('客户资料'),
        bottom: TabBar(
          controller: _tab,
          tabs: const [
            Tab(text: '客户'),
            Tab(text: '供应商'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                  child: TextField(
          contextMenuBuilder: noShareEditableMenu,
                    controller: _searchCtrl,
                    decoration: InputDecoration(
                      hintText: '搜索名称 / 电话',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    controller: _tab,
                    children: [
                      _listView('customer'),
                      _listView('supplier'),
                    ],
                  ),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _loading
            ? null
            : () => _openEditor(
                  type: _tab.index == 0 ? 'customer' : 'supplier',
                ),
        icon: const Icon(Icons.add),
        label: const Text('新增'),
      ),
    );
  }

  Widget _listView(String type) {
    final rows = _filtered(type);
    final isCust = type == 'customer';
    return RefreshIndicator(
      onRefresh: _refreshFromCloud,
      child: rows.isEmpty
          ? ListView(
              children: [
                const SizedBox(height: 120),
                Center(
                  child: Text(
                    isCust ? '还没有客户，点右下角新增' : '还没有供应商，点右下角新增',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ),
              ],
            )
          : ListView.separated(
              itemCount: rows.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final p = rows[i];
                final st = _stats[p.id] ?? const <String, double>{};
                final saleSum = st['sale'] ?? 0;
                final returnSum = st['return'] ?? 0;
                final netDebt = st['debt'] ?? 0;
                final sub = <String>[];
                if ((p.phone ?? '').isNotEmpty) sub.add('电话 ${p.phone}');
                if ((p.contact ?? '').isNotEmpty) sub.add('联系人 ${p.contact}');
                if (isCust && saleSum > 0.001) {
                  if (returnSum > 0.001) {
                    sub.add('销售 ¥${Fmt.money(saleSum)}');
                    sub.add('退货 ¥${Fmt.money(returnSum)}');
                    sub.add('实应收 ¥${Fmt.money(saleSum - returnSum)}');
                  } else {
                    sub.add('销售 ¥${Fmt.money(saleSum)}');
                  }
                } else if (isCust && returnSum > 0.001) {
                  sub.add('退货 ¥${Fmt.money(returnSum)}');
                }
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor:
                        (isCust ? Colors.blue : Colors.green).withOpacity(0.12),
                    child: Icon(
                      isCust ? Icons.person_outline : Icons.local_shipping_outlined,
                      color: isCust ? Colors.blue : Colors.green,
                      size: 20,
                    ),
                  ),
                  title: Text(p.name, style: const TextStyle(fontSize: 14)),
                  subtitle: sub.isEmpty
                      ? null
                      : Text(sub.join('　'), style: const TextStyle(fontSize: 12)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isCust ? netDebt > 0.001 : p.balance > 0)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _openBills(p),
                            child: Text(
                              '欠 ¥${Fmt.money(isCust ? netDebt : p.balance)}',
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.red),
                            ),
                          ),
                        ),
                    ],
                  ),
                  onTap: () async {
                    // 点整行 = 看这个客户的欠款 / 销售单据
                    await _openBills(p);
                  },
                );
              },
            ),
    );
  }
}
