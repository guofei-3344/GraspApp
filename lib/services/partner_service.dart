import '../models/partner.dart';
import 'local_db.dart';

/// 往来单位（供应商 / 客户）—— 本地版
class PartnerService {
  static Future<List<Partner>> list(String shopId, {String? type}) async {
    var rows = LocalDb.I.rows('partners').where((r) {
      if ((r['shop_id'] ?? LocalDb.defaultShopId) != shopId) return false;
      if (r['is_active'] == false) return false;
      if (type != null && r['type'] != type) return false;
      return true;
    }).toList();
    rows.sort(
        (a, b) => (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString()));
    return rows.map((e) => Partner.fromMap(Map<String, dynamic>.from(e))).toList();
  }

  static Future<Partner> create(String shopId, Partner p) async {
    final row = await LocalDb.I.insert('partners', p.toInsert(shopId));
    return Partner.fromMap(row);
  }

  static Future<void> update(String id, Map<String, dynamic> data) async {
    await LocalDb.I.update('partners', id, data);
  }

  static Future<void> remove(String id) async {
    await LocalDb.I.delete('partners', id);
  }

  /// 汇总每个客户（按 partner_id）的销售额 / 退货金额 / 尚欠款
  /// 返回：{partnerId: {'sale': 销售总额, 'return': 退货总额, 'paid': 已收, 'debt': 尚欠}}
  static Map<String, Map<String, double>> statsByPartner() {
    final out = <String, Map<String, double>>{};
    for (final r in LocalDb.I.rows('bills')) {
      if (r['status'] == 'void') continue;
      final pid = (r['partner_id'] ?? '').toString();
      if (pid.isEmpty) continue;
      final t = (r['type'] ?? '').toString();
      final total = (r['total_amount'] as num?)?.toDouble() ?? 0;
      final paid = (r['paid_amount'] as num?)?.toDouble() ?? 0;
      final m = out.putIfAbsent(pid, () => {
        'sale': 0,
        'return': 0,
        'paid': 0,
        'debt': 0,
        'net': 0,
        'count': 0,
        'last': 0,
      });
      // 进货频率：按有效单据张数计
      m['count'] = (m['count'] ?? 0) + 1;
      final ts = (r['created_at'] ?? '').toString();
      if (ts.isNotEmpty) {
        final dt = DateTime.tryParse(ts);
        if (dt != null) {
          final v = dt.millisecondsSinceEpoch.toDouble();
          if (v > (m['last'] ?? 0)) m['last'] = v;
        }
      }
      if (t == 'sale') {
        m['sale'] = m['sale']! + total;
        m['paid'] = m['paid']! + paid;
      } else if (t == 'return') {
        m['return'] = m['return']! + total;
      }
    }
    // 净销售货款 = 销售总额 - 退货金额；欠款也按净额口径重算
    for (final e in out.entries) {
      final m = e.value;
      final net = (m['sale'] ?? 0) - (m['return'] ?? 0);
      m['net'] = net;
      final un = net - (m['paid'] ?? 0);
      m['debt'] = un > 0.001 ? un : 0;
    }
    return out;
  }
}
