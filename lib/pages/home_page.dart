import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/bill_service.dart';
import '../services/partner_service.dart';
import '../services/product_service.dart';
import '../services/shop_service.dart';
import '../utils/format.dart';
import 'setup_page.dart';
import 'product_list_page.dart';
import 'bill_list_page.dart';
import 'stock_page.dart';
import 'report_page.dart';
import 'partner_list_page.dart';
import 'combo_page.dart';
import 'settings_page.dart';
import '../services/update_service.dart';
import '../services/location_service.dart';
import '../services/location_service.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import '../services/local_db.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _loading = true;
  Map<String, dynamic>? _shop;
  String? _err;

  double _todaySale = 0;
  double _todayPurchase = 0;
  double _lastSale = 0;
  double _lastPurchase = 0;
  double _lastReturn = 0;
  int _partnerCount = 0;
  int _productCount = 0;
  int _lowStockCount = 0;
  int _tab = 0;

  StreamSubscription<bool>? _syncSub;
  AppLifecycleListener? _lifeListener;
  @override
  void initState() {
    super.initState();
    _load();
    _loadVer();
    // 启动后自动检查更新：发现新版→后台静默下载→下载完问你要不要安装
    Future<void>.delayed(const Duration(seconds: 2), _autoCheckUpdate);
    // 后台云同步拉回新数据后，首页自动刷新一次
    _syncSub = LocalDb.I.dataChanged.listen((_) {
      if (mounted) _load();
    });
    // 前台每 30 秒自动同步一次，不用重启 App 也能看到另一台手机的改动
    LocalDb.I.startAutoSync();
    // 从后台切回前台时立刻同步一次
    _lifeListener = AppLifecycleListener(
      onResume: () {
        LocalDb.I.syncNow();
      },
    );
  }

  @override
  void dispose() {
    _lifeListener?.dispose();
    _syncSub?.cancel();
    super.dispose();
  }

  /// 下拉刷新：先跟云端同步一次（顺带把本地改动推上去），
  /// 再重读本地数据刷新界面。网络失败也不影响本地刷新。
  Future<void> _refreshFromCloud() async {
    await LocalDb.I.refreshFromCloud();
    await _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      _shop = await ShopService.myShop();
      _err = null;
      if (_shop != null) await _loadStats();
    } catch (e) {
      _err = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadStats() async {
    try {
      final shopId = await ShopService.requireShopId();
      final today = DateTime.now();
      final start = DateTime(today.year, today.month, today.day);

      final todayBills =
          await BillService.list(shopId, from: start, limit: 500);
      double s = 0, p = 0;
      for (final b in todayBills) {
        if (b.status == 'void') continue;
        if (b.isSale) {
          s += b.totalAmount;
        } else if (b.type == 'purchase') {
          p += b.totalAmount;
        }
      }
      final all = await BillService.list(shopId, limit: 500);
      double ls = 0, lp = 0, lr = 0;
      for (final b in all) {
        if (b.status == 'void') continue;
        if (b.isSale) {
          if (ls == 0) ls = b.totalAmount;
        } else if (b.type == 'purchase') {
          if (lp == 0) lp = b.totalAmount;
        }
        if (b.type == 'return' && lr == 0) lr = b.totalAmount;
      }

      final partners = await PartnerService.list(shopId);
      final products = await ProductService.list(shopId);
      final low = await ProductService.lowStock(shopId);

      if (!mounted) return;
      setState(() {
        _todaySale = s;
        _todayPurchase = p;
        _lastSale = ls;
        _lastPurchase = lp;
        _lastReturn = lr;
        _partnerCount = partners.length;
        _productCount = products.length;
        _lowStockCount = low.length;
      });
    } catch (_) {}
  }

  Future<void> _go(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_err != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('出错了')),
        body: Center(
            child:
                Padding(padding: const EdgeInsets.all(24), child: Text(_err!))),
      );
    }
    final shop = _shop;
    if (shop == null) return const SetupPage();

    return Scaffold(
      backgroundColor: const Color(0xFFF1F4F9),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refreshFromCloud,
          child: _tab == 0 ? _homeBody(shop) : _simpleTab(),
        ),
      ),
      bottomNavigationBar: _navBar(),
    );
  }

  /// 首页主体
  Widget _homeBody(Map<String, dynamic> shop) {
    final shopName = shop['name']?.toString() ?? '我的店铺';
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        _headerCard(shopName),
        _searchBar(),
        _quickGrid(),
        _statCards(),
      ],
    );
  }

  /// 顶部渐变头卡
  Widget _headerCard(String shopName) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFE11D2E), Color(0xFFFF4D4F)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.storefront, color: Colors.white, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  shopName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700),
                ),
              ),
              InkWell(
                onTap: () => _go(const SettingsPage()),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.20),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.settings, color: Colors.white, size: 13),
                      SizedBox(width: 3),
                      Text('设置',
                          style: TextStyle(color: Colors.white, fontSize: 11)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _headerMetric('今日销售', _todaySale, Icons.trending_up),
              ),
              Container(
                width: 1,
                height: 30,
                color: Colors.white.withOpacity(0.28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _headerMetric(
                    '今日进货', _todayPurchase, Icons.shopping_bag_outlined),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _headerMetric(String label, double value, IconData icon) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: Colors.white.withOpacity(0.85), size: 13),
            const SizedBox(width: 4),
            Text(label,
                style: TextStyle(
                    color: Colors.white.withOpacity(0.85), fontSize: 11)),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '¥' + Fmt.money(value),
          style: const TextStyle(
              color: Colors.white, fontSize: 21, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }

  /// 搜索框
  Widget _searchBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      height: 42,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(21),
      ),
      child: InkWell(
        onTap: () => _go(const ProductListPage()),
        child: Row(
          children: [
            Icon(Icons.search, size: 19, color: Colors.grey.shade500),
            const SizedBox(width: 8),
            Text(
              '找商品、查库存、找功能',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade400),
            ),
          ],
        ),
      ),
    );
  }

  /// 打开地图看自己的实时位置
  Future<void> _openSelfMap() async {
    final ok = await LocationService.openSelfMap();
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('打开地图失败，请重试')));
    }
  }
  /// 快捷功能网格
  Widget _quickGrid() {
    final items = <_Quick>[
      _Quick('销售单', Icons.receipt_long, const Color(0xFFE11D2E), '销售单据查询',
          () => _go(const BillListPage(type: 'sale'))),
      _Quick(
          '销售退货单',
          Icons.assignment_return_outlined,
          const Color(0xFFF97316),
          '最近退货:¥' + Fmt.money(_lastReturn),
          () => _go(const BillListPage(type: 'return'))),
      _Quick(
          '采购单',
          Icons.shopping_cart_outlined,
          const Color(0xFFD97706),
          '最近进货:¥' + Fmt.money(_lastPurchase),
          () => _go(const BillListPage(type: 'purchase'))),
      _Quick(
          '客户',
          Icons.people_outline,
          const Color(0xFFDC2626),
          '客户总数:' + _partnerCount.toString(),
          () => _go(const PartnerListPage())),
      _Quick(
          '商品',
          Icons.inventory_2_outlined,
          const Color(0xFFF43F5E),
          '商品总数:' + _productCount.toString(),
          () => _go(const ProductListPage())),
      _Quick(
          '库存查询',
          Icons.warehouse_outlined,
          const Color(0xFFE11D2E),
          '预警:' + _lowStockCount.toString() + '种',
          () => _go(const StockPage())),
      _Quick('经营报表', Icons.bar_chart, const Color(0xFFB91C1C), '销售统计分析',
          () => _go(const ReportPage())),
      _Quick('我的位置', Icons.my_location, const Color(0xFFE11D2E), '看看我在哪',
          _openSelfMap),
      _Quick('设置', Icons.settings_outlined, const Color(0xFF64748B), '店铺与账号',
          () => _go(const SettingsPage())),
    ];

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      padding: const EdgeInsets.fromLTRB(6, 12, 6, 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 6),
            child: Row(
              children: [
                Container(
                  width: 3,
                  height: 13,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE11D2E),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 6),
                const Text('快捷功能',
                    style:
                        TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 0.92,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            children: items.map(_quickTile).toList(),
          ),
        ],
      ),
    );
  }

  Widget _quickTile(_Quick q) {
    return InkWell(
      onTap: q.onTap,
      borderRadius: BorderRadius.circular(10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: q.color.withOpacity(0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(q.icon, color: q.color, size: 23),
          ),
          const SizedBox(height: 6),
          Text(
            q.label,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(
            q.sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 9.5, color: Colors.grey.shade500),
          ),
        ],
      ),
    );
  }

  /// 统计卡
  Widget _statCards() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: _statCard(
              '客户总数',
              _partnerCount.toString(),
              '个客户',
              Icons.people_alt_outlined,
              const Color(0xFF0891B2),
              () => _go(const PartnerListPage()),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _statCard(
              '商品总数',
              _productCount.toString(),
              '种商品',
              Icons.inventory_2_outlined,
              const Color(0xFFDB2777),
              () => _go(const ProductListPage()),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _statCard(
              '库存预警',
              _lowStockCount.toString(),
              '种待补货',
              Icons.warning_amber_rounded,
              const Color(0xFFEA580C),
              () => _go(const StockPage()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statCard(String title, String value, String unit, IconData icon,
      Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 11, 10, 11),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 4),
                Text(title,
                    style:
                        TextStyle(fontSize: 11, color: Colors.grey.shade600)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w700, color: color),
            ),
            Text(unit,
                style: TextStyle(fontSize: 10, color: Colors.grey.shade500)),
          ],
        ),
      ),
    );
  }

  Widget _simpleTab() {
    final pages = <Widget>[
      const SizedBox.shrink(),
      const PartnerListPage(),
      const ProductListPage(),
      _comboPage(),
      _minePage(),
    ];
    if (_tab <= 0 || _tab >= pages.length) return const SizedBox.shrink();
    return pages[_tab];
  }

  /// 套餐（组合商品打包销售）
  Widget _comboPage() {
    return const ComboPage();
  }

  /// 我的
  Widget _minePage() {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F4F9),
      appBar: AppBar(
        title: const Text('我的'),
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: const Color(0xFF0F172A),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 24,
                  backgroundColor: Color(0xFFE11D2E),
                  child: Icon(Icons.storefront, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _shop?['name']?.toString() ?? '我的店铺',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '商品 ${_productCount} 种 · 客户 ${_partnerCount} 个',
                        style: TextStyle(
                            fontSize: 11.5, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _mineTile(
              Icons.people_outline, '客户管理', () => _go(const PartnerListPage())),
          _mineTile(Icons.inventory_2_outlined, '商品档案',
              () => _go(const ProductListPage())),
          _mineTile(
              Icons.warehouse_outlined, '库存查询', () => _go(const StockPage())),
          _mineTile(Icons.bar_chart, '经营报表', () => _go(const ReportPage())),
          _mineTile(
              Icons.settings_outlined, '店铺设置', () => _go(const SettingsPage())),
          _mineTile(
            Icons.system_update_outlined,
            '检查更新' + (_ver.isEmpty ? '' : '（v' + _ver + '）'),
            _checkUpdate,
          ),
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: SwitchListTile(
              value: _autoUpdateOn,
              onChanged: _setAutoUpdateFlag,
              activeColor: const Color(0xFFE11D2E),
              secondary: const Icon(Icons.cloud_download_outlined,
                  size: 20, color: Color(0xFFE11D2E)),
              title: const Text('打开 App 自动检查更新',
                  style: TextStyle(fontSize: 13.5)),
              subtitle: const Text('有新版本时后台自动下载，下载完再问你是否安装',
                  style: TextStyle(fontSize: 11)),
              dense: true,
            ),
          ),
        ],
      ),
    );
  }

  // ===== 在线更新 =====
  String _ver = '';
  bool _checking = false;

  Future<void> _loadVer() async {
    final autoOn = await _loadAutoUpdateFlag();
    if (mounted) setState(() => _autoUpdateOn = autoOn);
    final v = await UpdateService.I.currentVersion();
    if (!mounted) return;
    setState(() => _ver = v);
  }

  /// 检查更新结果提示：改成必须手动关掉的弹窗，
  /// 原来的 SnackBar 只留 2 秒，用户根本看不清，表现为「点了没反应」。
  Future<void> _updTip(String title, String body) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body, style: const TextStyle(fontSize: 13)),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(c), child: const Text('知道了')),
        ],
      ),
    );
  }
  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  /// 启动时静默检查：只负责「发现新版就弹窗」，网络失败/已是最新都不打扰用户。
  /// 用户点「立即更新」后走跟手动检查完全一样的下载安装流程。
  // ===== 自动更新开关（默认开启）存在应用目录 auto_update.txt =====
  bool _autoUpdateOn = true;
  Future<File> _autoUpdateFile() async {
    final d = await getApplicationSupportDirectory();
    return File(d.path + '/auto_update.txt');
  }
  Future<bool> _loadAutoUpdateFlag() async {
    try {
      final f = await _autoUpdateFile();
      if (!await f.exists()) return true;
      final t = (await f.readAsString()).trim();
      return t != '0';
    } catch (_) {
      return true;
    }
  }
  Future<void> _setAutoUpdateFlag(bool on) async {
    setState(() => _autoUpdateOn = on);
    try {
      final f = await _autoUpdateFile();
      await f.writeAsString(on ? '1' : '0');
    } catch (_) {}
  }
  /// 启动时静默检查：有新版就【后台下载不安装】，下完弹窗问要不要装。
  /// 任何失败都静默跳过，不影响开单。
  Future<void> _autoCheckUpdate() async {
    try {
      if (_checking) return;
      _autoUpdateOn = await _loadAutoUpdateFlag();
      if (!_autoUpdateOn) return;
      final local = await UpdateService.I.currentVersion();
      if (mounted) setState(() => _ver = local);
      final info = await UpdateService.I.remoteInfo();
      if (info == null) return; // 连不上就静默跳过
      final remote = (info['version'] ?? '').toString();
      final url = (info['url'] ?? '').toString();
      if (remote.isEmpty || url.isEmpty) return;
      if (!UpdateService.isNewer(remote, local)) return;
      // 有新版 → 检查安装权限，没有就先不下载（装不了也没意义）
      final ok = await UpdateService.I.canInstall();
      if (!ok) {
        // 以前这里是静默 return，用户完全没感知；改成一次性提示。
        await _notifyNoInstallPerm(remote);
        return;
      }
      if (!mounted) return;
      setState(() => _checking = true);
      final partsBase = (info['partsBase'] ?? '').toString();
      final partsCount = (info['partsCount'] as num?)?.toInt() ?? 0;
      final totalSize = (info['size'] as num?)?.toInt() ?? 0;
      // 进度只更新到一个内部变量，不弹窗打扰用户
      _autoProg = 0;
      UpdateService.I.onProgress((pct, msg) {
        if (pct >= 0 && pct <= 100) _autoProg = pct;
      });
      if (partsBase.isNotEmpty && partsCount > 0) {
        await UpdateService.I.downloadParts(partsBase, partsCount, totalSize,
            autoInstall: false, md5: (info['md5'] ?? '').toString());
      } else {
        await UpdateService.I.downloadAndInstall(url, autoInstall: false);
      }
      // 等下载线程完成回调
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      setState(() => _checking = false);
      if (_autoProg < 100) return; // 下载失败就静默，不打扰
      await _askInstallAfterAuto(remote);
    } catch (_) {
      if (mounted) setState(() => _checking = false);
    }
  }
  int _autoProg = 0;
  // ===== 缺安装权限时的一次性提示（只弹一次，不反复打扰）=====
  Future<File> _permHintFile() async {
    final d = await getApplicationSupportDirectory();
    return File(d.path + '/perm_hint_shown.txt');
  }
  Future<void> _notifyNoInstallPerm(String remote) async {
    try {
      final f = await _permHintFile();
      if (await f.exists()) return; // 已经提示过了
      await f.writeAsString('1');
    } catch (_) {}
    if (!mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('新版本 v' + remote + ' 无法自动下载'),
        content: const Text(
            '需要先开启「安装未知应用」权限，App 才能自动下载新版安装包。\n\n现在去开启吗？',
            style: TextStyle(fontSize: 13)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('以后再说')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('去开启')),
        ],
      ),
    );
    if (go == true) {
      await UpdateService.I.requestInstallPermission();
    }
  }
  Future<void> _askInstallAfterAuto(String remote) async {
    if (!mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('新版本 v' + remote + ' 已下载好'),
        content: const Text('安装包已经下载完成，现在安装吗？',
            style: TextStyle(fontSize: 13)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('稍后再说')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('现在安装')),
        ],
      ),
    );
    if (go != true) return;
    final err = await UpdateService.I.installDownloaded();
    if (err.isNotEmpty) await _updTip('安装界面没弹出来', '原因：' + err);
  }

  Future<void> _checkUpdate() async {
    if (_checking) return;
    setState(() => _checking = true);
    _snack('正在检查更新…');
    try {
      final local = await UpdateService.I.currentVersion();
      if (mounted) setState(() => _ver = local);
      final info = await UpdateService.I.remoteInfo();
      if (info == null) {
        await _updTip(
            '检查更新失败',
            '连不上更新服务器。\n\n'
            '常见原因：\n'
            '1. 手机当前网络打不开这个地址；\n'
            '2. 移动数据有限制；\n'
            '3. 开了省流量或代理。\n\n'
            '可以换到 Wi-Fi 再点一次「检查更新」。');
        return;
      }
      final remote = (info['version'] ?? '').toString();
      final url = (info['url'] ?? '').toString();
      final note = (info['note'] ?? '').toString();
      if (remote.isEmpty || url.isEmpty) {
        await _updTip('检查更新失败', '云端版本信息不完整，请联系维护人员。');
        return;
      }
      if (!UpdateService.isNewer(remote, local)) {
        await _updTip('已是最新版本', '当前已经是最新版本 v' + local + '，不需要更新。');
        return;
      }
      if (!mounted) return;
      final go = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: Text('发现新版本 v' + remote),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('当前版本：v' + local, style: const TextStyle(fontSize: 13)),
              if (note.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(note, style: const TextStyle(fontSize: 13)),
              ],
              const SizedBox(height: 10),
              const Text('下载完成后会弹出安装界面，点「安装」即可完成升级。',
                  style: TextStyle(fontSize: 12, color: Colors.grey)),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('以后再说')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('立即更新')),
          ],
        ),
      );
      if (go != true) return;
      final ok = await UpdateService.I.canInstall();
      if (!ok) {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('需要先开启安装权限'),
            content: const Text(
                '系统需要您允许本应用「安装未知应用」，否则下载完也装不上。\n\n点「去开启」后会跳到设置页，把开关打开，再回来点一次「检查更新」即可。',
                style: TextStyle(fontSize: 13)),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c), child: const Text('取消')),
              FilledButton(
                  onPressed: () {
                    Navigator.pop(c);
                    UpdateService.I.requestInstallPermission();
                  },
                  child: const Text('去开启')),
            ],
          ),
        );
        return;
      }
      if (!mounted) return;
      final prog = ValueNotifier<String>('准备下载…');
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: const Text('正在更新'),
          content: ValueListenableBuilder<String>(
            valueListenable: prog,
            builder: (_, v, __) =>
                Text(v, style: const TextStyle(fontSize: 13)),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c), child: const Text('隐藏')),
          ],
        ),
      ).then((_) {});
      var failed = false;
      var failMsg = "";
      var finished = false;
      UpdateService.I.onProgress((pct, msg) {
        if (pct < 0) {
          failed = true;
          failMsg = msg.isEmpty ? "下载失败" : msg;
        } else if (pct >= 100) {
          finished = true;
        }
        var t = msg.isEmpty ? "正在下载…" : msg;
        if (pct > 0 && pct < 100) {
          t = "正在下载 " + pct.toString() + "%";
        }
        if (!mounted || !prog.hasListeners) return;
        prog.value = t;
      });
      final partsBase = (info['partsBase'] ?? '').toString();
      final partsCount = (info['partsCount'] as num?)?.toInt() ?? 0;
      final totalSize = (info['size'] as num?)?.toInt() ?? 0;
      if (partsBase.isNotEmpty && partsCount > 0) {
        await UpdateService.I.downloadParts(partsBase, partsCount, totalSize, md5: (info['md5'] ?? '').toString());
      } else {
        await UpdateService.I.downloadAndInstall(url);
        await Future<void>.delayed(const Duration(seconds: 1));
        if (prog.value.contains("%")) finished = true;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
      final n = prog.value;
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      if (failed) {
        await _updTip("更新没有完成", failMsg.isEmpty ? n : failMsg);
      } else if (finished) {
        await _updTip(
            "下载完成",
            "安装包已下载完成，正在拉起安装界面…\n如果没弹出安装界面，请再点一次「检查更新」。");
      } else {
        await _updTip("更新没有完成", n);
      }
    } catch (e) {
      try {
        if (mounted) Navigator.of(context, rootNavigator: true).pop();
      } catch (_) {}
      await _updTip('更新失败', e.toString());
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Widget _mineTile(IconData icon, String label, VoidCallback onTap) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: ListTile(
        onTap: onTap,
        leading: Icon(icon, size: 20, color: const Color(0xFFE11D2E)),
        title: Text(label, style: const TextStyle(fontSize: 13.5)),
        trailing:
            Icon(Icons.chevron_right, size: 18, color: Colors.grey.shade400),
        dense: true,
      ),
    );
  }

  Widget _placeholderPage(String title, String desc, IconData icon) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F4F9),
      appBar: AppBar(
        title: Text(title),
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: const Color(0xFF0F172A),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 56, color: Colors.grey.shade300),
              const SizedBox(height: 12),
              Text(desc,
                  textAlign: TextAlign.center,
                  style:
                      TextStyle(fontSize: 12.5, color: Colors.grey.shade600)),
            ],
          ),
        ),
      ),
    );
  }

  /// 底部导航
  Widget _navBar() {
    final items = <_NavItem>[
      _NavItem('首页', Icons.home_rounded, Icons.home_outlined),
      _NavItem('客户', Icons.people_rounded, Icons.people_outline),
      _NavItem('商品', Icons.inventory_2_rounded, Icons.inventory_2_outlined),
      _NavItem('套餐', Icons.card_giftcard_rounded, Icons.card_giftcard_outlined),
      _NavItem('我的', Icons.person_rounded, Icons.person_outline),
    ];
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Colors.grey.shade200)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 56,
          child: Row(
            children: items.asMap().entries.map((e) {
              final i = e.key;
              final it = e.value;
              final active = _tab == i;
              final color =
                  active ? const Color(0xFFE11D2E) : Colors.grey.shade500;
              return Expanded(
                child: InkWell(
                  onTap: () => setState(() => _tab = i),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(active ? it.activeIcon : it.icon,
                          size: 22, color: color),
                      const SizedBox(height: 2),
                      Text(it.label,
                          style: TextStyle(
                              fontSize: 10.5,
                              color: color,
                              fontWeight:
                                  active ? FontWeight.w600 : FontWeight.w400)),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

class _Quick {
  final String label;
  final IconData icon;
  final Color color;
  final String sub;
  final VoidCallback onTap;
  _Quick(this.label, this.icon, this.color, this.sub, this.onTap);
}

class _NavItem {
  final String label;
  final IconData activeIcon;
  final IconData icon;
  _NavItem(this.label, this.activeIcon, this.icon);
}
