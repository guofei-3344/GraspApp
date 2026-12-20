
/// 识别出的一行文字（含位置与字号，用于智能判断哪一行是商品名）
class ScanLine {
  final String text;
  final double x;
  final double y;
  final double w;
  final double h;
  final double fontSize;
  const ScanLine({
    required this.text,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.fontSize,
  });

  double get cx => x + w / 2;
  double get cy => y + h / 2;
}

/// 一次结构化识别结果
class ScanText {
  final String rawText;
  final List<ScanLine> lines;
  final double imageWidth;
  final double imageHeight;
  const ScanText({
    required this.rawText,
    required this.lines,
    required this.imageWidth,
    required this.imageHeight,
  });

  bool get isEmpty => rawText.trim().isEmpty;

  /// 纯文本版本（没有位置信息时退化成按行切分）
  static ScanText fromPlainText(String text) {
    final ls = <ScanLine>[];
    final src = text.split(RegExp(r'[\r\n]+'));
    var i = 0;
    for (final raw in src) {
      final t = raw.trim();
      if (t.isEmpty) continue;
      ls.add(ScanLine(
        text: t,
        x: 0.1,
        y: ls.isEmpty ? 0.2 : 0.2 + i * 0.04,
        w: 0.8,
        h: 0.03,
        fontSize: t.length <= 12 ? 40 : 24,
      ));
      i++;
    }
    return ScanText(rawText: text, lines: ls, imageWidth: 1, imageHeight: 1);
  }
}

/// 单个字段的识别候选：值 + 可信度(0~1) + 来源说明
class FieldHit {
  final String value;
  final double score;
  final String reason;
  const FieldHit(this.value, this.score, this.reason);

  bool get usable => value.trim().isNotEmpty;

  /// 可信度分档文字，给界面显示
  String get levelText {
    if (score >= 0.75) return '高';
    if (score >= 0.5) return '中';
    return '低';
  }
}

/// 商品扫描结果：每个字段带可信度，供确认页勾选应用
class ProductHit {
  final FieldHit name;
  final FieldHit barcode;
  final FieldHit spec;
  final FieldHit salePrice;
  final FieldHit wholePrice;
  final FieldHit buyPrice;
  final FieldHit brand;
  final FieldHit unit;
  final FieldHit category;
  final List<ScanLine> lines;
  final String rawText;

  const ProductHit({
    required this.name,
    required this.barcode,
    required this.spec,
    required this.salePrice,
    required this.wholePrice,
    required this.buyPrice,
    required this.brand,
    required this.unit,
    required this.category,
    required this.lines,
    required this.rawText,
  });

  static FieldHit none() => const FieldHit('', 0, '');

  List<MapEntry<String, FieldHit>> get all => [
        MapEntry('商品名称', name),
        MapEntry('条形码', barcode),
        MapEntry('规格', spec),
        MapEntry('零售价', salePrice),
        MapEntry('批发价', wholePrice),
        MapEntry('进价', buyPrice),
        MapEntry('品牌', brand),
        MapEntry('单位', unit),
        MapEntry('分类', category),
      ];
}
