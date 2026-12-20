import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'cloud_sync.dart';

/// 纯本地 JSON 数据库，替代 Supabase。
/// 数据保存在 App 私有目录 grasp_local_db.json，卸载 App 才会丢。
class LocalDb {
  LocalDb._();
  static final LocalDb I = LocalDb._();

  static const String defaultShopId = 'local-shop-0001';
  static const String shopName = '我的店铺';

  File? _file;
  bool _loaded = false;
  /// 云同步开关（初始化后开启）
  bool _syncEnabled = false;
  final Map<String, Map<String, dynamic>> _dirty = {};
  final Map<String, Map<String, dynamic>> _tomb = {};
  bool _rowsReady = false;
  bool _flushing = false;

  final Map<String, List<Map<String, dynamic>>> _tables = {
    'shops': [],
    'shop_members': [],
    'products': [],
    'partners': [],
    'bills': [],
    'bill_items': [],
    'stock_logs': [],
  };

  Future<void> init() async {
    if (_loaded) return;
    final dir = await getApplicationSupportDirectory();
    _file = File('${dir.path}/grasp_local_db.json');
    debugPrint('[LocalDb] file = ${_file!.path}');
    if (await _file!.exists()) {
      try {
        final raw = await _file!.readAsString();
        final data = jsonDecode(raw) as Map<String, dynamic>;
        // 遍历数据文件里的所有表（含 archive_items / archive_ui 等动态表），
        // 不能只遍历 _tables.keys，否则动态新表在重启后会丢失。
        for (final k in data.keys) {
          final v = data[k];
          if (v is List) {
            _tables[k] = v
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
          }
        }
        debugPrint('[LocalDb] loaded, products=${_tables['products']!.length}');
      } catch (e, s) {
        debugPrint('[LocalDb] load failed: $e\n$s');
      }
    }
    _loaded = true;
    await _ensureShop();
    await _ensureDemoProducts();
    // 本地数据补齐分规格库存（纯本地，很快）
    await _ensureSpecStocks();
    // 初始化完成，之后每次改动自动上传
    _syncEnabled = true;
    // 云端对齐放到后台跑：以前这里是 await pullFromCloud()，
    // 而 pullRows 每页 200 行、要拉 3 页，慢网下要等 10 秒以上，
    // 导致点开 App 后长时间停在启动画面。现在先让界面出来，
    // 云端数据回来后再补一次刷新。
    unawaited(syncAfterStartup());
  }

  /// 启动后台同步：先跟云端对齐一次，再通知界面刷新。
  /// 任何异常都不向外抛，保证不影响使用。
  Future<void> syncAfterStartup() async {
    try {
      final changed = await pullFromCloud();
      // 云端有变化时通知页面刷新（首页/列表监听这个 Stream）
      if (changed) _dataChanged.add(true);
    } catch (e, s) {
      debugPrint('[LocalDb] syncAfterStartup failed: $e\n$s');
    }
  }

  /// 手动/定时同步一次：先推本地未上传的改动，再拉云端。
  /// 任何异常都不向外抛；返回值表示本次是否拉到云端新数据。
  bool _syncing = false;
  Timer? _autoSyncTimer;
  bool _autoSyncStarted = false;
  Future<bool> syncNow() async {
    if (_syncing) return false;
    _syncing = true;
    try {
      // 先把本机尚未上传的改动发出去，避免被云端旧数据覆盖
      await _flushDirty();
      final changed = await pullFromCloud();
      if (changed) _dataChanged.add(true);
      return changed;
    } catch (e, s) {
      debugPrint('[LocalDb] syncNow failed: ' + e.toString());
      return false;
    } finally {
      _syncing = false;
    }
  }

  /// 下拉刷新用：同步一次云端后再让页面重读本地。
  /// 网络失败也不报错，页面照样刷新本地数据。
  Future<void> refreshFromCloud() async {
    await syncNow();
  }

  /// 开始每 30 秒自动同步一次（App 在前台时）。
  void startAutoSync({Duration interval = const Duration(seconds: 30)}) {
    if (_autoSyncStarted) return;
    _autoSyncStarted = true;
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer.periodic(interval, (_) {
      unawaited(syncNow());
    });
    debugPrint('[LocalDb] autoSync started, interval=' +
        interval.inSeconds.toString() +
        's');
  }

  void stopAutoSync() {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = null;
    _autoSyncStarted = false;
  }

