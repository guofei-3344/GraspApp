
class BillItem {
  final String? id;
  final String billId;
  final String productId;
  final String productName;
  final String? spec;
  final String unit;
  final double qty;
  final double price;
  /// 是否为赠品行（0 元、随主商品出库，详情页合并到主行显示）
  final bool isGift;
  BillItem({
    this.id,
    required this.billId,
    required this.productId,
    required this.productName,
    this.spec,
    this.unit = '个',
    required this.qty,
    required this.price,
    this.isGift = false,
  });

  double get amount => qty * price;

  factory BillItem.fromMap(Map<String, dynamic> m) {
    final p = m['products'] as Map<String, dynamic>?;
    return BillItem(
      id: m['id'] as String?,
      billId: m['bill_id'] as String,
      productId: m['product_id'] as String,
      productName: (p?['name'] as String?) ?? '',
      spec: (m["spec_label"] as String?)?.isNotEmpty == true
          ? m["spec_label"] as String?
          : p?["spec"] as String?,
      unit: (p?['unit'] as String?) ?? '个',
      qty: (m['qty'] as num?)?.toDouble() ?? 0,
      price: (m['price'] as num?)?.toDouble() ?? 0,
      isGift: m['is_gift'] == true || m['is_gift'] == 1,
    );
  }

  Map<String, dynamic> toInsert() => {
        'bill_id': billId,
        'product_id': productId,
        'qty': qty,
        'price': price,
        'amount': amount,
        'spec_label': spec,
        'is_gift': isGift,
      };
}

class Bill {
  final String id;
  final String shopId;
  final String billNo;
  final String type; // purchase / sale
  final String? partnerId;
  final String? partnerName;
  final String? partnerPhone;
  final double totalAmount;
  final double paidAmount;
  final String status;
  final String? remark;
  final DateTime createdAt;
  final List<BillItem> items;

  Bill({
    required this.id,
    required this.shopId,
    required this.billNo,
    required this.type,
    this.partnerId,
    this.partnerName,
    this.partnerPhone,
    this.totalAmount = 0,
    this.paidAmount = 0,
    this.status = 'done',
    this.remark,
    required this.createdAt,
    this.items = const [],
  });

  bool get isReturn => type == 'return';
  /// 退货单是把货退回来、钱退给客户，不产生客户欠款；只有销售/采购单才有欠款。
  double get unpaid => isReturn ? 0 : (totalAmount - paidAmount);
  bool get isSale => type == 'sale';
  String get typeLabel => isSale ? '销售单' : (isReturn ? '退货单' : '采购单');

  factory Bill.fromMap(Map<String, dynamic> m) => Bill(
        id: m['id'] as String,
        shopId: m['shop_id'] as String,
        billNo: m['bill_no'] as String,
        type: m['type'] as String,
        partnerId: m['partner_id'] as String?,
        partnerName: (m['partners'] as Map<String, dynamic>?)?['name'] as String?,
        partnerPhone: (m['partners'] as Map<String, dynamic>?)?['phone'] as String?,
        totalAmount: (m['total_amount'] as num?)?.toDouble() ?? 0,
        paidAmount: (m['paid_amount'] as num?)?.toDouble() ?? 0,
        status: (m['status'] as String?) ?? 'done',
        remark: m['remark'] as String?,
        createdAt: DateTime.parse(m['created_at'].toString()),
        items: (m['bill_items'] as List<dynamic>?)
                ?.map((e) => BillItem.fromMap(e as Map<String, dynamic>))
                .toList() ??
            const [],
      );
}
