import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'scan_result.dart';
import 'product_analyzer.dart';
/// OCR service: pick image then recognize Chinese text
class OcrService {
  static final ImagePicker _picker = ImagePicker();
  static TextRecognizer? _recognizer;
  static String? lastError;
  static TextRecognizer get _rec =>
      _recognizer ??= TextRecognizer(script: TextRecognitionScript.chinese);
  static Future<String?> captureAndRecognize() async {
    lastError = null;
    XFile? f;
    try {
      f = await _picker.pickImage(source: ImageSource.camera, imageQuality: 85);
    } catch (e) {
      lastError = 'CAMERA_UNAVAILABLE';
      return null;
    }
    if (f == null) return null;
    return _recognizeFile(f.path);
  }
  static Future<String?> pickAndRecognize() async {
    lastError = null;
    XFile? f;
    try {
      f = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
    } catch (e) {
      lastError = 'GALLERY_FAIL:$e';
      return null;
    }
    if (f == null) return null;
    return _recognizeFile(f.path);
  }
  /// 只取图不识别：返回图片路径（相机或相册）。取消返回 null。
  static Future<String?> captureImagePath() async {
    lastError = null;
    try {
      final f = await _picker.pickImage(source: ImageSource.camera, imageQuality: 85);
      if (f == null) return null;
      return f.path;
    } catch (e) {
      lastError = 'CAMERA_UNAVAILABLE';
      return null;
    }
  }

  /// 只取图不识别：从相册选。取消返回 null。
  static Future<String?> pickImagePath() async {
    lastError = null;
    try {
      final f = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
      if (f == null) return null;
      return f.path;
    } catch (e) {
      lastError = 'GALLERY_FAIL:$e';
      return null;
    }
  }

  static Future<String?> _recognizeFile(String path) async {
    final r = await recognizeStructured(path);
    if (r == null) return null;
    final t = r.rawText.trim();
    if (t.isEmpty) {
      lastError = 'NO_TEXT';
      return null;
    }
    return t;
  }

  /// 结构化识别：保留每一行的文字、字号、在图片里的相对位置。
  /// [path] 图片路径。返回 [ScanText]，失败返回 null 并写 lastError。
  static Future<ScanText?> recognizeStructured(String path) async {
    lastError = null;
    try {
      final input = InputImage.fromFilePath(path);
      final result = await _rec.processImage(input);
      double imgW = 1.0;
      double imgH = 1.0;
      for (final b in result.blocks) {
        for (final ln in b.lines) {
          final r = ln.boundingBox.right;
          final bt = ln.boundingBox.bottom;
          if (r > imgW) imgW = r;
          if (bt > imgH) imgH = bt;
        }
      }
      if (imgW <= 1.0) imgW = 1000.0;
      if (imgH <= 1.0) imgH = 1000.0;
      final lines = <ScanLine>[];
      for (final block in result.blocks) {
        for (final line in block.lines) {
          final txt = line.text.trim();
          if (txt.isEmpty) continue;
          final box = line.boundingBox;
          double fontSize = 0;
          for (final el in line.elements) {
            final h = el.boundingBox.height;
            if (h > fontSize) fontSize = h;
          }
          if (fontSize <= 0) fontSize = box.height;
          lines.add(ScanLine(
            text: txt,
            x: box.left / imgW,
            y: box.top / imgH,
            w: box.width / imgW,
            h: box.height / imgH,
            fontSize: fontSize,
          ));
        }
      }
      final scan = ScanText(
        rawText: result.text.trim(),
        lines: lines,
        imageWidth: imgW,
        imageHeight: imgH,
      );
      if (scan.rawText.isEmpty) lastError = 'NO_TEXT';
      return scan;
    } catch (e) {
      lastError = 'OCR_FAIL:$e';
      return null;
    }
  }
  /// 从任意文本里抽取手机号（11 位，1 开头）
  static List<String> extractPhones(String text) {
    final reg = RegExp(r'1[3-9]\d{9}');
    final out = <String>[];
    final flat = text.replaceAll(RegExp(r'[\s-]'), '');
    for (final m in reg.allMatches(flat)) {
      final p = m.group(0)!;
      if (!out.contains(p)) out.add(p);
    }
    return out;
  }

