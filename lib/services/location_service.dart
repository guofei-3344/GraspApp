import 'package:flutter/services.dart';

/// 地图定位服务（走原生通道 com.grasp.lite/share）
/// 能力：系统地图选点 / 打开地图查看导航 / 坐标反查中文地址
class LocationService {
  static const MethodChannel _mch = MethodChannel('com.grasp.lite/share');

  /// 打开内置地图选点页（高德 SDK），拖地图选点，返回 [lat, lng]；取消返回 null
  static Future<List<double>?> pickLocation(
      {double? lat, double? lng, String? addr}) async {
    try {
      final r = await _mch.invokeMethod('pickLocation', <String, dynamic>{
        'lat': lat == null ? '' : lat.toString(),
        'lng': lng == null ? '' : lng.toString(),
        'addr': addr == null ? '' : addr.trim(),
      });
      return _parse(r);
    } catch (_) {
      return null;
    }
  }

  /// 打开地图看自己的实时位置（图钉对准当前位置，不选点、不返回坐标）
  static Future<bool> openSelfMap() async {
    try {
      final r = await _mch.invokeMethod('openSelfMap');
      return r == true;
    } catch (_) {
      return false;
    }
  }
  /// 打开地图显示某坐标；mode == 'nav' 时直接进入导航
  static Future<bool> openGeo(double lat, double lng,
      {String mode = 'view'}) async {
    try {
      final r = await _mch.invokeMethod('openGeo', <String, dynamic>{
        'lat': lat.toString(),
        'lng': lng.toString(),
        'mode': mode,
      });
      return r == true;
    } catch (_) {
      return false;
    }
  }

  /// 坐标 → 中文地址（免 key，BigDataCloud）；失败返回 null
  static Future<String?> reverseGeocode(double lat, double lng) async {
    try {
      final r = await _mch.invokeMethod('reverseGeocode', <String, dynamic>{
        'lat': lat.toString(),
        'lng': lng.toString(),
      });
      final s = (r as String?)?.trim();
      if (s == null || s.isEmpty) return null;
      return s;
    } catch (_) {
      return null;
    }
  }

  /// 地址输入提示（高德 Web 服务）：返回 [{name,addr,lat,lng}]
  static Future<List<Map<String, String>>> inputTips(String keywords,
      {String city = ''}) async {
    final out = <Map<String, String>>[];
    final kw = keywords.trim();
    if (kw.isEmpty) return out;
    try {
      final r = await _mch.invokeMethod('inputTips', <String, dynamic>{
        'keywords': kw,
        'city': city,
      });
      if (r is List) {
        for (final e in r) {
          if (e is Map) {
            out.add(<String, String>{
              'name': '${e['name'] ?? ''}',
              'addr': '${e['addr'] ?? ''}',
              'lat': '${e['lat'] ?? ''}',
              'lng': '${e['lng'] ?? ''}',
            });
          }
        }
      }
    } catch (_) {}
    return out;
  }
  static List<double>? _parse(dynamic r) {
    if (r is Map) {
      final la = r['lat'];
      final ln = r['lng'];
      final lat = la is num ? la.toDouble() : double.tryParse('$la');
      final lng = ln is num ? ln.toDouble() : double.tryParse('$ln');
      if (lat != null && lng != null) return [lat, lng];
    }
    return null;
  }
}