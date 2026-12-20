import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/bill.dart';
import '../services/bill_service.dart';
import '../services/receipt_service.dart';
import '../services/shop_service.dart';
import '../utils/format.dart';
import '../widgets/receipt_view.dart';

/// 单据查询：列表 + 详情 + 分享（文字/图片/PDF/打印/二维码）
class BillListPage extends StatefulWidget {
  const BillListPage({super.key, this.type});

  /// null=全部，'sale'=销售，'purchase'=采购
  final String? type;

  @override
  State<BillListPage> createState() => _BillListPageState();
}

class _BillListPageState extends State<BillListPage> {
  List<Bill> _bills = [];
  bool _loading = true;
  String? _shopId;
  Map<String, dynamic>? _shop;

  @override
  void initState() {
    super.initState();
    _load();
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
      _toast('加载失败：$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.type == null
            ? '单据查询'
            : (widget.type == 'sale' ? '销售单' : '采购单')),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: _bills.isEmpty
                  ? ListView(
                      children: const [
                        SizedBox(height: 120),
                        Center(child: Text('还没有单据')),
                      ],
                    )
                  : ListView.separated(
                      itemCount: _bills.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) => _tile(_bills[i]),
                    ),
            ),
    );
  }

  Widget _tile(Bill b) {
    final voided = b.status == 'void';
    return ListTile(
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: b.isSale
                  ? Colors.blue.withOpacity(0.12)
                  : Colors.orange.withOpacity(0.12),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              b.isSale ? '销' : '购',
              style: TextStyle(
                fontSize: 11,
                color: b.isSale ? Colors.blue : Colors.orange,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              b.billNo,
              style: const TextStyle(fontSize: 14),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            '¥${Fmt.money(b.totalAmount)}',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          '${Fmt.dateTime(b.createdAt)}'
          '${b.partnerName != null ? '  ${b.partnerName}' : ''}'
          '${voided ? '  [已作废]' : ''}',
          style: TextStyle(
            fontSize: 12,
            color: voided ? Colors.red : Colors.grey.shade600,
          ),
        ),
      ),
      trailing: const Icon(Icons.chevron_right, size: 18),
      onTap: () => _openDetail(b),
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

/// 单据详情 + 分享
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

  @override
  void initState() {
    super.initState();
    _shop = widget.shop ?? {};
    if (_shop.isEmpty) _loadShop();
  }

  Future<void> _loadShop() async {
    try {
      final s = await ShopService.myShop();
      if (s != null && mounted) setState(() => _shop = s);
    } catch (_) {}
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// 分享前先离开当前页面，让 RepaintBoundary 处于可绘制状态
  Future<void> _shareImage() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await ReceiptService.shareCapturedImage(
        fileName: '${widget.bill.billNo}.png',
      );
    } catch (e) {
      _toast('分享图片失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareText() async {
    try {
      await ReceiptService.shareAsText(bill: widget.bill, shop: _shop);
    } catch (e) {
      _toast('分享文字失败：$e');
    }
  }

  Future<void> _sharePdf() async {
    try {
      await ReceiptService.shareAsPdf(bill: widget.bill, shop: _shop);
    } catch (e) {
      _toast('导出 PDF 失败：$e');
    }
  }

  Future<void> _print() async {
    try {
      await ReceiptService.printPdf(bill: widget.bill, shop: _shop);
    } catch (e) {
      _toast('打印失败：$e');
    }
  }

  void _showQr() {
    final content = ReceiptService.buildTextReceipt(
      bill: widget.bill,
      shop: _shop,
    );
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('单据二维码'),
        content: SizedBox(
          width: 240,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              QrImageView(data: content, size: 220),
              const SizedBox(height: 8),
              const Text(
                '客户扫码可查看单据全文',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: content));
              Navigator.pop(context);
              _toast('单据内容已复制');
            },
            child: const Text('复制文字'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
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
      _toast('作废失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.bill;
    final voided = b.status == 'void';
    return Scaffold(
      appBar: AppBar(
        title: Text(b.billNo),
        actions: [
          if (!voided)
            IconButton(
              tooltip: '作废',
              icon: const Icon(Icons.block),
              onPressed: _void,
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: RepaintBoundary(
                  key: ReceiptService.captureKey,
                  child: Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(8),
                    child: ReceiptView(bill: b, shop: _shop),
                  ),
                ),
              ),
            ),
          ),
          if (!voided) _shareBar(),
        ],
      ),
    );
  }

  Widget _shareBar() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border(top: BorderSide(color: Colors.grey.shade300)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _action(Icons.image_outlined, '图片', _shareImage),
            _action(Icons.text_snippet_outlined, '文字', _shareText),
            _action(Icons.picture_as_pdf_outlined, 'PDF', _sharePdf),
            _action(Icons.print_outlined, '打印', _print),
            _action(Icons.qr_code_2, '二维码', _showQr),
          ],
        ),
      ),
    );
  }

  Widget _action(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: _busy ? null : onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }
}
