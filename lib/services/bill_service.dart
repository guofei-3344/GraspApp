import '../models/bill.dart';
import 'local_db.dart';

/// 单据服务（本地版，接口与原云端版完全一致）
class BillService {
  /// 生成单号：XS/PU + 年月日 + 3位流水
  static Future<String> genBillNo(String shopId, String type) async {
    final prefix = type == 'sale' ? 'XS' : (type == 'return' ? 'TH' : 'PU');
    final now = DateTime.now();
    final dateStr =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    var maxSeq = 0;
    for (final r in LocalDb.I.rows('bills')) {
      if ((r['shop_id'] ?? LocalDb.defaultShopId) != shopId) continue;
      if (r['type'] != type) continue;
      final no = (r['bill_no'] ?? '').toString();
      final head = '$prefix$dateStr';
      if (no.startsWith(head) && no.length > head.length) {
        final n = int.tryParse(no.substring(head.length));
        if (n != null && n > maxSeq) maxSeq = n;
      }
    }
    final seq = (maxSeq + 1).toString().padLeft(3, '0');
    return '$prefix$dateStr$seq';
  }

  /// 创建单据（含明细），并逐条更新库存与流水
  static Future<Bill> createBill({
    required String shopId,
    required String type,
    String? partnerId,
    required double paidAmount,
    String? remark,
    required List<BillItem> items,
  }) async {
    final total = items.fold<double>(0, (s, i) => s + i.amount);
    final billNo = await genBillNo(shopId, type);

    final billRow = await LocalDb.I.insert('bills', {
      'shop_id': shopId,
      'bill_no': billNo,
      'type': type,
      'partner_id': partnerId,
      'total_amount': total,
      'paid_amount': paidAmount,
      'status': 'done',
      'remark': remark,
      'created_by': 'local-user',
      'bill_date': LocalDb.nowIso(),
    });
    final billId = billRow['id'] as String;
    // 原子化写入：先在内存里构造好全部明细，再一次性挂到子表，最后统一落盘。
    // 旧实现每条明细都 insert + _save()，会产生「主表已存、明细未存」的中间快照；
    // 该快照一旦被推到云端，下次启动 pullFromCloud 就会用它覆盖本地，明细永久丢失。
    final rows = <Map<String, dynamic>>[];
    for (final i in items) {
      rows.add(<String, dynamic>{
        'id': LocalDb.newId(),
        'shop_id': shopId,
        'bill_id': billId,
        'product_id': i.productId,
        'product_name': i.productName,
        'unit': i.unit,
        'qty': i.qty,
        'price': i.price,
        'amount': i.amount,
        'spec_label': i.spec,
        'is_gift': i.isGift,
        'created_at': LocalDb.nowIso(),
      });
    }
    LocalDb.I.addRows('bill_items', rows);
    for (final i in items) {
      LocalDb.I.applyStockDeltaSync(
        productId: i.productId,
        billType: type,
        qty: i.qty,
        billId: billId,
        spec: i.spec,
      );
    }
    await LocalDb.I.save();
    return await getBill(billId);
  }

  /// 把 partners / products 的嵌套对象拼进单据行，供 Bill.fromMap 使用
  static Map<String, dynamic> _hydrate(Map<String, dynamic> bill,
      {bool withItems = true}) {
    final out = Map<String, dynamic>.from(bill);

    final pid = out['partner_id'];
    if (pid != null) {
      final p = LocalDb.I.findById('partners', pid.toString());
      if (p != null) {
        out['partners'] = {'name': p['name'], 'phone': p['phone']};
      }
    }

    if (withItems) {
      final items = LocalDb.I
          .rows('bill_items')
          .where((r) => r['bill_id'] == out['id'])
          .map((r) {
        final item = Map<String, dynamic>.from(r);
        final prod = LocalDb.I.findById('products', (r['product_id'] ?? '').toString());
        if (prod != null) {
          item['products'] = {
            'name': prod['name'],
            'spec': prod['spec'],
            'unit': prod['unit'],
          };
        }
        return item;
      }).toList();
      out['bill_items'] = items;
    }
    return out;
  }

