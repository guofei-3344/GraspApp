import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// 云同步：用 Supabase REST 接口，把整份数据推到云端，或从云端拉取。
class CloudSync {
  CloudSync._();
  int _pullRetry = 0;
  static final CloudSync I = CloudSync._();

  static const String projectUrl = 'https://pbcmvrziaiiqezxgcttm.supabase.co';
  static const String publishableKey =
      'sb_publishable_uOfqU3upYAAvy_HTu4Q1fw_VfyX4acS'; 
  static const String rowId = 'shop-main';

  bool _pushing = false;
  Map<String, dynamic>? _pending;
  DateTime? _lastPullAt;
  DateTime? get lastPullAt => _lastPullAt;

  Map<String, String> get _headers => <String, String>{
        'apikey': publishableKey,
        'Authorization': 'Bearer $publishableKey',
        'Content-Type': 'application/json',
      };

  Uri get _tableUri => Uri.parse('$projectUrl/rest/v1/grasp_sync');

  Future<void> push(Map<String, dynamic> payload) async {
    // 若正在推送，把最新数据记为待推送，等当前推送结束后再补推一次。
    // 早期实现用 `if (_pushing) return;` 直接丢弃，导致「主表刚插入、明细还没插入」
    // 的那一版残缺快照被推到云端，下次启动 pullFromCloud 又用它覆盖本地，
    // 明细就被永久抹掉了。
    if (_pushing) {
      _pending = payload;
      return;
    }
    _pushing = true;
    try {
      var cur = payload;
      while (true) {
        await _doPush(cur);
        final next = _pending;
        if (next == null) break;
        _pending = null;
        cur = next;
      }
    } finally {
      _pushing = false;
    }
  }
  
  Future<void> _doPush(Map<String, dynamic> payload) async {
    final body = jsonEncode(<Map<String, dynamic>>[
      <String, dynamic>{
        'id': rowId,
        'shop_id': 'main',
        'data': payload,
        'device_id': _deviceTag,
      }
    ]);
    for (var attempt = 1; attempt <= 2; attempt++) {
      try {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 12);
        final req = await client.postUrl(_tableUri);
        _headers.forEach(req.headers.set);
        req.headers.set('Prefer', 'resolution=merge-duplicates,return=minimal');
        req.add(utf8.encode(body));
        final resp = await req.close().timeout(const Duration(seconds: 20));
        final code = resp.statusCode;
        final text = await resp.transform(utf8.decoder).join();
        client.close();
        if (code >= 200 && code < 300) {
          debugPrint('[CloudSync] push OK');
          return;
        }
        debugPrint('[CloudSync] push failed code=' + code.toString() + ' body=' + text);
        if (code == 401 || code == 403) return;
      } catch (e) {
        debugPrint('[CloudSync] push attempt ' + attempt.toString() + ' error: ' + e.toString());
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }
    debugPrint('[CloudSync] push gave up');
  }

