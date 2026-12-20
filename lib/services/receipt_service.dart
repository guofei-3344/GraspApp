import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../models/bill.dart';
import 'local_db.dart';
import 'product_image_service.dart';

/// 销售单 / 采购单的分享中心：
/// 文字、图片、PDF、系统打印、二维码 —— 全部出口都从这里走。
class ReceiptService {
  static final NumberFormat _money = NumberFormat('#,##0.00');

  // ======================================================
  // 1. 纯文字清单（适合微信聊天气泡直接发）
  // ======================================================
  /// 单据分享网页地址（Netlify 托管）
  static const String shareBaseUrl = 'https://grasp-bill-share.netlify.app';

  /// 生成发给客户的链接：店名-单据类型 + 单号 + 网页地址
  static String buildShareLink({
    required Bill bill,
    required Map<String, dynamic> shop,
  }) {
    final shopName = (shop['name'] ?? '本店').toString();
    final b = StringBuffer();
    b.writeln('$shopName-${bill.typeLabel}');
    b.writeln('单号：${bill.billNo}');
    final pn = bill.partnerName;
    if (pn != null && pn.trim().isNotEmpty && pn.trim() != '散客') {
      b.writeln('客户：$pn');
    }
    b.writeln('商品金额：￥${_money.format(bill.totalAmount)}');
    b.writeln('点击查看单据明细：');
    b.write('$shareBaseUrl/?no=${Uri.encodeComponent(bill.billNo)}');
    return b.toString();
  }

  static String buildTextReceipt({
    required Bill bill,
    required Map<String, dynamic> shop,
  }) {
    final sb = StringBuffer();
    sb.writeln('【${shop['name'] ?? '本店'}】${bill.typeLabel}');
    sb.writeln('单号：${bill.billNo}');
    sb.writeln(
        '日期：${DateFormat('yyyy-MM-dd HH:mm').format(bill.createdAt.toLocal())}');
    if (bill.partnerName != null) sb.writeln('客户：${bill.partnerName}');
    sb.writeln('----------------------------');
    for (final it in bill.items) {
      final name =
          it.spec != null ? '${it.productName}(${it.spec})' : it.productName;
      sb.writeln(name);
      sb.writeln(
          '  ${it.qty}${it.unit} × ¥${_money.format(it.price)} = ¥${_money.format(it.amount)}');
    }
    sb.writeln('----------------------------');
    sb.writeln('合计：¥${_money.format(bill.totalAmount)}');
    sb.writeln('已付：¥${_money.format(bill.paidAmount)}');
    if (bill.unpaid > 0) sb.writeln('欠款：¥${_money.format(bill.unpaid)}');
    if (bill.remark != null && bill.remark!.isNotEmpty) {
      sb.writeln('备注：${bill.remark}');
    }
    final phone = shop['phone'];
    final addr = shop['address'];
    if (phone != null && phone.toString().isNotEmpty) sb.writeln('电话：$phone');
    if (addr != null && addr.toString().isNotEmpty) sb.writeln('地址：$addr');
    sb.writeln('—— ${shop['footer_text'] ?? '谢谢惠顾，欢迎再次光临'}');
    return sb.toString();
  }

  /// 分享文字清单：先写剪贴板（任何机器都 100% 生效），
  /// 再尝试拉起系统分享面板（部分机型/精简系统上 Action_SEND 会被静默拦截，
  /// 因此这一步失败不影响前面的剪贴板结果）。
  /// 返回值 true 表示剪贴板已写入成功。
  static Future<bool> shareAsText({
    required Bill bill,
    required Map<String, dynamic> shop,
  }) async {
    final text = buildTextReceipt(bill: bill, shop: shop);
    var copied = false;
    try {
      await Clipboard.setData(ClipboardData(text: text));
      copied = true;
    } catch (_) {
      copied = false;
    }
    // 尽力尝试系统分享面板；失败静默，不抛异常。
    try {
      await Share.share(
        text,
        subject: '${bill.typeLabel}-${bill.billNo}',
      );
    } catch (_) {}
    return copied;
  }

  // ======================================================
  // 2. 图片小票：Widget -> PNG -> 系统分享
  // 用法：包裹在小票预览页里用 RepaintBoundary(key: ReceiptService.captureKey)
  // ======================================================
  static final GlobalKey captureKey = GlobalKey();

