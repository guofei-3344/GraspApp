import 'scan_result.dart';


/// 商品智能解析器：把「一堆识别文字」变成「有可信度的字段候选」。
///
/// 设计原则：
/// 1. 不硬猜 —— 分数不够就留空，让用户手填，避免把说明书文字塞进商品名。
/// 2. 用位置和字号 —— 商品名通常是图片上半部、字号最大的一行。
/// 3. 用排除词 —— 成分/用法/生产/保质期/执行标准/厂址/电话 等行永远不当名称。
/// 4. 用单位词区分 —— 「50ml」是规格不是价格。
class ProductAnalyzer {
  ProductAnalyzer._();

  // ---------- 排除词（包装上的无效信息） ----------
  static final List<String> _noiseWords = [
    '净含量', '净重', '规格型号', '成分', '成份', '配料', '功效', '用途', '用法',
    '使用方法', '注意事项', '温馨提示', '保存方法', '储存', '贮存', '保质期',
    '生产日期', '有效期', '批号', '执行标准', '标准号', '生产许可', '许可证',
    '厂名', '厂址', '地址', '电话', '传真', '网址', '邮编', '服务热线', '客服',
    '制造商', '生产商', '委托方', '受托方', '产地', '原产国', '经销商', '出品',
    '化妆品生产', '卫妆', '备案号', '批准文号', '条形码', '条码', '扫描',
    '合格', '检验', '说明书', '警告', '警示', '儿童', '避免', '请勿', '仅供',
    '外用', '置于', '存放', '通风', '干燥', '本品', '产品', '包装', '见包装',
    '价格', '零售价', '批发价', '促销', '会员', '特价', '优惠',
  ];

  // ---------- 名称里应该有的品类词（命中加分） ----------
  static final List<String> _productWords = [
    '霜', '膏', '液', '水', '乳', '露', '精华', '面膜', '洗面奶', '洁面', '卸妆',
    '口红', '唇釉', '唇膏', '粉底', '气垫', '散粉', '眼影', '眉笔', '睫毛膏',
    '防晒', '隔离', '面膜', '眼霜', '面霜', '乳霜', '柔肤', '爽肤', '原液',
    '洗发', '沐浴', '护发', '身体乳', '香水', '香氛', '手工皂', '精油',
    '发膜', '定型', '甲油', '美甲', '套装', '套盒', '礼盒', '喷雾', '凝胶',
    '凝露', '冻干', '安瓶', '精华水', '水乳', 'BB霜', 'CC霜', '素颜霜',
  ];

  // ---------- 价格前的关键词（让价格更可信） ----------
  static final List<String> _priceHints = [
    '零售价', '建议零售价', '售价', '现价', '价格', '单价', '批发价', '优惠价',
    '会员价', '特价', '¥', '￥', 'RMB', '元',
  ];

  // ---------- 规格单位 ----------
  static final RegExp _specUnit = RegExp(
    r'(ml|mL|ML|Ml|g|G|克|毫克|kg|KG|L|毫升|升|片|支|瓶|包|袋|盒|套|只|枚|对|双|件|抽|卷|条|罐|桶|粒)',
  );

  // ---------- 纯数字/单价类行 ----------
  static final RegExp _moneyRe = RegExp(r'(?<![\d.])(\d{1,6}(?:\.\d{1,2})?)(?![\d.])');

  /// 主入口：分析结构化识别结果
  static ProductHit analyze(ScanText scan, {String? barcodeOverride}) {
    final lines = scan.lines.isEmpty
        ? ScanText.fromPlainText(scan.rawText).lines
        : scan.lines;
    final text = scan.rawText;

    final barcode = _pickBarcode(text, barcodeOverride);
    final spec = _pickSpec(lines);
    final prices = _pickPrices(lines, spec);
    final name = _pickName(lines, spec, prices);
    final brand = _pickBrand(lines, name);
    final unit = _pickUnit(spec);
    final category = _pickCategory(name, text);

    return ProductHit(
      name: name,
      barcode: barcode,
      spec: spec,
      salePrice: prices.$1,
      wholePrice: prices.$2,
      buyPrice: prices.$3,
      brand: brand,
      unit: unit,
      category: category,
      lines: lines,
      rawText: text,
    );
  }

