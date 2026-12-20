import 'package:flutter/material.dart';
import '../models/product.dart';
import '../utils/format.dart';
import '../utils/exp_util.dart';
import '../services/local_db.dart';
import '../widgets/product_thumb.dart';
import '../widgets/product_gallery.dart';
import '../widgets/no_share_menu.dart';
import '../widgets/shelf_dialog.dart';
import 'product_edit_page.dart';

/// 商品详情页
/// 列表点整块卡片进入本页；本页右上角「更多」再进入商品编辑页。
class ProductDetailPage extends StatefulWidget {
  final Product product;
  const ProductDetailPage({super.key, required this.product});

  @override
  State<ProductDetailPage> createState() => _ProductDetailPageState();
}

class _ProductDetailPageState extends State<ProductDetailPage> {
  late Product _p;
  bool _changed = false;

  /// 进价是否已解锁（默认隐藏，双击切换）
  bool _showCost = false;

  @override
  void initState() {
    super.initState();
    _p = widget.product;
  }

  /// 打开图片浏览器：左右滑动看全部图片，可逐张下载
  Future<void> _openGallery(int index) async {
    final imgs = _p.images.isEmpty
        ? <String>[if (_p.image != null) _p.image!]
        : _p.images;
    if (imgs.isEmpty) return;
    await Navigator.of(context).push(PageRouteBuilder(
      opaque: true,
      pageBuilder: (_, __, ___) => ProductGalleryPage(
        images: imgs,
        productName: _p.name,
        initialIndex: index,
      ),
      transitionsBuilder: (_, a, __, child) =>
          FadeTransition(opacity: a, child: child),
    ));
  }