  /// 云端拉取完成后，界面可以订阅这个流来刷新自己。
  final StreamController<bool> _dataChanged = StreamController<bool>.broadcast();
  Stream<bool> get dataChanged => _dataChanged.stream;

  /// 存量多规格商品补齐分规格库存：
  /// 老数据只有总库存 stock，没有 spec_stocks。这里按规格数量均分，
  /// 余数补给第一个规格，保证 sum(spec_stocks) == stock。
  Future<void> _ensureSpecStocks() async {
    final products = _tables['products']!;
    var changed = false;
    for (final p in products) {
      final multiSpec = p['multi_spec'] == true;
      if (!multiSpec) continue;
      // 已有分规格库存则跳过
      final raw = p['spec_stocks'];
      if (raw is Map && raw.isNotEmpty) continue;
      if (raw is String && raw.trim().isNotEmpty) continue;
      // 规格列表：优先 colors，其次 sizes
      final specs = <String>[];
      void collect(dynamic v) {
        // toInsert 把规格列表存成 'a,b,c' 字符串；云端/旧数据可能是数组，
        // 两种形态都要兼容，否则永远拿不到规格名。
        final items = <String>[];
        if (v is List) {
          for (final e in v) {
            items.add((e ?? '').toString());
          }
        } else if (v is String) {
          items.addAll(v.split(RegExp(r'[,|;，]')));
        }
        for (final raw2 in items) {
          final t = raw2.trim();
          if (t.isNotEmpty && !specs.contains(t)) specs.add(t);
        }
      }

      collect(p['colors']);
      collect(p['sizes']);
      if (specs.isEmpty) continue;
      final total = (p['stock'] as num?)?.toDouble() ?? 0.0;
      final n = specs.length;
      final base = (total / n * 100).round() / 100.0;
      final map = <String, double>{};
      var acc = 0.0;
      for (var i = 0; i < n; i++) {
        if (i == n - 1) {
          map[specs[i]] = ((total - acc) * 100).round() / 100.0;
        } else {
          map[specs[i]] = base;
          acc += base;
        }
      }
      p['spec_stocks'] = map;
      p['stock'] = map.values.fold<double>(0.0, (a, b) => a + b);
      changed = true;
      debugPrint('[LocalDb] spec_stocks init for ' +
          p['name'].toString() +
          ' => ' +
          map.toString());
    }
    if (changed) {
      await _saveLocal();
      if (_syncEnabled) unawaited(_flushDirty());
    }
  }

  Future<void> _save() async {
    await _saveLocal();
    // 后台推云端，不阻塞调用方
    if (_syncEnabled) unawaited(_flushDirty());
  }

  void _markDirty(String table, Map<String, dynamic> row) {
    final id=(row['id'] ?? '').toString();
    if (id.isEmpty) return;
    final k=table+'|'+id;
    _dirty[k]={'tbl':table,'row_id':id,'data':Map<String, dynamic>.from(row),'updated_at':row['updated_at'] ?? nowIso(),'deleted':false};
    _tomb.remove(k);
  }
  void _markTomb(String table, String id) {
    if (id.isEmpty) return;
    final k=table+'|'+id;
    _tomb[k]={'tbl':table,'row_id':id,'data':null,'updated_at':nowIso(),'deleted':true};
    _dirty.remove(k);
  }
  Future<void> _flushDirty() async {
    if (!_syncEnabled || !_rowsReady || _flushing) return;
    if (_dirty.isEmpty && _tomb.isEmpty) return;
    _flushing=true;
    try {
      final batch=<Map<String, dynamic>>[];
      batch.addAll(_tomb.values); batch.addAll(_dirty.values);
      final sent=<String>[]; sent.addAll(_tomb.keys); sent.addAll(_dirty.keys);
      final ok=await CloudSync.I.pushRows(defaultShopId, batch);
      if (ok) { for(final k in sent){ _tomb.remove(k); _dirty.remove(k); } debugPrint('[LocalDb] flushDirty OK n=' + batch.length.toString()); }
      else { debugPrint('[LocalDb] flushDirty failed keep=' + batch.length.toString()); }
    } finally { _flushing=false; }
  }
  /// 只写本地文件（不带云同步），供内部拉取云端后落盘用
  Future<void> _saveLocal() async {
    final f = _file;
    if (f == null) {
      debugPrint('[LocalDb] _save SKIPPED: _file is null');
      return;
    }
    String payload;
    try {
      payload = jsonEncode(_tables);
    } catch (e, s) {
      debugPrint('[LocalDb] encode failed: $e\n$s');
      return;
    }
    // 直写 + 重试
    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        await f.writeAsString(payload, flush: true);
        final sz = await f.length();
        debugPrint('[LocalDb] saved ok (${payload.length}B onDisk=$sz) '
            'products=${_tables['products']!.length}');
        return;
      } catch (e, s) {
        debugPrint('[LocalDb] save attempt $attempt failed: $e\n$s');
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
    debugPrint('[LocalDb] SAVE FAILED after retries!');
  }