  Future<Map<String, dynamic>?> pull() async {
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 12);
      final uri = Uri.parse('$projectUrl/rest/v1/grasp_sync?select=data&id=eq.$rowId');
      final req = await client.getUrl(uri);
      _headers.forEach(req.headers.set);
      final resp = await req.close().timeout(const Duration(seconds: 20));
      final code = resp.statusCode;
      final text = await resp.transform(utf8.decoder).join();
      client.close();
      if (code < 200 || code >= 300) {
        debugPrint('[CloudSync] pull failed code=' + code.toString() + ' body=' + text);
        return null;
      }
      final arr = jsonDecode(text);
      if (arr is! List || arr.isEmpty) {
        debugPrint('[CloudSync] pull: cloud empty');
        return null;
      }
      final row = arr.first;
      if (row is! Map) return null;
      final data = row['data'];
      _lastPullAt = DateTime.now();
      if (data is Map) {
        final out = <String, dynamic>{};
        data.forEach((k, v) => out[k.toString()] = v);
        debugPrint('[CloudSync] pull OK tables=' + out.length.toString());
        return out;
      }
      return null;
    } catch (e) {
      debugPrint('[CloudSync] pull error: ' + e.toString());
      return null;
    }
  }

  // ================= 行级同步（多机共用）=================
  // 每条记录一行，主键 (shop_id, tbl, row_id)，带 updated_at 与 deleted。
  // 多台手机各自只推自己改过的行，拉取时按 updated_at 逐行比新旧，
  // 避免「谁最后保存谁整份覆盖」导致别机图片/单据被抹掉。
  static const String rowsTable = 'grasp_rows';
  Uri get _rowsUri => Uri.parse('$projectUrl/rest/v1/' + rowsTable);

  /// 把一批行推到云端。rows 的每项形如：
  /// {tbl, row_id, data(Map), updated_at(ISO8601 字符串), deleted(bool)}
  Future<bool> pushRows(String shopId, List<Map<String, dynamic>> rows) async {
    if (rows.isEmpty) return true;
    final payload = <Map<String, dynamic>>[];
    for (final r in rows) {
      payload.add(<String, dynamic>{
        'shop_id': shopId,
        'tbl': r['tbl'],
        'row_id': r['row_id'],
        'data': r['data'],
        // 推送时刻即修改时刻：不能沿用 data 里的旧时间，
        // 否则本机拉回云端旧行再推回时会覆盖掉真正的新修改时间。
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'deleted': r['deleted'] ?? false,
      });
    }
    final body = jsonEncode(payload);
    for (var attempt = 1; attempt <= 2; attempt++) {
      try {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 12);
        final req = await client.postUrl(_rowsUri);
        _headers.forEach(req.headers.set);
        req.headers
            .set('Prefer', 'resolution=merge-duplicates,return=minimal');
        req.add(utf8.encode(body));
        final resp = await req.close().timeout(const Duration(seconds: 25));
        final code = resp.statusCode;
        final text = await resp.transform(utf8.decoder).join();
        client.close();
        if (code >= 200 && code < 300) {
          debugPrint('[CloudSync] pushRows OK n=' + payload.length.toString());
          return true;
        }
        debugPrint('[CloudSync] pushRows failed code=' +
            code.toString() +
            ' body=' +
            text);
        if (code == 401 || code == 403) return false;
      } catch (e) {
        debugPrint('[CloudSync] pushRows attempt ' +
            attempt.toString() +
            ' error: ' +
            e.toString());
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }
    debugPrint('[CloudSync] pushRows gave up');
    return false;
  }

  /// 拉取云端所有行（可按 updated_at 过滤增量）。返回 [tbl][row_id] = 行。
  Future<List<Map<String, dynamic>>?> pullRows(String shopId,
      {DateTime? since, int limit = 500}) async {
    final out = <Map<String, dynamic>>[];
    var offset = 0;
    var fails = 0;
    // 整个拉取过程共用一个 HttpClient，保持长连接，
    // 避免每一页都新建连接（慢网手机上新连接极易被中断）。
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30)
      ..idleTimeout = const Duration(seconds: 60);
    try {
      while (true) {
        try {
          final sb = StringBuffer('$projectUrl/rest/v1/' + rowsTable);
          sb.write('?select=tbl,row_id,data,updated_at,deleted');
          sb.write('&shop_id=eq.' + Uri.encodeComponent(shopId));
          if (since != null) {
            sb.write('&updated_at=gt.' +
                Uri.encodeComponent(since.toUtc().toIso8601String()));
          }
          sb.write('&order=updated_at.asc');
          sb.write('&limit=' + limit.toString());
          sb.write('&offset=' + offset.toString());
          final req = await client.getUrl(Uri.parse(sb.toString()));
          _headers.forEach(req.headers.set);
          // 数据量大时首包可能很慢，实测同一请求最长可到 11 秒以上，
          // 这里给足 90 秒，避免手机网络下被误判失败。
          final resp = await req.close().timeout(const Duration(seconds: 90));
          final code = resp.statusCode;
          final text = await resp.transform(utf8.decoder).join();
          if (code < 200 || code >= 300) {
            debugPrint('[CloudSync] pullRows failed code=' +
                code.toString() +
                ' body=' +
                text);
            return out.isEmpty ? null : out;
          }
          final arr = jsonDecode(text);
          if (arr is! List) return out.isEmpty ? null : out;
          for (final e in arr) {
            if (e is Map) out.add(Map<String, dynamic>.from(e));
          }
          fails = 0;
          if (arr.length < limit) break;
          offset += limit;
          if (offset > 200000) break;
        } catch (e) {
          debugPrint('[CloudSync] pullRows error: ' + e.toString());
          fails++;
          if (fails > 3) {
            // 已经拿到部分数据就先返回，让界面能用；
            // 完全没数据才返回 null，交给上层下次重试，
            // 绝不能当成「云端是空的」去覆盖本地。
            return out.isEmpty ? null : out;
          }
          debugPrint('[CloudSync] pullRows retry ' + fails.toString());
          await Future<void>.delayed(Duration(milliseconds: 1500 * fails));
          continue;
        }
      }
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
    _lastPullAt = DateTime.now();
    debugPrint('[CloudSync] pullRows OK n=' + out.length.toString());
    return out;
  }
  /// 只探一下云端有没有数据（拉 1 条，不翻页）。
  /// 返回 null = 网络失败（无法判断，绝不能当成空）；
  /// 返回 [] = 云端确实是空的；返回非空 = 云端有数据。
  Future<List<Map<String, dynamic>>?> peekRows(String shopId) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30);
    try {
      final url = '$projectUrl/rest/v1/' +
          rowsTable +
          '?select=tbl,row_id&shop_id=eq.' +
          Uri.encodeComponent(shopId) +
          '&limit=1';
      final req = await client.getUrl(Uri.parse(url));
      _headers.forEach(req.headers.set);
      final resp = await req.close().timeout(const Duration(seconds: 60));
      final text = await resp.transform(utf8.decoder).join();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        debugPrint('[CloudSync] peekRows code=' + resp.statusCode.toString());
        return null;
      }
      final arr = jsonDecode(text);
      if (arr is! List) return null;
      return arr
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (e) {
      debugPrint('[CloudSync] peekRows error: ' + e.toString());
      return null;
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }
  String get _deviceTag {
    try {
      return Platform.localHostname;
    } catch (_) {
      return 'device';
    }
  }
}
