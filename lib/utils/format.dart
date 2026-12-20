import 'package:intl/intl.dart';

class Fmt {
  static final _money = NumberFormat('#,##0.00');
  static final _moneyShort = NumberFormat('#,##0.##');

  /// 金额：1234.5 -> 1,234.50
  static String money(num v) => _money.format(v);

  /// 金额（省略无意义小数）：1234.0 -> 1,234
  static String moneyShort(num v) => _moneyShort.format(v);

  /// 数量：3.0 -> 3
  static String qty(num v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toString();
  }

  static String date(DateTime? d) =>
      d == null ? '' : DateFormat('yyyy-MM-dd').format(d);

  static String dateTime(DateTime? d) =>
      d == null ? '' : DateFormat('yyyy-MM-dd HH:mm').format(d);

  static String day(DateTime d) => DateFormat('MM-dd').format(d);
  /// shi:fen
  static String hm(DateTime d) => DateFormat('HH:mm').format(d);

  static double toD(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  static DateTime? toDate(dynamic v) {
    if (v == null) return null;
    return DateTime.tryParse(v.toString())?.toLocal();
  }
}
