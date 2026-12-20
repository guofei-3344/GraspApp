import 'package:flutter/material.dart';
import '../models/product.dart';

/// 保质期到期计算/展示工具
class ExpUtil {
  /// 剩余天数：到期日 - 今天（按自然日）
  static int? daysLeft(DateTime? exp) {
    if (exp == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final e = DateTime(exp.year, exp.month, exp.day);
    return e.difference(today).inDays;
  }

  /// 颜色档：>548 不显示（返回 null）；183-548 黄；0-182 橙；<0 红
  static Color? colorOf(int? days) {
    if (days == null) return null;
    if (days > 548) return null;
    if (days >= 183) return const Color(0xFFCA8A04);
    if (days >= 0) return const Color(0xFFEA580C);
    return const Color(0xFFDC2626);
  }

  /// 是否需要在界面显示（<=548 天）
  static bool show(int? days) => days != null && days <= 548;

  /// 文案：还剩 N 天 / 今天到期 / 已过期 N 天
  static String text(int days) {
    if (days > 0) return '还剩 $days 天';
    if (days == 0) return '今天到期';
    return '已过期 ${-days} 天';
  }

  /// 商品级：取该商品最紧急（最小剩余天数）的到期天数
  static int? soonestDays(Product p) => daysLeft(soonestExpire(p));

  /// 商品级：取该商品最紧急（剩余天数最小）的那条到期日
  static DateTime? soonestExpire(Product p) {
    DateTime? bestE;
    int? bestD;
    final keys = <String?>[null, ...p.specDates.keys, ...p.specExpire.keys];
    for (final k in keys) {
      final e = p.expireOf(k);
      final d = daysLeft(e);
      if (e == null || d == null) continue;
      if (bestD == null || d < bestD) {
        bestD = d;
        bestE = e;
      }
    }
    return bestE;
  }
}