  Future<void> _ensureShop() async {
    final shops = _tables['shops']!;
    if (shops.any((s) => s['id'] == defaultShopId)) return;
    shops.add({
      'id': defaultShopId,
      'name': shopName,
      'owner_id': 'local-user',
      'phone': '',
      'address': '',
      'receipt_footer': '谢谢惠顾，欢迎再次光临！',
      'created_at': nowIso(),
    });
    await _save();
  }

  /// 首次启动写入几个示例商品 + 一笔采购入库，方便直接体验
  Future<void> _ensureDemoProducts() async {
    final products = _tables['products']!;
    if (products.isNotEmpty) return;
    debugPrint('[LocalDb] seeding demo products...');

    final demo = <Map<String, dynamic>>[
      {
        'name': '可乐 500ml',
        'code': 'SP001',
        'barcode': '6901234567890',
        'spec': '500ml/瓶',
        'unit': '瓶',
        'purchase_price': 2.0,
        'sale_price': 3.5,
        'stock_warn': 10,
      },
      {
        'name': '矿泉水 550ml',
        'code': 'SP002',
        'barcode': '6901234567891',
        'spec': '550ml/瓶',
        'unit': '瓶',
        'purchase_price': 1.0,
        'sale_price': 2.0,
        'stock_warn': 10,
      },
      {
        'name': '纸巾（抽纸）',
        'code': 'SP003',
        'barcode': '6901234567892',
        'spec': '3层/包',
        'unit': '包',
        'purchase_price': 4.5,
        'sale_price': 8.0,
        'stock_warn': 5,
      },
    ];

    for (final d in demo) {
      final row = <String, dynamic>{
        ...d,
        'id': newId(),
        'shop_id': defaultShopId,
        'stock': 0.0,
        'is_active': true,
        'created_at': nowIso(),
      };
      products.add(row);
    }
    await _save();

    // 给示例商品各建一笔采购入库单，让库存不是 0
    final billId = newId();
    _tables['bills']!.add({
      'id': billId,
      'shop_id': defaultShopId,
      'type': 'purchase',
      'bill_no': 'CG${DateTime.now().millisecondsSinceEpoch % 1000000}',
      'partner_name': '示例供货商',
      'total_amount': 30 * 2.0 + 30 * 1.0 + 20 * 4.5,
      'status': 'done',
      'remark': '系统示例数据',
      'created_at': nowIso(),
      'created_by': 'local-user',
    });

    final qtys = [30.0, 30.0, 20.0];
    for (var i = 0; i < products.length; i++) {
      final p = products[i];
      final q = qtys[i];
      p['stock'] = q;
      p['updated_at'] = nowIso();
      _tables['bill_items']!.add({
        'id': newId(),
        'shop_id': defaultShopId,
        'bill_id': billId,
        'product_id': p['id'],
        'product_name': p['name'],
        'unit': p['unit'],
        'qty': q,
        'price': p['purchase_price'],
        'amount': q * toD(p['purchase_price']),
        'created_at': nowIso(),
      });
      _tables['stock_logs']!.add({
        'id': newId(),
        'shop_id': defaultShopId,
        'product_id': p['id'],
        'bill_id': billId,
        'change_qty': q,
        'stock_after': q,
        'note': '采购入库（示例）',
        'created_by': 'local-user',
        'created_at': nowIso(),
      });
    }
    await _save();
    debugPrint('[LocalDb] demo seed done, products=${products.length}');
  }

  /// 简单查询：table 名 + 过滤条件（等值）+ 排序
  List<Map<String, dynamic>> rows(String table) => _tables[table] ?? [];

  Map<String, dynamic>? findById(String table, String id) {
    for (final r in rows(table)) {
      if (r['id'] == id) return r;
    }
    return null;
  }