  static Future<Uint8List?> captureWidgetImage() async {
    try {
      final ctx = captureKey.currentContext;
      if (ctx == null) return null;
      final boundary = ctx.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return null;
      final bytes = byteData.buffer.asUint8List();
      image.dispose();
      return bytes;
    } catch (e) {
      debugPrint('captureWidgetImage error: $e');
      return null;
    }
  }

  static Future<void> shareCapturedImage({String? fileName}) async {
    final bytes = await captureWidgetImage();
    if (bytes == null) throw Exception('生成图片失败，请重试');
    final dir = await getTemporaryDirectory();
    final name = fileName ??
        'receipt_${DateTime.now().millisecondsSinceEpoch}';
    final file = File('${dir.path}/$name.png');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'image/png')],
      text: '销售单',
    );
  }

  // ======================================================
  // 2.5 代码绘制单据图片（不依赖界面，任何页面都能生成）
  // ======================================================
  /// 为单据明细预加载商品缩略图：productId -> ui.Image
  /// 本地没有图会自动尝试从云端下载；都没有则跳过（绘制时画灰块占位）
  static Future<Map<String, ui.Image>> _loadThumbs(
      Iterable<String> productIds) async {
    final out = <String, ui.Image>{};
    final ids = productIds.where((e) => e.isNotEmpty).toSet();
    if (ids.isEmpty) return out;
    try {
      // 商品档案里的图片文件名（含下架商品）
      final Map<String, String> nameOf = {};
      for (final r in LocalDb.I.rows('products')) {
        final id = (r['id'] ?? '').toString();
        if (!ids.contains(id)) continue;
        // 优先取多图数组的第一张，兼容旧 image 字段
        String? n;
        final arr = r['images'];
        if (arr is List && arr.isNotEmpty) {
          n = arr.first?.toString();
        }
        if ((n == null || n.isEmpty)) {
          final one = (r['image'] ?? '').toString();
          if (one.isNotEmpty) n = one;
        }
        if (n != null && n.isNotEmpty) nameOf[id] = n;
      }
      for (final e in nameOf.entries) {
        try {
          final f = await ProductImageService.I.fileOf(e.value);
          if (f == null) continue;
          final bytes = await f.readAsBytes();
          final codec = await ui.instantiateImageCodec(bytes,
              targetWidth: 96, targetHeight: 96);
          final frame = await codec.getNextFrame();
          out[e.key] = frame.image;
        } catch (_) {}
      }
    } catch (_) {}
    return out;
  }

  static Future<Uint8List?> buildBillImage({
    required Bill bill,
    required Map<String, dynamic> shop,
  }) async {
    try {
      // === 按手机屏幕长宽比出图（微信里铺满一屏）===
      final mq = ui.PlatformDispatcher.instance.views.isNotEmpty
          ? ui.PlatformDispatcher.instance.views.first
          : null;
      double screenW = mq?.physicalSize.width ?? 1080;
      double screenH = mq?.physicalSize.height ?? 2340;
      // 强制竖屏：短边当宽、长边当高（避免横屏/旋转时取反）
      if (screenW > screenH) {
        final t = screenW;
        screenW = screenH;
        screenH = t;
      }
      final dprReal = mq?.devicePixelRatio ?? 3.0;
      // 转成逻辑尺寸再放大到清晰分辨率
      double logicW = screenW / dprReal;
      double logicH = screenH / dprReal;
      if (logicW < 200 || logicW > 800) {
        logicW = 393;
        logicH = 852;
      }
      // 兜底：宽高比异常时用 iPhone 竖屏比例 393:852
      final double ratio = logicH / logicW;
      if (ratio < 1.5 || ratio > 2.6) {
        logicW = 393;
        logicH = 852;
      }
      const double scaleUp = 2.6;
      final double w = (logicW * scaleUp).roundToDouble();
      final double s = w / 390.0; // 以 390 逻辑宽度为排版基准

      // === 高度按内容动态计算：商品越多图片越长（始终单张长图，不分页）===
      final List<dynamic> _mainItems =
          bill.items.where((e) => !e.isGift).toList();
      final double _itemCount = _mainItems.isEmpty
          ? 1
          : _mainItems.fold<double>(0, (a, b) {
              final bool hs = b.spec != null && b.spec!.trim().isNotEmpty;
              return a + (hs ? 1.55 : 1.0);
            });
      // 屏幕高度作为最小高度
      final double baseH = (logicH * scaleUp).roundToDouble();
      // 固定区估算：头部132 + 基本信息 + 表头 + 合计卡78 + 应收条44 + 页脚
      const double fixedH = 600;
      final double contentH = (fixedH + _itemCount * 36) * s;
      double h = contentH > baseH ? contentH : baseH;

      final double pad = 16 * s;
      final items = bill.items;
      // 明细商品缩略图（本地/云端取图，失败则不画）
      final Map<String, ui.Image> thumbs =
          await _loadThumbs(items.map((e) => e.productId));

      // 行高固定，不压缩；商品多时图片自动加长
      // 34 起步：给商品名左侧的 26x26 缩略图留出高度
      final double rowH = 34 * s;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);

      Paint fill(Color c) => Paint()..color = c;

      void text(String str, double x, double y,
          {double size = 15,
          Color color = const Color(0xFF1F2937),
          FontWeight weight = FontWeight.normal,
          TextAlign align = TextAlign.left,
          double maxW = 0}) {
        final tp = TextPainter(
          text: TextSpan(
            text: str,
            style: TextStyle(fontSize: size * s, color: color, fontWeight: weight),
          ),
          textDirection: ui.TextDirection.ltr,
          maxLines: 1,
          ellipsis: '...',
        );
        double dx = x;
        if (align == TextAlign.right && maxW > 0) {
          tp.layout(maxWidth: maxW * s);
          dx = x + maxW * s - tp.width;
        } else if (align == TextAlign.center && maxW > 0) {
          tp.layout(maxWidth: maxW * s);
          dx = x + (maxW * s - tp.width) / 2;
        } else {
          tp.layout(maxWidth: (maxW > 0 ? maxW * s : (w - x - pad)));
        }
        tp.paint(canvas, Offset(dx, y));
      }

      final shopName = (shop['name'] ?? '本店').toString();
      final phone = (shop['phone'] ?? '').toString();
      final String shopName0 = shopName;
      final String phone0 = phone;

      // 背景
      canvas.drawRect(Rect.fromLTWH(0, 0, w, h), fill(const Color(0xFFFFFFFF)));
      // 顶部蓝色带（店名 / 单据类型 / 单号 / 电话）
      final double headH = 132 * s;
      canvas.drawRect(Rect.fromLTWH(0, 0, w, headH), fill(const Color(0xFFE11D2E)));
      text(shopName0, pad, headH * 0.14,
          size: 20, weight: FontWeight.bold, color: const Color(0xFFFFFFFF),
          maxW: w - pad * 2 - 96 * s);
      text(bill.typeLabel, pad, headH * 0.44,
          size: 14, color: const Color(0xE6FFFFFF));
      text(bill.billNo, pad, headH * 0.66,
          size: 13, color: const Color(0xE6FFFFFF), maxW: w - pad * 2 - 96 * s);
      if (phone0.isNotEmpty) {
        text(phone0, pad, headH * 0.86,
            size: 12, color: const Color(0xCCFFFFFF), maxW: w - pad * 2 - 96 * s);
      }
      text(DateFormat('HH:mm').format(DateTime.now()), w - pad - 90 * s, headH * 0.14,
          size: 12, color: const Color(0xE6FFFFFF), maxW: 90, align: TextAlign.right);
      text('●●●  5G', w - pad - 90 * s, headH * 0.86,
          size: 11, color: const Color(0xCCFFFFFF), maxW: 90, align: TextAlign.right);

      double y = headH + 14 * s;

      // 基本信息
      final info = <List<String>>[
        ['客户名称', bill.partnerName ?? '散客/未指定客户'],
        ['联系电话', (bill.partnerPhone == null || bill.partnerPhone!.isEmpty) ? '未填写' : bill.partnerPhone!],
        ['单据时间', DateFormat('yyyy-MM-dd HH:mm').format(bill.createdAt)],
        ['单据状态', bill.status == 'void' ? '已作废' : (bill.unpaid <= 0.001 ? '已结清' : '未结清')],
      ];
      for (final kv in info) {
        text(kv[0], pad, y, size: 14, color: const Color(0xFF6B7280));
        text(kv[1], pad + 88 * s, y, size: 14, maxW: w - pad * 2 - 88 * s);
        y += 26 * s;
      }

      y += 6 * s;
      final line = Paint()
        ..color = const Color(0xFFE5E7EB)
        ..strokeWidth = 1.2 * s;
      canvas.drawLine(Offset(pad, y), Offset(w - pad, y), line);
      y += 14 * s;

      // 商品名 + 规格同排一行，规格用更小的灰字
      void richName(String name, String? spec, double x, double y0,
          {double size = 14, double maxW = 122}) {
        final base = TextStyle(
            fontSize: size * s, color: const Color(0xFF1F2937));
        final sp = TextSpan(
          children: [
            TextSpan(text: name, style: base),
            if (spec != null && spec.isNotEmpty)
              TextSpan(
                text: spec,
                style: TextStyle(
                    fontSize: (size - 3.0) * s,
                    color: const Color(0xFF9CA3AF)),
              ),
          ],
        );
        final tp = TextPainter(
          text: sp,
          textDirection: ui.TextDirection.ltr,
          maxLines: 1,
          ellipsis: '...',
        );
        tp.layout(maxWidth: maxW * s);
        tp.paint(canvas, Offset(x, y0));
      }

      // 明细表头
      final double cPrice = pad + 138 * s;
      final double cQty = pad + 208 * s;
      final double cAmt = pad + 268 * s;
      final double amtW = w - pad - cAmt;
      text('商品', pad, y, size: 13, color: const Color(0xFF6B7280));
      text('单价', cPrice, y, size: 13, color: const Color(0xFF6B7280));
      text('数量', cQty, y, size: 13, color: const Color(0xFF6B7280));
      text('金额', cAmt, y,
          size: 13, color: const Color(0xFF6B7280), maxW: 90, align: TextAlign.right);
      y += 22 * s;
      canvas.drawLine(Offset(pad, y), Offset(w - pad, y), line);
      y += 10 * s;

      if (items.isEmpty) {
        text('无明细', pad, y, size: 14, color: const Color(0xFF9CA3AF));
        y += rowH;
      } else {
        final double fs = rowH < 22 * s ? 12.0 : 14.0;
        for (final it in items.where((e) => !e.isGift)) {
          // 商品名一行，规格小字放在商品名下方一行；右侧 单价 / 数量 / 金额
          final bool hasSpec =
              it.spec != null && it.spec!.trim().isNotEmpty;
          // === 商品缩略图：商品名左侧 26x26 圆角小图 ===
          final double thumbS = 26 * s;
          final double thumbTop = y - 2 * s;
          final Rect thumbRect =
              Rect.fromLTWH(pad, thumbTop, thumbS, thumbS);
          final RRect thumbRR = RRect.fromRectAndRadius(
              thumbRect, Radius.circular(4 * s));
          final ui.Image? timg = thumbs[it.productId];
          if (timg != null) {
            canvas.save();
            canvas.clipRRect(thumbRR);
            // 等比裁切铺满小方框
            final double iw = timg.width.toDouble();
            final double ih = timg.height.toDouble();
            final double ratio = iw / ih;
            Rect src;
            if (ratio > 1) {
              final double cut = iw * (1 - 1 / ratio) / 2;
              src = Rect.fromLTWH(cut, 0, iw - cut * 2, ih);
            } else if (ratio < 1) {
              final double cut = ih * (1 - ratio) / 2;
              src = Rect.fromLTWH(0, cut, iw, ih - cut * 2);
            } else {
              src = Rect.fromLTWH(0, 0, iw, ih);
            }
            canvas.drawImageRect(
                timg, src, thumbRect, Paint()..filterQuality = FilterQuality.medium);
            canvas.restore();
          } else {
            // 无图占位：浅灰底
            canvas.drawRRect(thumbRR, fill(const Color(0xFFE5E7EB)));
          }
          final double nameX = pad + thumbS + 6 * s;
          final double nameW = 132 - (thumbS / s) - 6;
          richName(it.productName, null, nameX, y, size: fs, maxW: nameW);
          if (hasSpec) {
            text(it.spec!, nameX, y + (fs + 6) * s,
                size: fs - 3.0,
                color: const Color(0xFF9CA3AF),
                maxW: nameW);
          }
          text('¥' + _money.format(it.price), cPrice, y,
              size: fs, maxW: 70);
          text('${_qty(it.qty)}${it.unit}', cQty, y, size: fs, maxW: 60);
          text('¥' + _money.format(it.qty * it.price), cAmt, y,
              size: fs, maxW: 90, align: TextAlign.right,
              weight: FontWeight.w600);
          y += hasSpec ? rowH + 16 * s : rowH;
          // 赠品提示：该主商品名下的赠送数量（橙字）
          final double giftQty = items
              .where((e) =>
                  e.isGift &&
                  e.productId == it.productId &&
                  (e.spec ?? '') == (it.spec ?? ''))
              .fold<double>(0, (a, b) => a + b.qty);
          // 赠品提示已移除，不再画「赠送」行
          if (false && giftQty > 0) {
            text('' , pad, y, size: fs - 2.0, maxW: 200);
            y += rowH * 0.85;
          }
        }
      }

      y += 6 * s;
      canvas.drawLine(Offset(pad, y), Offset(w - pad, y), line);
      y += 12 * s;
      final totalQty = items.fold<double>(0, (a, b) => a + b.qty);

      // === 表格合计区（原顶部金额卡内容并入此处）===
      final double sumH = 78 * s;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(pad, y, w - pad * 2, sumH), Radius.circular(10 * s)),
        fill(const Color(0xFFF3F4F6)),
      );
      text('合计金额', pad + 16 * s, y + 12 * s,
          size: 12, color: const Color(0xFF6B7280));
      text('¥' + _money.format(bill.totalAmount), pad + 16 * s, y + 30 * s,
          size: 26, weight: FontWeight.bold, color: const Color(0xFFDC2626));
      text(
          '数量 ' +
              _qty(totalQty) +
              ' · 品类 ' +
              items.where((e) => !e.isGift).length.toString(),
          pad + 16 * s, y + 62 * s,
          size: 12, color: const Color(0xFF6B7280));
      text('已收 ¥' + _money.format(bill.paidAmount),
          w - pad - 176 * s, y + 16 * s,
          size: 13, color: const Color(0xFF6B7280), maxW: 160, align: TextAlign.right);
      text('未收 ¥' + _money.format(bill.unpaid),
          w - pad - 176 * s, y + 44 * s,
          size: 13,
          color: bill.unpaid > 0.001 ? const Color(0xFFDC2626) : const Color(0xFF16A34A),
          maxW: 160, align: TextAlign.right);
      y += sumH + 14 * s;

      // 应收金额条（醒目）—— 放在落款区下方
      final double barH = 44 * s;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(pad, y, w - pad * 2, barH), Radius.circular(10 * s)),
        fill(const Color(0xFFFEF2F2)),
      );
      text('本单应收金额', pad + 16 * s, y + 13 * s,
          size: 14, color: const Color(0xFF991B1B));
      text('¥' + _money.format(bill.unpaid),
          pad + 16 * s, y + 8 * s,
          size: 22, weight: FontWeight.bold, color: const Color(0xFFDC2626),
          maxW: w - pad * 2 - 32 * s, align: TextAlign.right);
      y += barH + 10 * s;

      // 页脚：内容短则吸底，内容长则紧跟内容并留安全间距（必要时再加长图片）
      final double footNeed = y + 16 * s + 62 * s;
      if (footNeed > h) {
        final double oldH = h;
        h = footNeed + 12 * s;
        // 图片被加长时补画白色背景，避免底部出现透明区域
        canvas.drawRect(
            Rect.fromLTWH(0, oldH, w, h - oldH), fill(const Color(0xFFFFFFFF)));
      }
      final double footY = (h - 62 * s) > y ? (h - 62 * s) : y;
      text('本单由 ${shopName} 开具，如有疑问请联系店家',
          pad, footY, size: 12, color: const Color(0xFF9CA3AF), maxW: w - pad * 2);
      text('打印时间 ' + DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()),
          pad, footY + 20 * s, size: 12, color: const Color(0xFF9CA3AF), maxW: w - pad * 2);

      final picture = recorder.endRecording();
      final img = await picture.toImage(w.toInt(), h.toInt());
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      picture.dispose();
      return bytes?.buffer.asUint8List();
    } catch (e) {
      debugPrint('buildBillImage error: ' + e.toString());
      return null;
    }
  }

  static String _qty(double q) {
    if (q == q.roundToDouble()) return q.toInt().toString();
    return q.toStringAsFixed(2);
  }

  /// 生成「分享卡片」图片并返回路径（顶部店名/数量/客户/红色金额 + 单号 + 蓝色链接）
  static Future<String?> buildShareCardFile({
    required Bill bill,
    required Map<String, dynamic> shop,
  }) async {
    try {
      const double W = 1080;
      const double H = 760;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, W, H));
      Paint fill(Color c) => Paint()..color = c;

      // 背景
      canvas.drawRect(const Rect.fromLTWH(0, 0, W, H), fill(const Color(0xFFF5F5F5)));
      // 卡片（整张图即卡片）
      canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, W, H), const Radius.circular(48)),
          fill(const Color(0xFFFFFFFF)));

      void drawText(
        String str,
        double x,
        double y,
        double size,
        Color color, {
        FontWeight weight = FontWeight.w500,
        double maxWidth = 0,
      }) {
        final tp = TextPainter(
          text: TextSpan(
              text: str,
              style: TextStyle(
                  fontSize: size,
                  color: color,
                  fontWeight: weight,
                  height: 1.15)),
          textDirection: ui.TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…',
        );
        tp.layout(maxWidth: maxWidth > 0 ? maxWidth : W - 140);
        tp.paint(canvas, Offset(x, y));
      }

      const double x = 70;
      final shopName = (shop['name'] ?? '本店').toString();
      final title = '$shopName-${bill.typeLabel}';

      // 标题（过长则拆两行）
      double y = 80;
      final tpT = TextPainter(
          text: TextSpan(
              text: title,
              style: const TextStyle(
                  fontSize: 48, color: Color(0xFF222222), fontWeight: FontWeight.w700)),
          textDirection: ui.TextDirection.ltr,
          maxLines: 2)
        ..layout(maxWidth: W - 140);
      tpT.paint(canvas, const Offset(x, 80));
      y = 80 + tpT.height + 22;

      // 数量
      int kinds = 0;
      double qty = 0;
      for (final it in bill.items) {
        if (it.isGift && (it.qty ?? 0) > 0) continue;
        kinds += 1;
        qty += (it.qty ?? 0);
      }
      final qtyText = qty == qty.roundToDouble()
          ? qty.round().toString()
          : qty.toStringAsFixed(2);
      drawText('商品数量：共$kinds种$qtyText件', x, y, 40, const Color(0xFF666666));
      y += 64;

      // 客户（发给谁写谁）
      final pn = (bill.partnerName ?? '').trim();
      final cust = (pn.isEmpty || pn == '散客') ? '散客' : pn;
      drawText('客户名称：$cust', x, y, 40, const Color(0xFF666666));
      y += 64;

      // 商品金额（一行）
      drawText('商品金额：', x, y, 42, const Color(0xFF666666));
      drawText('¥' + _money.format(bill.totalAmount), x + 210, y - 12, 68,
          const Color(0xFFE11D2E),
          weight: FontWeight.w700, maxWidth: W - 140 - 210);
      y += 96;

      // 金额下面：本单链接（蓝色）
      final link = '$shareBaseUrl/?no=${Uri.encodeComponent(bill.billNo)}';
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x, y - 12, W - 140, 126), const Radius.circular(18)),
          fill(const Color(0xFFF1F7FF)));
      drawText(link, x + 22, y + 24, 44, const Color(0xFF1A6FD6),
          weight: FontWeight.w700, maxWidth: W - 140 - 44);
      y += 150;

      // 单号
      drawText('单号：${bill.billNo}', x, y, 32, const Color(0xFF999999));
      y += 62;

      // 底部红条：徽标（红底圆角方 + 白色手提袋提手 + 两行白字） + 逸辰iShop手机版
      canvas.drawRect(
          const Rect.fromLTWH(0, H - 92, W, 92), fill(const Color(0xFFE11D2E)));
      // ---- 徽标：约 72x72，白色描边圆角方，内含提手与两行白字 ----
      const double bS = 72;
      final double bTop = H - 92 + (92 - bS) / 2;
      final RRect bRR = RRect.fromRectAndRadius(
          const Rect.fromLTWH(0, 0, bS, bS), const Radius.circular(14));
      final Paint bStroke = Paint()
        ..color = const Color(0xFFFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4;
      // 文字排版先量出来，用于整体居中
      final tpB = TextPainter(
          text: const TextSpan(
              text: '逸辰iShop手机版',
              style: TextStyle(
                  fontSize: 34,
                  color: Color(0xFFFFFFFF),
                  fontWeight: FontWeight.w600)),
          textDirection: ui.TextDirection.ltr,
          maxLines: 1)
        ..layout(maxWidth: W - 140);
      const double gap = 18;
      final double groupW = bS + gap + tpB.width;
      final double startX = (W - groupW) / 2;
      final double bLeft = startX;

      // 徽标底：白色半透明圆角方 + 白色描边
      canvas.drawRRect(
          bRR.shift(Offset(bLeft, bTop)),
          Paint()..color = const Color(0x33FFFFFF));
      canvas.drawRRect(bRR.shift(Offset(bLeft, bTop)), bStroke);

      // 提手：白色拱形（半圆 + 两条竖脚），位于徽标上半部
      final double cx = bLeft + bS / 2;
      final double handleR = 15;
      final double handleTop = bTop + 16;
      final Paint hPaint = Paint()
        ..color = const Color(0xFFFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round;
      final Path hPath = Path();
      hPath.moveTo(cx - handleR, handleTop + 14);
      hPath.lineTo(cx - handleR, handleTop + 6);
      hPath.arcToPoint(Offset(cx + handleR, handleTop + 6),
          radius: const Radius.circular(15), clockwise: true);
      hPath.lineTo(cx + handleR, handleTop + 14);
      canvas.drawPath(hPath, hPaint);

      // 袋身：白色圆角矩形（浅色描边，与底色相近）
      final RRect bagRR = RRect.fromRectAndRadius(
          Rect.fromLTWH(bLeft + 14, bTop + 28, bS - 28, 30),
          const Radius.circular(7));
      canvas.drawRRect(bagRR, hPaint);

      // 袋内两行白字：逸辰 / iShop
      final tpL1 = TextPainter(
          text: const TextSpan(
              text: '逸辰',
              style: TextStyle(
                  fontSize: 17,
                  color: Color(0xFFFFFFFF),
                  fontWeight: FontWeight.w700,
                  height: 1.0)),
          textDirection: ui.TextDirection.ltr,
          maxLines: 1)
        ..layout();
      tpL1.paint(canvas,
          Offset(cx - tpL1.width / 2, bTop + 32));

      final tpL2 = TextPainter(
          text: const TextSpan(
              text: 'iShop',
              style: TextStyle(
                  fontSize: 14,
                  color: Color(0xFFFFFFFF),
                  fontWeight: FontWeight.w600,
                  height: 1.0)),
          textDirection: ui.TextDirection.ltr,
          maxLines: 1)
        ..layout();
      tpL2.paint(canvas, Offset(cx - tpL2.width / 2, bTop + 50));

      // 文字跟随徽标右侧，与徽标垂直居中
      tpB.paint(canvas,
          Offset(bLeft + bS + gap, H - 92 + (92 - tpB.height) / 2));

      final picture = recorder.endRecording();
      final img = await picture.toImage(W.toInt(), H.toInt());
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) return null;
      final bytes = bd.buffer.asUint8List();
      final dir = await getTemporaryDirectory();
      final safeNo = bill.billNo.replaceAll('/', '-');
      final f = File(dir.path + '/share_card_' + safeNo + '.png');
      await f.writeAsBytes(bytes, flush: true);
      return f.path;
    } catch (e) {
      debugPrint('[shareCard] fail: $e');
      return null;
    }
  }

  /// 生成单据图片文件并返回路径
  static Future<String?> buildBillImageFile({
    required Bill bill,
    required Map<String, dynamic> shop,
  }) async {
    final bytes = await buildBillImage(bill: bill, shop: shop);
    if (bytes == null) return null;
    final dir = await getTemporaryDirectory();
    final safeNo = bill.billNo.replaceAll('/', '-');
    final f = File(dir.path + '/bill_' + safeNo + '.png');
    await f.writeAsBytes(bytes, flush: true);
    return f.path;
  }

  // ======================================================
  // 3. PDF 小票：生成 + 系统打印/分享
  // ======================================================

  /// 加载支持中文的字体（多次调用只下载一次）
  static pw.Font? _cjkFont;

  static Future<pw.Font> _loadCjkFont() async {
    final cached = _cjkFont;
    if (cached != null) return cached;
    // NotoSansSC 覆盖简体中文，printing 包内置下载 + 磁盘缓存
    final font = await PdfGoogleFonts.notoSansSCRegular();
    _cjkFont = font;
    return font;
  }

  static Future<Uint8List> buildPdf({
    required Bill bill,
    required Map<String, dynamic> shop,
  }) async {
    final doc = pw.Document();
    final font = await _loadCjkFont();
    final theme = pw.ThemeData.withFont(base: font, bold: font);

    final shopName = shop['name'] ?? '本店';
    final phone = shop['phone']?.toString() ?? '';
    final addr = shop['address']?.toString() ?? '';
    final footer = shop['footer_text'] ?? '谢谢惠顾，欢迎再次光临';

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll80,
        margin: const pw.EdgeInsets.all(10),
        theme: theme,
        build: (ctx) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Center(
                child: pw.Text(shopName,
                    style: pw.TextStyle(
                        fontSize: 14, fontWeight: pw.FontWeight.bold)),
              ),
              pw.SizedBox(height: 4),
              pw.Center(
                  child: pw.Text(bill.typeLabel,
                      style: const pw.TextStyle(fontSize: 10))),
              pw.SizedBox(height: 6),
              pw.Divider(),
              _kv('单号', bill.billNo),
              _kv('日期',
                  DateFormat('yyyy-MM-dd HH:mm').format(bill.createdAt.toLocal())),
              if (bill.partnerName != null) _kv('客户', bill.partnerName!),
              pw.Divider(),
              ...bill.items.map((it) {
                final name =
                    it.spec != null ? '${it.productName}(${it.spec})' : it.productName;
                return pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 2),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(name, style: const pw.TextStyle(fontSize: 9)),
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text(
                              '${it.qty}${it.unit} x ${_money.format(it.price)}',
                              style: const pw.TextStyle(
                                  fontSize: 8, color: PdfColors.grey700)),
                          pw.Text('¥${_money.format(it.amount)}',
                              style: const pw.TextStyle(fontSize: 9)),
                        ],
                      ),
                    ],
                  ),
                );
              }),
              pw.Divider(),
              _kv('合计', '¥${_money.format(bill.totalAmount)}', bold: true),
              _kv('已付', '¥${_money.format(bill.paidAmount)}'),
              if (bill.unpaid > 0) _kv('欠款', '¥${_money.format(bill.unpaid)}'),
              if (bill.remark != null && bill.remark!.isNotEmpty)
                _kv('备注', bill.remark!),
              pw.Divider(),
              if (phone.isNotEmpty)
                pw.Text('电话：$phone', style: const pw.TextStyle(fontSize: 8)),
              if (addr.isNotEmpty)
                pw.Text('地址：$addr', style: const pw.TextStyle(fontSize: 8)),
              pw.SizedBox(height: 6),
              pw.Center(
                  child: pw.Text(footer,
                      style: const pw.TextStyle(fontSize: 8))),
            ],
          );
        },
      ),
    );
    return doc.save();
  }

  static pw.Widget _kv(String k, String v, {bool bold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(k,
              style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: bold ? pw.FontWeight.bold : null)),
          pw.Text(v,
              style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: bold ? pw.FontWeight.bold : null)),
        ],
      ),
    );
  }

  /// 分享 PDF
  static Future<void> shareAsPdf({
    required Bill bill,
    required Map<String, dynamic> shop,
  }) async {
    final bytes = await buildPdf(bill: bill, shop: shop);
    final dir = await getTemporaryDirectory();
    final safeNo = bill.billNo.replaceAll('/', '-');
    final file = File('${dir.path}/$safeNo.pdf');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/pdf')],
      text: '${bill.typeLabel}-${bill.billNo}',
    );
  }

  /// 打印 / 另存 PDF
  static Future<void> printPdf({
    required Bill bill,
    required Map<String, dynamic> shop,
  }) async {
    final bytes = await buildPdf(bill: bill, shop: shop);
    await Printing.layoutPdf(
      onLayout: (f) async => bytes,
      name: bill.billNo.replaceAll('/', '-'),
    );
  }
}