  /// 查询某客户的历史购买记录（不区分能否退货，只统计买过的商品）。
  /// 返回 product_id -> {'qty': 累计购买数量, 'times': 购买次数(单据数), 'last': 最近一次购买时间}
  static Future<Map<String, Map<String, dynamic>>> purchaseHistoryOfPartner(
      String shopId, String partnerId) async {
    final p = partnerId.trim();
    if (p.isEmpty) return <String, Map<String, dynamic>>{};
    final bills = LocalDb.I.rows('bills').where((r) {
      if ((r['shop_id'] ?? LocalDb.defaultShopId) != shopId) return false;
      if ((r['partner_id'] ?? '').toString() != p) return false;
      return (r['type'] ?? '').toString() == 'sale';
    }).toList();
    if (bills.isEmpty) return <String, Map<String, dynamic>>{};
    final billCreated = <String, String>{};
    for (final b in bills) {
      billCreated[(b['id'] ?? '').toString()] =
          (b['created_at'] ?? '').toString();
    }
    final perBill = <String, Set<String>>{};
    final out = <String, Map<String, dynamic>>{};
    for (final it in LocalDb.I.rows('bill_items')) {
      final bid = (it['bill_id'] ?? '').toString();
      if (!billCreated.containsKey(bid)) continue;
      final pid = (it['product_id'] ?? '').toString();
      if (pid.isEmpty) continue;
      final qty = LocalDb.toD(it['qty']);
      final cur = out.putIfAbsent(pid, () => {
        'qty': 0.0,
        'times': 0,
        'last': '',
        'first_price': 0.0,
        'first_at': '',
      });
      cur['qty'] = (cur['qty'] as double) + qty;
      perBill.putIfAbsent(pid, () => <String>{}).add(bid);
      final c = billCreated[bid] ?? '';
      if (c.compareTo(cur['last'] as String) > 0) cur['last'] = c;
      // 记录最早一次购买的成交单价：以后该客户买这个商品就锁定这个价
      final price = LocalDb.toD(it['price']);
      if (price > 0 && (cur['first_at'] as String).isEmpty ||
          (price > 0 && c.compareTo(cur['first_at'] as String) < 0)) {
        cur['first_at'] = c;
        cur['first_price'] = price;
      }
    }
    out.forEach((pid, v) {
      v['times'] = perBill[pid]?.length ?? 0;
    });
    out.removeWhere((pid, v) => (v['qty'] as double) <= 0);
    return out;
  }

  /// 查询某客户每个商品「第一次购买时的成交单价」。
  /// 返回 product_id -> 单价
  static Future<Map<String, double>> firstPricesOfPartner(
      String shopId, String partnerId) async {
    final hist = await purchaseHistoryOfPartner(shopId, partnerId);
    final out = <String, double>{};
    hist.forEach((pid, v) {
      final fp = (v['first_price'] ?? 0) as num;
      if (fp > 0) out[pid] = fp.toDouble();
    });
    return out;
  }