  // ================= 条形码 =================
  static FieldHit _pickBarcode(String text, String? override) {
    if (override != null && override.trim().isNotEmpty) {
      return FieldHit(override.trim(), 1.0, '扫码枪/条码识别');
    }
    // 优先 13 位 EAN13，其次 12/8 位
    final flat = text.replaceAll(RegExp(r'[^0-9]'), ' ');
    final cands = <String>[];
    for (final m in RegExp(r'\d{8,14}').allMatches(flat)) {
      final v = m.group(0)!;
      if (v.length == 13 || v.length == 12 || v.length == 8) cands.add(v);
    }
    if (cands.isEmpty) {
      for (final m in RegExp(r'\d{8,14}').allMatches(flat)) {
        cands.add(m.group(0)!);
      }
    }
    if (cands.isEmpty) return ProductHit.none();
    // 13 位最优先
    cands.sort((a, b) => b.length.compareTo(a.length));
    final v = cands.first;
    final score = v.length == 13 ? 0.85 : (v.length >= 11 ? 0.7 : 0.5);
    return FieldHit(v, score, '数字串 ${v.length} 位');
  }

  // ================= 规格 =================
  static FieldHit _pickSpec(List<ScanLine> lines) {
    final re = RegExp(
      r'(\d+(?:\.\d+)?\s*(?:ml|mL|ML|Ml|g|G|克|毫克|kg|KG|升|毫升|片|支|瓶|包|袋|盒|套|只|枚|对|双|件|抽|卷|条|罐|桶|粒))',
    );
    FieldHit best = ProductHit.none();
    for (final l in lines) {
      final m = re.firstMatch(l.text);
      if (m == null) continue;
      final v = m.group(1)!.replaceAll(' ', '');
      // 若这行主要是规格（长度短），可信度更高
      final ratio = v.length / (l.text.isEmpty ? 1 : l.text.length);
      var score = 0.55 + ratio * 0.35;
      if (_noiseWords.any((w) => l.text.contains(w))) score -= 0.15;
      if (score > best.score) {
        best = FieldHit(v, score.clamp(0.0, 1.0), '含单位「${v.replaceAll(RegExp(r'[0-9.]'), '')}」');
      }
    }
    return best;
  }