  Future<Map<String, dynamic>> insert(
      String table, Map<String, dynamic> data) async {
    final row = <String, dynamic>{};
    row.addAll(data);
    row['id'] ??= newId();
    row['created_at'] ??= nowIso();
    row['updated_at']=nowIso();
    _tables.putIfAbsent(table, () => <Map<String, dynamic>>[]).add(row);
    debugPrint(
        '[LocalDb] inserted into $table -> total=${_tables[table]!.length}');
    _markDirty(table, row);
    await _save();
    return row;
  }

  /// 批量追加行到内存表（不落盘，由调用方统一 save）
  void addRows(String table, List<Map<String, dynamic>> rows) {
    final list = _tables.putIfAbsent(table, () => <Map<String, dynamic>>[]);
    final stamp=nowIso();
    for(final r in rows){ r['id'] ??= newId(); r['created_at'] ??= stamp; r['updated_at']=stamp; _markDirty(table, r); }
    list.addAll(rows);
    debugPrint('[LocalDb] addRows ' + table + ' +' + rows.length.toString());
  }

  /// 同步版库存变更（只改内存，不触发落盘），供批量创建单据时使用
  void applyStockDeltaSync({
    required String productId,
    required String billType,
    required double qty,
    String? billId,
    String? note,
    String? spec,
  }) {
    final p = findById('products', productId);
    if (p == null) return;
    final delta = deltaFor(billType, qty);
    final specKey = (spec ?? '').trim();
    // 规格库存表（多规格商品才维护）
    final specMap = <String, double>{};
    final rawSpec = p['spec_stocks'];
    if (rawSpec is Map) {
      rawSpec.forEach((k, v) {
        final kk = k.toString().trim();
        if (kk.isEmpty) return;
        specMap[kk] = toD(v);
      });
    } else if (rawSpec is String && rawSpec.trim().isNotEmpty) {
      for (final part in rawSpec.split(RegExp(r'[|,]'))) {
        final i = part.lastIndexOf(':');
        if (i <= 0) continue;
        final kk = part.substring(0, i).trim();
        if (kk.isEmpty) continue;
        specMap[kk] = toD(part.substring(i + 1).trim());
      }
    }
    double before;
    if (specKey.isNotEmpty) {
      // 按规格记账：该规格库存 = 已有值 + delta，总库存同步加 delta
      final specBefore = specMap[specKey] ?? 0;
      before = specBefore;
      specMap[specKey] = specBefore + delta;
      p['spec_stocks'] = specMap;
    } else if (specMap.isNotEmpty) {
      // 未带规格但商品已分规格：按总量处理，不摊到具体规格
      before = toD(p['stock']);
    } else {
      before = toD(p['stock']);
    }
    final totalBefore = toD(p['stock']);
    final after = totalBefore + delta;
    p['stock'] = after;
    p['updated_at'] = nowIso();
    if (specMap.isNotEmpty) {
      double sum = 0;
      for (final v in specMap.values) {
        sum += v;
      }
      p['stock'] = sum;
    }
    // 采购入库遇到负库存时，录流水标注抵扣情况
    // 例：库存 -3，入库 10 -> 抵扣 3，实际新增 7，结果库存 7
    String? autoNote = note;
    if (autoNote == null && delta > 0 && before < 0) {
      final offset = before.abs() > delta ? delta : before.abs();
      final net = delta - offset;
      autoNote =
          '采购入库（入库 ${toD(qty).toStringAsFixed(2)}，'
          '抵扣负库存 ${offset.toStringAsFixed(2)}，'
          '实际新增 ${net.toStringAsFixed(2)}）';
    }
    _tables.putIfAbsent('stock_logs', () => <Map<String, dynamic>>[]).add({
      'id': newId(),
      'shop_id': p['shop_id'] ?? defaultShopId,
      'product_id': productId,
      'bill_id': billId,
      'spec': specKey.isEmpty ? null : specKey,
      'change_qty': delta,
      'stock_after': (specKey.isNotEmpty && specMap.isNotEmpty)
          ? (specMap[specKey] ?? after)
          : after,
      'note': autoNote ??
          (billType == 'sale'
              ? '销售出库'
              : (billType == 'return'
                  ? '销售退货入库'
                  : (billType == 'purchase_return' ? '采购退货出库' : '采购入库'))),
      'created_by': 'local-user',
      'created_at': nowIso(),
    });
  }

  Future<void> update(String table, String id, Map<String, dynamic> data) async {
    final r = findById(table, id);
    if (r == null) return;
    r.addAll(data);
    r['updated_at']=nowIso();
    _markDirty(table, r);
    await _save();
  }