  /// 查询某客户「销售过且还能退」的商品。
  /// 返回 product_id -> {'qty': 已销数量(不含赠品), 'returned': 已退数量,
  ///                     'remain': 可退数量, 'giftQty': 赠品数量, 'giftRemain': 赠品可退数量}
  /// 注：赠品（is_gift=true）单独统计，不混入有价商品的 qty/remain，
  /// 这样退货时可以「先把赠品扣掉」再算退款金额。
  static Future<Map<String, Map<String, double>>> soldItemsOfPartner(
      String shopId, String partnerId) async {
    final p = partnerId.trim();
    if (p.isEmpty) return <String, Map<String, double>>{};
    final bills = LocalDb.I.rows('bills').where((r) {
      if ((r['shop_id'] ?? LocalDb.defaultShopId) != shopId) return false;
      if ((r['partner_id'] ?? '').toString() != p) return false;
            final t = (r['type'] ?? '').toString();
      return t == 'sale' || t == 'return';
    }).toList();
    if (bills.isEmpty) return <String, Map<String, double>>{};
    final billType = <String, String>{};
    for (final b in bills) {
      billType[(b['id'] ?? '').toString()] = (b['type'] ?? '').toString();
    }
    final out = <String, Map<String, double>>{};
    for (final it in LocalDb.I.rows('bill_items')) {
      final bid = (it['bill_id'] ?? '').toString();
      final t = billType[bid];
      if (t == null) continue;
      final pid = (it['product_id'] ?? '').toString();
      if (pid.isEmpty) continue;
      final qty = LocalDb.toD(it['qty']);
      final isGift = it['is_gift'] == true || it['is_gift'] == 1;
      final cur = out.putIfAbsent(pid, () => {
            'qty': 0.0,
            'returned': 0.0,
            'remain': 0.0,
            'giftQty': 0.0,
            'giftRemain': 0.0,
          });
      if (t == 'sale') {
        // 销售单：赠品行单独累计，不占用有价可退量
        if (isGift) {
          cur['giftQty'] = cur['giftQty']! + qty;
        } else {
          cur['qty'] = cur['qty']! + qty;
        }
      } else {
        if (isGift) {
          cur['giftQty'] = cur['giftQty']! - qty;
        } else {
          cur['returned'] = cur['returned']! + qty;
        }
      }
    }
    out.removeWhere((pid, v) => v['qty']! <= 0 && v['giftQty']! <= 0);
    for (final v in out.values) {
      final remain = v['qty']! - v['returned']!;
      v['remain'] = remain < 0 ? 0.0 : remain;
      final gr = v['giftQty']!;
      v['giftRemain'] = gr < 0 ? 0.0 : gr;
    }
    out.removeWhere(
        (pid, v) => v['remain']! <= 0.0001 && v['giftRemain']! <= 0.0001);
    return out;
  }

  /// 单据列表（带客户名 + 明细）
  static Future<List<Bill>> list(String shopId,
      {String? type, DateTime? from, DateTime? to, int limit = 100}) async {
    final fromIso = from?.toIso8601String();
    final toIso = to?.toIso8601String();

    var rows = LocalDb.I.rows('bills').where((r) {
      if ((r['shop_id'] ?? LocalDb.defaultShopId) != shopId) return false;
      if (type != null && r['type'] != type) return false;
      final c = (r['created_at'] ?? '').toString();
      if (fromIso != null && c.compareTo(fromIso) < 0) return false;
      if (toIso != null && c.compareTo(toIso) > 0) return false;
      return true;
    }).toList();

    rows.sort((a, b) =>
        (b['created_at'] ?? '').toString().compareTo((a['created_at'] ?? '').toString()));
    if (rows.length > limit) rows = rows.sublist(0, limit);

    return rows
        .map((e) => Bill.fromMap(_hydrate(Map<String, dynamic>.from(e))))
        .toList();
  }

  static Future<Bill> getBill(String id) async {
    final row = LocalDb.I.findById('bills', id);
    if (row == null) throw Exception('单据不存在');
    return Bill.fromMap(_hydrate(Map<String, dynamic>.from(row)));
  }

