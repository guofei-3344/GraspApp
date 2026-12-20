import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../models/bill.dart';

/// 小票渲染组件：截图分享用，也可以直接当预览页显示
class ReceiptView extends StatelessWidget {
  final Bill bill;
  final Map<String, dynamic> shop;
  final String? qrContent; // 不为空则显示二维码

  const ReceiptView({
    super.key,
    required this.bill,
    required this.shop,
    this.qrContent,
  });

  static final _money = NumberFormat('#,##0.00');

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF1A1A1A);
    const grey = Color(0xFF777777);
    final shopName = shop['name']?.toString() ?? '本店';
    final phone = shop['phone']?.toString() ?? '';
    final addr = shop['address']?.toString() ?? '';
    final footer = shop['footer_text']?.toString() ?? '谢谢惠顾，欢迎再次光临';

    return Container(
      width: 340,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 店名
          Text(
            shopName,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.bold,
              color: ink,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            bill.typeLabel,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: grey, letterSpacing: 4),
          ),
          const SizedBox(height: 10),
          _dash(),

          _kv('单号', bill.billNo),
          _kv('日期', DateFormat('yyyy-MM-dd HH:mm').format(bill.createdAt.toLocal())),
          if (bill.partnerName != null && bill.partnerName!.isNotEmpty)
            _kv('客户', bill.partnerName!),

          _dash(),

          // 明细表头
          Row(
            children: const [
              Expanded(flex: 5, child: Text('商品', style: TextStyle(fontSize: 11, color: grey))),
              Expanded(flex: 2, child: Text('数量', textAlign: TextAlign.right, style: TextStyle(fontSize: 11, color: grey))),
              Expanded(flex: 3, child: Text('金额', textAlign: TextAlign.right, style: TextStyle(fontSize: 11, color: grey))),
            ],
          ),
          const SizedBox(height: 6),

          ...bill.items.map((it) {
            final name = it.spec != null && it.spec!.isNotEmpty
                ? '${it.productName} ${it.spec}'
                : it.productName;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      style: const TextStyle(fontSize: 13, color: ink, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: Text('¥${_money.format(it.price)} / ${it.unit}',
                            style: const TextStyle(fontSize: 11, color: grey)),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(_fmtQty(it.qty),
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 12, color: ink)),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text('¥${_money.format(it.amount)}',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 12, color: ink)),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),

          _dash(),
          _kv('合计', '¥${_money.format(bill.totalAmount)}', bold: true, big: true),
          _kv('已付', '¥${_money.format(bill.paidAmount)}'),
          if (bill.unpaid > 0)
            _kv('欠款', '¥${_money.format(bill.unpaid)}', highlight: true),
          if (bill.remark != null && bill.remark!.isNotEmpty) _kv('备注', bill.remark!),

          _dash(),

          if (phone.isNotEmpty) _center('电话：$phone'),
          if (addr.isNotEmpty) _center('地址：$addr'),

          if (qrContent != null && qrContent!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Center(
              child: QrImageView(
                data: qrContent!,
                size: 88,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 6),
          ],

          const SizedBox(height: 8),
          _center(footer, bold: true),
        ],
      ),
    );
  }

  Widget _dash() => const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text('· · · · · · · · · · · · · · · · · · · · · · · · · · · · · ·',
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: TextStyle(fontSize: 10, color: Color(0xFFBBBBBB), letterSpacing: 1)),
      );

  Widget _kv(String k, String v,
      {bool bold = false, bool big = false, bool highlight = false}) {
    final style = TextStyle(
      fontSize: big ? 16 : 12,
      fontWeight: bold ? FontWeight.bold : FontWeight.normal,
      color: highlight ? const Color(0xFFD32F2F) : const Color(0xFF1A1A1A),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(k, style: style.copyWith(color: bold ? style.color : const Color(0xFF777777))),
          Expanded(child: Text(v, textAlign: TextAlign.right, style: style)),
        ],
      ),
    );
  }

  Widget _center(String t, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Text(
          t,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            color: const Color(0xFF555555),
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      );

  static String _fmtQty(double q) {
    if (q == q.roundToDouble()) return q.toInt().toString();
    return q.toString();
  }
}