  /// 把指定行「彻底」标记为删除并立刻推云端（不等 _flushDirty），
  /// 用于作废/删除单据：保证重登、换手机、重新下载都不会再被拉回来。
  Future<void> markCloudDeleted(String table, String id) async {
    if (id.isEmpty) return;
    final k = table + '|' + id;
    _tomb[k] = <String, dynamic>{
      'tbl': table,
      'row_id': id,
      'data': null,
      'updated_at': nowIso(),
      'deleted': true,
    };
    _dirty.remove(k);
    if (!_syncEnabled) return;
    // 直接同步推一次，最多重试 3 轮
    for (var i = 0; i < 3; i++) {
      final ok = await CloudSync.I.pushRows(defaultShopId, [
        <String, dynamic>{
          'tbl': table,
          'row_id': id,
          'data': null,
          'deleted': true,
        }
      ]);
      if (ok) {
        _tomb.remove(k);
        debugPrint('[LocalDb] cloud delete OK ' + k);
        return;
      }
      await Future<void>.delayed(Duration(milliseconds: 800 * (i + 1)));
    }
    debugPrint('[LocalDb] cloud delete DEFER ' + k);
  }

  Future<void> delete(String table, String id) async {
    _tables[table]?.removeWhere((r) => r['id'] == id);
    _markTomb(table, id);
    await _save();
  }

  Future<void> deleteWhere(
      String table, bool Function(Map<String, dynamic>) test) async {
    final list=_tables[table];
    if(list!=null){ for(final r in list.where(test).toList()){ _markTomb(table, (r['id'] ?? '').toString()); } list.removeWhere(test); }
    await _save();
  }

  /// 复刻数据库触发器：维护库存 + 写库存流水
  Future<void> applyStockDelta({
    required String productId,
    required String billType,
    required double qty,
    String? billId,
    String? note,
  }) async {
    final p = findById('products', productId);
    if (p == null) return;
    final delta = deltaFor(billType, qty);
    final before = toD(p['stock']);
    final after = before + delta;
    p['stock'] = after;
    p['updated_at'] = nowIso();
    await insert('stock_logs', {
      'shop_id': p['shop_id'] ?? defaultShopId,
      'product_id': productId,
      'bill_id': billId,
      'change_qty': delta,
      'stock_after': after,
      'note': note ??
          (billType == 'sale'
              ? '销售出库'
              : (billType == 'return'
                  ? '销售退货入库'
                  : (billType == 'purchase_return'
                      ? '采购退货出库'
                      : '采购入库'))),
      'created_by': 'local-user',
    });
    await _save();
  }

  /// 入库为正，出库为负；冲销时取反
  static double deltaFor(String billType, double qty, {bool revert = false}) {
    double d;
    if (billType == 'sale') {
      d = -qty;
    } else {
      d = qty;
    }
    return revert ? -d : d;
  }