  /// 回滚单据库存并删明细
  static Future<void> _revertStock(Map<String, dynamic> bill) async {
    final bid = bill['id'].toString();
    final btype = (bill['type'] ?? 'sale').toString();
    final items =
        LocalDb.I.rows('bill_items').where((r) => r['bill_id'] == bid).toList();
    for (final it in items) {
      final qty = LocalDb.toD(it['qty']);
      final pid = (it['product_id'] ?? '').toString();
      final prod = LocalDb.I.findById('products', pid);
      if (prod == null) continue;
      final spec = (it['spec_label'] ?? '').toString().trim();
      final revertDelta = LocalDb.deltaFor(btype, qty, revert: true);
      final specMap = <String, double>{};
      final rawSpec = prod['spec_stocks'];
      if (rawSpec is Map) {
        rawSpec.forEach((k, v) {
          final kk = k.toString().trim();
          if (kk.isNotEmpty) specMap[kk] = LocalDb.toD(v);
        });
      } else if (rawSpec is String && rawSpec.trim().isNotEmpty) {
        for (final part in rawSpec.split(RegExp(r'[|,]'))) {
          final ci = part.lastIndexOf(':');
          if (ci <= 0) continue;
          final kk = part.substring(0, ci).trim();
          if (kk.isNotEmpty) specMap[kk] = LocalDb.toD(part.substring(ci + 1).trim());
        }
      }
      double before;
      if (spec.isNotEmpty) {
        before = specMap[spec] ?? 0;
        specMap[spec] = before + revertDelta;
        prod['spec_stocks'] = specMap;
        double sum = 0;
        for (final v in specMap.values) {
          sum += v;
        }
        prod['stock'] = sum;
      } else {
        before = LocalDb.toD(prod['stock']);
        prod['stock'] = before + revertDelta;
      }
      final after = (spec.isNotEmpty && specMap.isNotEmpty)
          ? (specMap[spec] ?? LocalDb.toD(prod['stock']))
          : LocalDb.toD(prod['stock']);
      prod['updated_at'] = LocalDb.nowIso();
      await LocalDb.I.insert('stock_logs', {
        'shop_id': prod['shop_id'] ?? LocalDb.defaultShopId,
        'product_id': pid,
        'bill_id': bid,
        'spec': spec.isEmpty ? null : spec,
        'change_qty': revertDelta,
        'stock_after': after,
        'note': '单据作废回滚',
        'created_by': 'local-user',
      });
    }
    await LocalDb.I.deleteWhere('bill_items', (r) => r['bill_id'] == bid);
  }

  /// 作废单据（先回滚库存，再标记作废）
  static Future<void> voidBill(String id) async {
    final row = LocalDb.I.findById('bills', id);
    if (row == null) return;
    await _revertStock(row);
    // 单据 + 明细 同步从云端真实删除，保证重登/换机/重装都不会复活
    await LocalDb.I.markCloudDeleted('bills', id);
    final itemIds = LocalDb.I
        .rows('bill_items')
        .where((r) => r['bill_id'] == id)
        .map((r) => (r['id'] ?? '').toString())
        .where((e) => e.isNotEmpty)
        .toList();
    for (final iid in itemIds) {
      await LocalDb.I.markCloudDeleted('bill_items', iid);
    }
    await LocalDb.I.delete('bills', id);
  }

  /// 标记货款已结清：把已收金额补到单据总额，状态置为已收清。
  static Future<void> settleBill(String id) async {
    final row = LocalDb.I.findById('bills', id);
    if (row == null) return;
    final total = (row['total_amount'] as num?)?.toDouble() ?? 0;
    await LocalDb.I.update('bills', id, {
      'paid_amount': total,
      'status': 'done',
    });
  }

  static Future<void> deleteBill(String id) async {
    final row = LocalDb.I.findById('bills', id);
    if (row != null && row['status'] != 'void') {
      await _revertStock(row);
    }
    // 单据 + 明细 同步从云端真实删除
    await LocalDb.I.markCloudDeleted('bills', id);
    final itemIds = LocalDb.I
        .rows('bill_items')
        .where((r) => r['bill_id'] == id)
        .map((r) => (r['id'] ?? '').toString())
        .where((e) => e.isNotEmpty)
        .toList();
    for (final iid in itemIds) {
      await LocalDb.I.markCloudDeleted('bill_items', iid);
    }
    await LocalDb.I.deleteWhere('bill_items', (r) => r['bill_id'] == id);
    await LocalDb.I.delete('bills', id);
  }
}