  // ================= 价格 =================
  /// 返回 (零售价, 批发价, 进价)
  static (FieldHit, FieldHit, FieldHit) _pickPrices(
    List<ScanLine> lines,
    FieldHit spec,
  ) {
    final found = <_PriceCand>[];

    for (final l in lines) {
      final t = l.text;
      // 跳过明显是规格/条码的行
      if (RegExp(r'^\d{8,14}$').hasMatch(t.replaceAll(' ', ''))) continue;
      final hasHint = _priceHints.any((h) => t.contains(h));
      final hasSpecUnit = _specUnit.hasMatch(t) && !hasHint;

      for (final m in _moneyRe.allMatches(t)) {
        final raw = m.group(1)!;
        final v = double.tryParse(raw);
        if (v == null) continue;
        if (v <= 0 || v > 99999) continue;
        // 前面紧跟单位词（50ml 里的 50）就跳过
        final before = t.substring(0, m.start);
        final after = t.substring(m.end);
        if (hasSpecUnit && (after.trim().isEmpty || after.trim().length <= 2)) {
          continue;
        }
        var score = 0.3;
        if (hasHint) score += 0.35;
        if (before.contains(RegExp(r'[¥￥]'))) score += 0.3;
        if (t.contains('零售') || t.contains('售价') || t.contains('现价')) score += 0.2;
        if (t.contains('批发')) score += 0.2;
        if (t.contains('进价') || t.contains('成本')) score += 0.2;
        if (raw.contains('.')) score += 0.1;
        score = score.clamp(0.0, 1.0);
        found.add(_PriceCand(raw, score, t, v));
      }
    }

    if (found.isEmpty) return (ProductHit.none(), ProductHit.none(), ProductHit.none());

    // 分类：带「批发」的 → 批发价；带「进价/成本」的 → 进价；其余 → 零售
    _PriceCand? whole;
    _PriceCand? buy;
    final retail = <_PriceCand>[];
    for (final c in found) {
      if (c.line.contains('批发')) {
        if (whole == null || c.score > whole.score) whole = c;
      } else if (c.line.contains('进价') || c.line.contains('成本')) {
        if (buy == null || c.score > buy.score) buy = c;
      } else {
        retail.add(c);
      }
    }

    FieldHit saleHit;
    if (retail.isNotEmpty) {
      // 零售价取分数最高；同分取较大值（通常零售≥批发）
      retail.sort((a, b) {
        final s = b.score.compareTo(a.score);
        if (s != 0) return s;
        return b.value.compareTo(a.value);
      });
      final c = retail.first;
      saleHit = FieldHit(c.raw, c.score, c.line.length > 16 ? c.line.substring(0, 16) : c.line);
      // 若零售里还有第二个不同值，作为批发价兜底
      if (whole == null) {
        final others = retail.where((e) => e.raw != c.raw).toList();
        if (others.isNotEmpty) {
          others.sort((a, b) => a.value.compareTo(b.value));
          whole = others.first;
        }
      }
    } else if (whole != null) {
      // 只有批发价，不给零售价乱填
      saleHit = ProductHit.none();
    } else {
      saleHit = ProductHit.none();
    }

    final wholeHit = whole == null
        ? ProductHit.none()
        : FieldHit(whole.raw, (whole.score * 0.95).clamp(0.0, 1.0), '来自「批发」');
    final buyHit = buy == null
        ? ProductHit.none()
        : FieldHit(buy.raw, (buy.score * 0.9).clamp(0.0, 1.0), '来自「进价」');

    return (saleHit, wholeHit, buyHit);
  }

  // ================= 商品名称 =================
  static FieldHit _pickName(
    List<ScanLine> lines,
    FieldHit spec,
    (FieldHit, FieldHit, FieldHit) prices,
  ) {
    if (lines.isEmpty) return ProductHit.none();
    final maxFont = lines.map((e) => e.fontSize).reduce((a, b) => a > b ? a : b);
    _NameCand? best;

    for (final l in lines) {
      final t = l.text.trim();
      if (t.length < 2) continue;
      // 纯数字/纯符号
      if (!RegExp(r'[\u4e00-\u9fa5A-Za-z]').hasMatch(t)) continue;
      // 条码行
      if (RegExp(r'^\d{8,14}$').hasMatch(t.replaceAll(' ', ''))) continue;
      // 与已识别价格/规格完全相同的行
      if (t == spec.value) continue;
      if (t == prices.$1.value || t == prices.$2.value || t == prices.$3.value) {
        continue;
      }

      var score = 0.2;

      // 字号越大越像名称
      final fontRatio = maxFont <= 0 ? 0.0 : l.fontSize / maxFont;
      score += fontRatio * 0.35;

      // 位于图片上半部加分
      if (l.cy < 0.55) {
        score += 0.2;
      } else if (l.cy > 0.8) {
        score -= 0.1;
      }

      // 命中品类词
      final hits = _productWords.where((w) => t.contains(w)).length;
      if (hits > 0) score += 0.25 + (hits - 1) * 0.05;

      // 命中排除词重罚
      final noise = _noiseWords.where((w) => t.contains(w)).length;
      if (noise > 0) score -= 0.35 * noise;

      // 过长（说明书句子）扣分，过短也扣分
      if (t.length > 22) score -= 0.2;
      if (t.length < 3) score -= 0.15;
      // 中文占比高加分
      final cn = RegExp(r'[\u4e00-\u9fa5]').allMatches(t).length;
      final ratio = cn / t.length;
      score += ratio * 0.15;

      // 含价格符号的行不像名称
      if (t.contains(RegExp(r'[¥￥]'))) score -= 0.25;

      score = score.clamp(0.0, 1.0);
      if (best == null || score > best.score) {
        best = _NameCand(t, score, fontRatio);
      }
    }

    if (best == null) return ProductHit.none();
    // 分数太低宁可不填
    if (best.score < 0.35) return ProductHit.none();
    return FieldHit(best.text, best.score, '字号最大、位于上方');
  }

