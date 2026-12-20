import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../models/bill.dart';

/// 销售单 / 采购单的分享中心：
/// 文字、图片、PDF、系统打印、二维码 —— 全部出口都从这里走。
class ReceiptService {
  static final NumberFormat _money = NumberFormat('#,##0.00');

  // ======================================================
  // 1. 纯文字清单（适合微信聊天气泡直接发）
  // ======================================================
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

  /// 分享文字清单
  static Future<void> shareAsText({
    required Bill bill,
    required Map<String, dynamic> shop,
  }) async {
    final text = buildTextReceipt(bill: bill, shop: shop);
    await Share.share(
      text,
      subject: '${bill.typeLabel}-${bill.billNo}',
    );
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
