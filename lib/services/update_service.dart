import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// 在线更新：检查云端是否有新版 APK，下载并拉起系统安装界面
class UpdateService {
  UpdateService._();
  static final UpdateService I = UpdateService._();

  static const String _base =
      'https://pbcmvrziaiiqezxgcttm.supabase.co/storage/v1/object';
  static const String _pubKey =
      'sb_publishable_uOfqU3upYAAvy_HTu4Q1fw_VfyX4acS';

  /// 云端版本信息文件：apk/version.json
  String get versionUrl {
    final t = DateTime.now().millisecondsSinceEpoch.toString();
    return '$_base/public/images/apk/version.json?t=' + t;
  }

  final MethodChannel _ch = const MethodChannel('com.grasp.lite/share');

  /// 本机当前版本号
  Future<String> currentVersion() async {
    try {
      final v = await _ch.invokeMethod<String>('appVersion');
      return v ?? '0.0.0';
    } catch (_) {
      return '0.0.0';
    }
  }

  /// 读取云端版本信息，失败返回 null
  Future<Map<String, dynamic>?> remoteInfo() async {
    HttpClient? c;
    try {
      c = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      final req = await c.getUrl(Uri.parse(versionUrl));
      req.headers.set('apikey', _pubKey);
      req.headers.set('Cache-Control', 'no-cache');
      final resp = await req.close();
      if (resp.statusCode != 200) return null;
      final text = await resp.transform(utf8.decoder).join();
      final m = jsonDecode(text);
      if (m is Map<String, dynamic>) return m;
      return null;
    } catch (_) {
      return null;
    } finally {
      c?.close(force: true);
    }
  }

  /// 比较版本号，remote 比 local 新返回 true
  static bool isNewer(String remote, String local) {
    List<int> p(String s) => s
        .split(RegExp(r'[^0-9]'))
        .where((e) => e.isNotEmpty)
        .map((e) => int.tryParse(e) ?? 0)
        .toList();
    final a = p(remote);
    final b = p(local);
    final n = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < n; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x > y) return true;
      if (x < y) return false;
    }
    return false;
  }

  /// 下载并安装
  /// fen pi xia zai: baseUrl zhi xiang .../images/apk/part_gs_ , count=37
  /// 下载终结事件：原生端用 pct = -1 表示失败、pct = 100 表示完成
  Future<void> downloadParts(String baseUrl, int count, int totalSize,
      {bool autoInstall = true, String md5 = ''}) async {
    final done = Completer<void>();
    _doneSignal = done;
    try {
      await _ch.invokeMethod('downloadParts', {
        'baseUrl': baseUrl,
        'count': count,
        'totalSize': totalSize,
        'autoInstall': autoInstall,
        'md5': md5,
      });
      // 原生端会在后台线程继续下载，这里等真正的终结事件
      await done.future.timeout(const Duration(minutes: 20));
    } on TimeoutException {
      _doneSignal = null;
      throw '下载超时，请重试';
    } catch (_) {
      _doneSignal = null;
      rethrow;
    } finally {
      _doneSignal = null;
    }
  }

  Completer<void>? _doneSignal;
  Future<void> downloadAndInstall(String url, {bool autoInstall = true}) async {
    await _ch.invokeMethod('downloadAndInstall', {
      'url': url,
      'autoInstall': autoInstall,
    });
  }

  static const MethodChannel _upd = MethodChannel("com.grasp.lite/update");

  void onProgress(void Function(int pct, String msg) cb) {
    _upd.setMethodCallHandler((call) async {
      if (call.method == "progress") {
        final m = call.arguments as Map;
        final pct = (m["pct"] as int?) ?? -1;
        final msg = (m["msg"] as String?) ?? "";
        cb(pct, msg);
        // 终结事件：pct=-1 失败，pct=100 完成
        if (pct == -1 || pct == 100) {
          final d = _doneSignal;
          if (d != null && !d.isCompleted) d.complete();
        }
      }
      return null;
    });
  }

  Future<bool> canInstall() async {
    try {
      final r = await _ch.invokeMethod<bool>("canInstall");
      return r ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> requestInstallPermission() async {
    try {
      await _ch.invokeMethod("requestInstallPermission");
    } catch (_) {}
  }

  Future<String> installDownloaded() async {
    try {
      final r = await _ch.invokeMethod<String>("installDownloaded");
      return r ?? "";
    } catch (e) {
      return e.toString();
    }
  }
}