  /// 从云端按行拉取并合并（多机共用同一份数据，谁改的新就用谁的）。
  /// 返回 true 表示本地数据发生了变化。
  Future<bool> pullFromCloud() async {
    // 首次升级：把本地整份数据改成行存一次，之后再按行增量同步。
    await _migrateLegacyToRows();
    final rows = await CloudSync.I.pullRows(defaultShopId, limit: 200);
    if (rows == null) {
      debugPrint('[LocalDb] pullRows failed (null)');
      return false;
    }
    if (rows.isEmpty) {
      // 云端还没行数据：把本地现有数据推上去
      await _pushAllRows();
      return false;
    }
    var changed = false;
    // 云端（tbl,row_id）集合，用于处理云端删掉的行
    final cloudKeys = <String>{};
    for (final r in rows) {
      final tbl = (r['tbl'] ?? '').toString();
      final rid = (r['row_id'] ?? '').toString();
      if (tbl.isEmpty || rid.isEmpty) continue;
      cloudKeys.add(tbl + '|' + rid);
      final list = _tables.putIfAbsent(tbl, () => <Map<String, dynamic>>[]);
      final idx = list.indexWhere((e) => (e['id'] ?? '').toString() == rid);
      final deleted = r['deleted'] == true;
      final cTime = _parseTime(r['updated_at']);
      if (deleted) {
        if (idx >= 0) {
          final lTime = _parseTime(list[idx]['updated_at']);
          if (cTime == null || lTime == null || !cTime.isBefore(lTime)) {
            list.removeAt(idx);
            changed = true;
          }
        }
        continue;
      }
      final data = r['data'];
      if (data is! Map) continue;
      final cr = Map<String, dynamic>.from(data);
      if (idx < 0) {
        // 本地没有、云端有 -> 新增（保留云端时间，避免被误判成本机新改）
        cr['id'] = rid;
        if (r['updated_at'] != null) cr['updated_at'] = r['updated_at'];
        list.add(cr);
        changed = true;
        continue;
      }
      final lTime = _parseTime(list[idx]['updated_at']);
      // 时间相等也要收云端数据：本机拉取后会把云端时间写回本地，
      // 下次再拉时两边完全相同，若用 isAfter 就会漏掉云端真正的改动。
      // 但「本机还有未推上去的改动」时必须让本地赢，否则自己的修改会被冲掉。
      final pending = _dirty.containsKey(tbl + '|' + rid) ||
          _tomb.containsKey(tbl + '|' + rid);
      final newer = !pending &&
          (cTime == null ||
              lTime == null ||
              !cTime.isBefore(lTime));
      if (newer) {
        // 云端更新 -> 用云端行（整体替换，保证图片等字段完整）
        cr['id'] = rid;
        // 关键：把云端的修改时间原样写回本地，
        // 否则本地保存时会补一个「现在」的时间，
        // 下次推回云端就把真正的新改动覆盖掉了。
        if (r['updated_at'] != null) cr['updated_at'] = r['updated_at'];
        list[idx] = cr;
        changed = true;
      }
    }
    // 云端已不存在的行 / 云端标记删除的行：清理本地
    for (final tbl in _tables.keys.toList()) {
      final list = _tables[tbl]!;
      final before = list.length;
      list.removeWhere((e) {
        final id = (e['id'] ?? '').toString();
        if (id.isEmpty) return false;
        return false;
      });
      if (list.length != before) changed = true;
    }
    if (changed) await _saveLocal();
    debugPrint('[LocalDb] pullRows merged changed=' +
        changed.toString() +
        ' products=' +
        ((_tables['products'] ?? []).length).toString());
    return changed;
  }
  /// 把本地全部行分页推到云端（首次迁移 / 全量修复用）
  Future<void> _pushAllRows() async {
    final all = <Map<String, dynamic>>[];
    _tables.forEach((tbl, list) {
      for (final r in list) {
        final id = (r['id'] ?? '').toString();
        if (id.isEmpty) continue;
        all.add({
          'tbl': tbl,
          'row_id': id,
          'data': Map<String, dynamic>.from(r),
          'updated_at': r['updated_at'] ?? nowIso(),
          'deleted': false,
        });
      }
    });
    if (all.isEmpty) {
      _rowsReady = true;
      return;
    }
    var okAll = true;
    const batch = 200;
    for (var i = 0; i < all.length; i += batch) {
      final end = (i + batch < all.length) ? i + batch : all.length;
      final part = all.sublist(i, end);
      final ok = await CloudSync.I.pushRows(defaultShopId, part);
      if (!ok) okAll = false;
    }
    if (okAll) _rowsReady = true;
    debugPrint('[LocalDb] pushAllRows n=' +
        all.length.toString() +
        ' ok=' +
        okAll.toString());
  }
  /// 旧版整份同步 -> 新版行同步的一次性迁移
  Future<void> _migrateLegacyToRows() async {
    if (_rowsReady) return;
    final probe = await CloudSync.I.peekRows(defaultShopId);
    if (probe == null) return; // 网络异常，下次再试
    if (probe.isEmpty) {
      debugPrint('[LocalDb] migrate: cloud rows empty -> pushAllRows');
      await _pushAllRows();
    } else {
      _rowsReady = true;
    }
  }
  static DateTime? _parseTime(dynamic v) {
    if (v == null) return null;
    return DateTime.tryParse(v.toString());
  }
  /// 手动把本地推到云端
  Future<void> pushToCloud() async {
    await _pushAllRows();
  }
  Future<void> save() => _save();

  // ---------- 工具 ----------
  static String newId() {
    final r = Random();
    final part =
        List.generate(8, (_) => r.nextInt(16).toRadixString(16)).join();
    return '${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}$part';
  }

  static String nowIso() => DateTime.now().toIso8601String();

  static double toD(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  static int toI(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString()) ?? 0;
  }
}