  /// 解析「客户」文本：返回 名称/电话/地址 候选
  static Map<String, String> parsePartner(String text) {
    final lines = text
        .split(RegExp(r'[\r\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final phones = extractPhones(text);
    final String phone = phones.isNotEmpty ? phones.first : '';

    String name = '';
    for (final l in lines) {
      final cleaned = l
          .replaceAll(RegExp(r'1[3-9]\d{9}'), '')
          .replaceAll(RegExp(r'[\s-:]'), '')
          .trim();
      if (cleaned.isEmpty) continue;
      if (RegExp(r'^[\d.]+$').hasMatch(cleaned)) continue;
      if (cleaned.length >= name.length && cleaned.length <= 30) name = cleaned;
    }
    if (name.isEmpty && lines.isNotEmpty) name = lines.first;

    String addr = '';
    for (final l in lines) {
      if (l == name) continue;
      if (RegExp(r'(省|市|县|区|镇|街道|路|村|广场|大厦|小区|花园|商厦)').hasMatch(l) &&
          !RegExp(r'^1[3-9]\d{9}$').hasMatch(l)) {
        addr = l;
        break;
      }
    }

    String contact = '';
    final cnPrefix = RegExp(r'^联[系聚绪]?人[:：]?');
    for (final l in lines) {
      final m = RegExp(r'联[系聚绪]?人[:：]?([\u4e00-\u9fa5]{2,6})').firstMatch(l);
      if (m != null) {
        contact = m.group(1)!;
        break;
      }
    }
    if (contact.isEmpty) {
      for (final l in lines) {
        if (l == name) continue;
        if (RegExp(r'1[3-9]\d{9}').hasMatch(l)) continue;
        final raw = l.replaceAll(cnPrefix, '').replaceAll(RegExp(r'[\d:\s]'), '').trim();
        if (RegExp(r'^[一-龥]{2,4}$').hasMatch(raw) &&
            !RegExp(r'(省|市|县|区|镇|街道|路|村|广场|大厦|小区|花园|商厦|公司|店|美妆|化妆|日化)').hasMatch(raw)) {
          contact = raw;
          break;
        }
      }
    }

    return {'name': name, 'contact': contact, 'phone': phone, 'address': addr};
  }

  /// 解析「商品」文本：返回 名称/条码/规格/价格 候选
  static Map<String, String> parseProduct(String text) {
    final lines = text
        .split(RegExp(r'[\r\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final barcodeMatch =
        RegExp(r'\d{8,14}').firstMatch(text.replaceAll(' ', ''));
    final String barcode = barcodeMatch?.group(0) ?? '';

    String name = '';
    for (final l in lines) {
      final hasChinese = RegExp(r'[\u4e00-\u9fa5]').hasMatch(l);
      if (!hasChinese) continue;
      if (l.length < 3) continue;
      if (l.length > name.length) name = l;
    }
    if (name.isEmpty && lines.isNotEmpty) name = lines.first;

    String price = '';
    final pm = RegExp(r'[¥￥]\s*(\d+(?:\.\d{1,2})?)').firstMatch(text);
    if (pm != null) {
      price = pm.group(1)!;
    } else if (barcode.isEmpty) {
      final nm = RegExp(r'\d+\.\d{1,2}').firstMatch(text);
      if (nm != null) price = nm.group(0)!;
    }

    String spec = '';
    final sm = RegExp(r'\d+\s*(ml|mL|ML|g|G|克|毫升|支|瓶|片|包|袋|盒|套)')
        .firstMatch(text);
    if (sm != null) spec = sm.group(0)!;

    return {
      'name': name,
      'barcode': barcode,
      'price': price,
      'spec': spec,
      'raw': text
    };
  }

  /// 拍照/相册识别 + 智能解析一步到位。
  /// 返回 null 表示识别失败（具体原因见 lastError）。
  static Future<ProductHit?> analyzeProduct(String path,
      {String? barcodeOverride}) async {
    final scan = await recognizeStructured(path);
    if (scan == null) return null;
    return ProductAnalyzer.analyze(scan, barcodeOverride: barcodeOverride);
  }
}
