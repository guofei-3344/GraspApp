import 'package:flutter/material.dart';
import '../services/local_db.dart';
import '../models/bill.dart';
import '../models/partner.dart';
import '../services/bill_service.dart';
import '../services/partner_service.dart';
import '../services/shop_service.dart';
import '../services/location_service.dart';
import '../utils/format.dart';
import 'bill_list_page.dart';
import '../widgets/partner_editor_sheet.dart';

/// 客户欠款单据：点客户整行进来，看这个客户的所有未结清/相关单据
class PartnerBillsPage extends StatefulWidget {
  const PartnerBillsPage({super.key, required this.partner});
  final Partner partner;

  @override
  State<PartnerBillsPage> createState() => _PartnerBillsPageState();
}

class _PartnerBillsPageState extends State<PartnerBillsPage> {
  bool _loading = true;
  String? _shopId;
  List<Bill> _bills = [];

  @override
  void initState() {
    super.initState();
    _load();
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
      final shopId = await ShopService.requireShopId();
      _shopId = shopId;
      final all = await BillService.list(shopId, limit: 1000);
      final list = all.where((b) => _match(b)).toList();
      if (mounted) {
        setState(() {
          _bills = list;
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 单据是否属于当前客户：优先按 partner_id，其次按客户名兜底
  bool _match(Bill b) {
    final pid = widget.partner.id;
    if (b.partnerId != null && b.partnerId!.isNotEmpty) {
      return b.partnerId == pid;
    }
    final name = widget.partner.name.trim();
    final bname = (b.partnerName ?? '').trim();
    return name.isNotEmpty && bname == name;
  }

  List<Bill> get _unpaid => _bills
      .where((b) => b.status != 'void' && b.unpaid > 0.001)
      .toList();

  double get _unpaidSum => _unpaid.fold<double>(0, (s, b) => s + b.unpaid);
  /// 退货总额（不冲减欠款，单独统计）
  double get _returnSum => _bills
      .where((b) => b.status != 'void' && b.type == 'return')
      .fold<double>(0, (s, b) => s + b.totalAmount);
  bool get _isCust => _bills.isEmpty
      ? true
      : _bills.first.type != 'purchase';

  /// 销售货款总额（不含退货）
  double get _saleSum => _bills
      .where((b) => b.status != 'void' && b.type == 'sale')
      .fold<double>(0, (s, b) => s + b.totalAmount);

  /// 净销售货款 = 销售货款 - 退货金额
  double get _netSale => _saleSum - _returnSum;

  /// 编辑：直接弹出编辑弹层，保存成功后刷新本页
  Future<void> _edit() async {
    final p = widget.partner;
    final shopId = _shopId ?? await ShopService.requireShopId();
    if (!mounted) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => PartnerEditorSheet(
        shopId: shopId,
        partner: p,
        type: _isCust ? 'customer' : 'supplier',
      ),
    );
    if (saved == true && mounted) {
      setState(() {});
      _load();
    }
  }

  /// 删除本客户，成功后返回上一页
  Future<void> _delete() async {
    final p = widget.partner;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('删除确认'),
        content: Text('确定删除「${p.name}」吗？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除',
                style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await PartnerService.remove(p.id);
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('删除失败：$e')));
    }
  }

  Future<void> _openDetail(Bill b) async {
    final shop = _shopId == null ? null : null;
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => BillDetailPage(bill: b, shop: shop),
      ),
    );
    if (changed == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.partner;
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F8),
      appBar: AppBar(
        title: Text(p.name),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.black87),
            onSelected: (v) {
              if (v == 'edit') _edit();
              if (v == 'del') _delete();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('编辑')),
              PopupMenuItem(value: 'del', child: Text('删除')),
            ],
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refreshFromCloud,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                children: [
                  _headCard(p),
                  const SizedBox(height: 10),
                  _sectionTitle('欠款单据（${_unpaid.length}）'),
                  const SizedBox(height: 6),
                  if (_unpaid.isEmpty)
                    _emptyCard('这个客户目前没有欠款单据')
                  else
                    ..._unpaid.map((b) => _billCard(b, unpaid: true)),
                  const SizedBox(height: 14),
                  _sectionTitle('全部单据（${_bills.length}）'),
                  const SizedBox(height: 6),
                  if (_bills.isEmpty)
                    _emptyCard('暂无与该客户关联的单据')
                  else
                    ..._bills.map((b) => _billCard(b, unpaid: b.unpaid > 0.001)),
                ],
              ),
            ),
    );
  }

  Future<void> _goMap(double lat, double lng, String mode) async {
    final ok = await LocationService.openGeo(lat, lng, mode: mode);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('未找到地图应用，请先安装高德/百度地图')));
    }
  }

  Widget _headCard(Partner p) {
    final sub = <String>[];
    if ((p.phone ?? '').isNotEmpty) sub.add('电话 ${p.phone}');
    if ((p.contact ?? '').isNotEmpty) sub.add('联系人 ${p.contact}');
    if ((p.address ?? '').isNotEmpty) sub.add('地址 ${p.address}');
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.person_outline,
                  size: 20, color: Color(0xFFE11D2E)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(p.name,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w600)),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text('欠款合计',
                      style: TextStyle(fontSize: 11, color: Colors.grey)),
                  Text(
                    '¥${Fmt.money(_unpaidSum)}',
                    style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFDC2626)),
                  ),
                ],
              ),
            ],
          ),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(sub.join('　'),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          ],
          if (p.hasLocation) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFE11D2E),
                      side: const BorderSide(color: Color(0xFFE11D2E)),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.location_on_outlined, size: 16),
                    label: const Text('查看位置', style: TextStyle(fontSize: 12)),
                    onPressed: () => _goMap(p.lat!, p.lng!, 'view'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: const Color(0xFFE11D2E),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.navigation_outlined, size: 16),
                    label: const Text('导航', style: TextStyle(fontSize: 12)),
                    onPressed: () => _goMap(p.lat!, p.lng!, 'nav'),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _metric('单据笔数', '${_bills.length}'),
              ),
              Expanded(
                child: _metric('欠款笔数', '${_unpaid.length}'),
              ),
              Expanded(
                child: _metric('销售货款', '¥${Fmt.money(_saleSum)}'),
              ),
              if (_isCust)
                Expanded(
                  child: _metric(
                    '退货金额',
                    '¥${Fmt.money(_returnSum)}',
                    color: const Color(0xFFEA580C),
                  ),
                ),
            ],
          ),
          if (_isCust && _returnSum > 0.001) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7ED),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFED7AA)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.receipt_long_outlined,
                      size: 16, color: Color(0xFFEA580C)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '销售货款 ¥${Fmt.money(_saleSum)} － 退货金额 ¥${Fmt.money(_returnSum)}',
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF9A3412)),
                    ),
                  ),
                  Text(
                    '实收 ¥${Fmt.money(_netSale)}',
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFEA580C)),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _metric(String label, String value, {Color? color}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 11, color: Colors.grey)),
        const SizedBox(height: 2),
        Text(value,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: color ?? const Color(0xFF333333))),
      ],
    );
  }

  Widget _sectionTitle(String t) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(t,
          style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.grey.shade600)),
    );
  }

  Widget _emptyCard(String msg) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 22),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(msg, style: TextStyle(fontSize: 13, color: Colors.grey.shade500)),
    );
  }

  Widget _billCard(Bill b, {required bool unpaid}) {
    final statusText = b.status == 'void'
        ? '已作废'
        : (unpaid ? '未结清' : '已过账');
    final statusColor = b.status == 'void'
        ? Colors.grey
        : (unpaid ? const Color(0xFFDC2626) : const Color(0xFF16A34A));
    final typeText = b.type == 'purchase' ? '采购' : (b.type == 'return' ? '退货' : '销售');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _openDetail(b),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('$typeText ${b.billNo}',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600)),
                    const Spacer(),
                    Text('金额 ¥${Fmt.money(b.totalAmount)}',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey.shade700)),
                    if (b.unpaid > 0.001 && b.status != 'void') ...[
                      const SizedBox(width: 10),
                      Text('欠 ¥${Fmt.money(b.unpaid)}',
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFDC2626))),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text('已收 ¥${Fmt.money(b.paidAmount)}',
                        style: TextStyle(
                            fontSize: 13, color: Colors.grey.shade500)),
                    const Spacer(),
                    Text(statusText,
                        style: TextStyle(fontSize: 12, color: statusColor)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(Fmt.dateTime(b.createdAt),
                    style: TextStyle(
                        fontSize: 11, color: Colors.grey.shade400)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