  // ================= 品牌 =================
  static FieldHit _pickBrand(List<ScanLine> lines, FieldHit name) {
    // 显式「品牌:XXX」
    for (final l in lines) {
      final m = RegExp(r'品\s*牌[:：]?\s*([\u4e00-\u9fa5A-Za-z·]{2,12})').firstMatch(l.text);
      if (m != null) return FieldHit(m.group(1)!, 0.9, '包装标注「品牌」');
    }
    // 商品名开头是英文/大写字母品牌的可能性
    final n = name.value.trim();
    if (n.isEmpty) return ProductHit.none();
    final m2 = RegExp(r'^([A-Za-z][A-Za-z0-9·\-\. ]{1,14})\s').firstMatch(n);
    if (m2 != null) {
      return FieldHit(m2.group(1)!.trim(), 0.45, '取自名称开头');
    }
    return ProductHit.none();
  }

  // ================= 单位 =================
  static FieldHit _pickUnit(FieldHit spec) {
    final s = spec.value;
    if (s.isEmpty) return ProductHit.none();
    final unit = s.replaceAll(RegExp(r'[0-9.\s]'), '');
    if (unit.isEmpty) return ProductHit.none();
    final lower = unit.toLowerCase();
    // 容量单位不算「计量单位」，商品单位一般是个/瓶/支/盒
    if (lower == 'ml' || lower == 'g' || lower == 'kg' || lower == 'l' ||
        unit == '毫升' || unit == '克' || unit == '毫克' || unit == '升') {
      // 这类是规格不是销售单位，给个「瓶」的保守建议分数低一些
      return const FieldHit('瓶', 0.4, '按容量单位推测');
    }
    return FieldHit(unit, 0.7, '取自规格单位');
  }

  // ================= 分类 =================
  static FieldHit _pickCategory(FieldHit name, String text) {
    final src = '${name.value} $text';
    final rules = <String, List<String>>{
      '护肤': ['霜', '乳', '水', '精华', '面膜', '洁面', '卸妆', '防晒', '眼霜', '爽肤', '原液', '凝胶', '冻干', '安瓶', '喷雾'],
      '彩妆': ['口红', '唇釉', '唇膏', '粉底', '气垫', '散粉', '眼影', '眉笔', '睫毛膏', '腮红', '遮瑕', 'BB霜', 'CC霜', '素颜霜', '甲油', '美甲'],
      '洗护': ['洗发', '沐浴', '护发', '发膜', '身体乳', '洗手', '洗衣', '牙膏', '香皂', '手工皂', '定型'],
      '香水': ['香水', '香氛', '淡香', '精油', '香薰'],
      '工具': ['刷', '海绵', '粉扑', '化妆棉', '镊子', '指甲刀', '工具'],
    };
    var bestName = '';
    var bestHits = 0;
    rules.forEach((k, words) {
      final hits = words.where((w) => src.contains(w)).length;
      if (hits > bestHits) {
        bestHits = hits;
        bestName = k;
      }
    });
    if (bestHits == 0) return ProductHit.none();
    return FieldHit(bestName, bestHits >= 2 ? 0.7 : 0.5, '命中 $bestHits 个品类关键词');
  }
}

class _PriceCand {
  final String raw;
  final double score;
  final String line;
  final double value;
  _PriceCand(this.raw, this.score, this.line, this.value);
}

class _NameCand {
  final String text;
  final double score;
  final double fontRatio;
  _NameCand(this.text, this.score, this.fontRatio);
}