  Future<void> _openEdit() async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ProductEditPage(product: _p)),
    );
    if (ok == true) {
      _changed = true;
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final low = p.stockWarn > 0 && p.stock <= p.stockWarn;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F6F8),
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0.5,
          titleSpacing: 0,
          title: const Text('商品详情',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          actions: [
            TextButton.icon(
              onPressed: _openEdit,
              icon: const Icon(Icons.more_horiz, size: 20),
              label: const Text('更多', style: TextStyle(fontSize: 14)),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: SelectionArea(
          contextMenuBuilder: noShareSelectableMenu,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 24),
            children: [
              _headCard(p),
              const SizedBox(height: 10),
              _priceCard(p),
              const SizedBox(height: 10),
              _infoCard(p),
              const SizedBox(height: 10),
              if ((p.coreInfo ?? '').trim().isNotEmpty) ...[
                _coreInfoCard(p),
                const SizedBox(height: 10),
              ],
              _stockCard(p, low),
            ],
          ),
        ),
      ),
    );
  }

  int _imgCount(Product p) =>
      p.images.isNotEmpty ? p.images.length : (p.image != null ? 1 : 0);

  Widget _headCard(Product p) {
    final code = (p.code?.isNotEmpty ?? false) ? p.code! : '';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => _openGallery(0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Stack(
                children: [
                  SizedBox(
                    width: 150,
                    height: 150,
                    child: ProductThumb(
                      imageName: p.images.isNotEmpty ? p.images.first : p.image,
                      name: p.name,
                    ),
                  ),
                  if (_imgCount(p) > 1)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '1/' + _imgCount(p).toString(),
                          style: const TextStyle(
                              fontSize: 11, color: Colors.white),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  code.isEmpty ? p.name : '[' + code + ']' + p.name,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600, height: 1.3),
                ),
                const SizedBox(height: 6),
                if (p.barcode?.isNotEmpty ?? false)
                  Text('条形码 ' + p.barcode!,
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF64748B))),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _tag(p.isActive ? '已上架' : '未上架',
                        p.isActive
                            ? const Color(0xFFE0F2FE)
                            : const Color(0xFFF1F5F9),
                        p.isActive
                            ? const Color(0xFF0369A1)
                            : const Color(0xFF64748B)),
                    _tag(
                        p.auditStatus,
                        p.auditStatus == '已通过'
                            ? const Color(0xFFDCFCE7)
                            : (p.auditStatus == '待审核'
                                ? const Color(0xFFFFEDD5)
                                : const Color(0xFFFEE2E2)),
                        p.auditStatus == '已通过'
                            ? const Color(0xFF16A34A)
                            : (p.auditStatus == '待审核'
                                ? const Color(0xFFEA580C)
                                : const Color(0xFFDC2626))),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tag(String text, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(text, style: TextStyle(fontSize: 11, color: fg)),
      );

  Widget _priceCard(Product p) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(
              child: _priceItem('零售价', p.salePrice, const Color(0xFFDC2626))),
          _vline(),
          Expanded(
              child:
                  _priceItem('批发价', p.wholesalePrice, const Color(0xFF0F172A))),
          _vline(),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: () => setState(() => _showCost = !_showCost),
              child: _priceItem('进价', p.purchasePrice,
                  const Color(0xFF0F172A), masked: !_showCost),
            ),
          ),
        ],
      ),
    );
  }

  Widget _vline() => Container(
        width: 0.5,
        height: 34,
        color: const Color(0xFFE2E8F0),
      );

  Widget _priceItem(String label, double v, Color color,
          {bool masked = false}) =>
      Column(
        children: [
          Text(label,
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
          const SizedBox(height: 4),
          if (masked)
            const Text(
              '¥ ***',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Color(0xFF94A3B8),
              ),
            )
          else
            Text(
              v > 0 ? '¥' + Fmt.money(v) : '未设置',
            style: TextStyle(
              fontSize: v > 0 ? 16 : 13,
              fontWeight: FontWeight.w700,
              color: v > 0 ? color : const Color(0xFF94A3B8),
            ),
          ),
        ],
      );

  Widget _infoCard(Product p) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('商品资料',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          _row('货号或编号', p.code),
          _row('条形码', p.barcode),
          _row('商品分类', p.category),
          _row('商品单位', p.unit),
          _shelfRow(p),
          _row('规格', p.spec),
          _row('商品审核', p.auditStatus,
              color: p.auditStatus == '已通过'
                  ? const Color(0xFF16A34A)
                  : (p.auditStatus == '待审核'
                      ? const Color(0xFFEA580C)
                      : const Color(0xFFDC2626))),
          _row('多规格管理', p.multiSpec ? '已开启' : '未开启'),
          if (p.colors.isNotEmpty) _row('颜色 / 规格值', p.colors.join('、')),
        ],
      ),
    );
  }

  // ================= 保质期行 =================
  /// 候选规格：多规格商品取每个规格，否则只有一个空规格
  List<String> _specKeys(Product p) {
    final ks = <String>[];
    for (final k in p.specStocks.keys) {
      if (!ks.contains(k)) ks.add(k);
    }
    for (final k in p.specDates.keys) {
      if (!ks.contains(k)) ks.add(k);
    }
    for (final k in p.specShelf.keys) {
      if (!ks.contains(k)) ks.add(k);
    }
    for (final k in p.specExpire.keys) {
      if (!ks.contains(k)) ks.add(k);
    }
    return ks;
  }

  /// 保质期行（长按编辑）
  Widget _shelfRow(Product p) {
    final days = ExpUtil.soonestDays(p);
    final col = ExpUtil.colorOf(days);
    String value;
    Color? vcolor;
    if (days == null) {
      value = '未设置';
      vcolor = null;
    } else if (!ExpUtil.show(days)) {
      final e = p.expireOf(null);
      value = '到期日 ' + Fmt.date(e);
      vcolor = null;
    } else {
      final e = _expireOfSoonest(p);
      value = '到期日 ' + Fmt.date(e) + '（' + ExpUtil.text(days) + '）';
      vcolor = col;
    }
    final empty = value == '未设置';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () => _editShelf(),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(
              width: 92,
              child: Text('到期日',
                  style:
                      TextStyle(fontSize: 13, color: Color(0xFF64748B))),
            ),
            Expanded(
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  color: empty
                      ? const Color(0xFF94A3B8)
                      : (vcolor ?? const Color(0xFF0F172A)),
                  fontWeight: empty ? FontWeight.w400 : FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  DateTime? _expireOfSoonest(Product p) {
    final keys = <String?>[null, ...p.specDates.keys, ...p.specExpire.keys];
    DateTime? best;
    int? bestDays;
    for (final k in keys) {
      final e = p.expireOf(k);
      final d = ExpUtil.daysLeft(e);
      if (e == null || d == null) continue;
      if (bestDays == null || d < bestDays) {
        bestDays = d;
        best = e;
      }
    }
    return best;
  }

  // ================= 保质期编辑 =================
  Future<void> _editShelf() async {
    final p = _p;
    final specs = _specKeys(p);
    final multi = specs.length > 1;
    final res = await showDialog<bool>(
      context: context,
      builder: (_) => ShelfDialog(p: p, specs: multi ? specs : <String>[]),
    );
    if (res == true) {
      // 从库里重读一次，保证界面数据最新
      final row = LocalDb.I.findById('products', p.id);
      if (row != null && mounted) {
        setState(() {
          _p = Product.fromMap(Map<String, dynamic>.from(row));
          _changed = true;
        });
      }
    }
  }

  Widget _row(String label, String? value, {Color? color}) {
    final empty = (value == null || value.trim().isEmpty);
    final v = empty ? '未设置' : value;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(label,
                style:
                    const TextStyle(fontSize: 13, color: Color(0xFF64748B))),
          ),
          Expanded(
            child: Text(
              v,
              style: TextStyle(
                fontSize: 13,
                color: empty
                    ? const Color(0xFF94A3B8)
                    : (color ?? const Color(0xFF0F172A)),
                fontWeight: empty ? FontWeight.w400 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _coreInfoCard(Product p) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: const [
              Text('产品核心信息',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Spacer(),
              Text('长按可复制',
                  style: TextStyle(fontSize: 11, color: Color(0xFF9CA3AF))),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            (p.coreInfo ?? '').trim(),
            style: const TextStyle(
                fontSize: 13, height: 1.6, color: Color(0xFF0F172A)),
          ),
        ],
      ),
    );
  }
  Widget _stockCard(Product p, bool low) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('库存',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('库存数量',
                        style: TextStyle(
                            fontSize: 12, color: Color(0xFF64748B))),
                    const SizedBox(height: 4),
                    Text(
                      p.hasSpecStock
                          ? '${Fmt.qty(p.specStockTotal)}${p.unit}'
                          : (Fmt.qty(p.stock) + p.unit),
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: low
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('库存金额',
                        style: TextStyle(
                            fontSize: 12, color: Color(0xFF64748B))),
                    const SizedBox(height: 4),
                    Text(
                      '¥' + Fmt.money(p.stock * p.purchasePrice),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!p.hasSpecStock) ...[
            () {
              final dl = ExpUtil.daysLeft(p.expireOf(null));
              final expC = ExpUtil.show(dl) ? ExpUtil.colorOf(dl) : null;
              if (expC == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: expC.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: expC.withValues(alpha: 0.45)),
                    ),
                    child: Text(
                      '库存 ${Fmt.qty(p.stock)}${p.unit} · ${ExpUtil.text(dl!)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: expC,
                      ),
                    ),
                  ),
                ),
              );
            }(),
          ],

          if (p.hasSpecStock) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: p.specStocks.entries.map((e) {
                final neg = e.value <= 0;
                final dl = ExpUtil.daysLeft(p.expireOf(e.key));
                final expC = ExpUtil.show(dl) ? ExpUtil.colorOf(dl) : null;
                final hasExp = expC != null;
                final bg = hasExp
                    ? expC.withValues(alpha: 0.08)
                    : (neg
                        ? const Color(0xFFFEF2F2)
                        : const Color(0xFFF1F5F9));
                final bd = hasExp
                    ? expC.withValues(alpha: 0.45)
                    : (neg
                        ? const Color(0xFFFCA5A5)
                        : const Color(0xFFE2E8F0));
                final fg = hasExp
                    ? expC
                    : (neg
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF334155));
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: bd),
                  ),
                  child: Text(
                    hasExp
                        ? '${e.key} ${Fmt.qty(e.value)}${p.unit} · ${ExpUtil.text(dl!)}'
                        : '${e.key} ${Fmt.qty(e.value)}${p.unit}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          if (low) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      size: 15, color: Color(0xFFDC2626)),
                  const SizedBox(width: 5),
                  Text(
                    '库存偏低（预警 ' + Fmt.qty(p.stockWarn) + p.unit + '）',
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFFDC2626)),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
