import 'package:flutter/material.dart';
import '../services/scan_result.dart';

/// 扫描结果确认页：把识别出的字段连同可信度列出来，用户勾选后才填进表单。
///
/// 返回 Map<String, String>，key 为字段内部名（name/barcode/spec/sale/whole/buy/brand/unit/category），
/// value 为要写入的值。用户全部取消或返回时返回 null。
class ScanConfirmPage extends StatefulWidget {
  final ProductHit hit;
  final String? imagePath;
  const ScanConfirmPage({super.key, required this.hit, this.imagePath});

  @override
  State<ScanConfirmPage> createState() => _ScanConfirmPageState();
}

class _ScanConfirmPageState extends State<ScanConfirmPage> {
  static const _red = Color(0xFFE11D2E);

  // 内部字段名与显示名的对应（顺序即展示顺序）
  static const List<List<String>> _fields = [
    ['name', '商品名称'],
    ['barcode', '条形码'],
    ['spec', '规格'],
    ['sale', '零售价'],
    ['whole', '批发价'],
    ['buy', '进价'],
    ['brand', '品牌'],
    ['unit', '单位'],
    ['category', '分类'],
  ];

  final Map<String, bool> _checked = {};
  final Map<String, String> _values = {};
  final Map<String, TextEditingController> _ctrls = {};

  @override
  void initState() {
    super.initState();
    for (final f in _fields) {
      final key = f[0];
      final hit = _hitOf(key);
      _values[key] = hit.value;
      _ctrls[key] = TextEditingController(text: hit.value);
      // 只有识别出来且有基本可信度的才默认勾选
      _checked[key] = hit.usable && hit.score >= 0.5;
    }
  }

  FieldHit _hitOf(String key) {
    final h = widget.hit;
    switch (key) {
      case 'name':
        return h.name;
      case 'barcode':
        return h.barcode;
      case 'spec':
        return h.spec;
      case 'sale':
        return h.salePrice;
      case 'whole':
        return h.wholePrice;
      case 'buy':
        return h.buyPrice;
      case 'brand':
        return h.brand;
      case 'unit':
        return h.unit;
      case 'category':
        return h.category;
    }
    return ProductHit.none();
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Color _levelColor(double s) {
    if (s >= 0.75) return const Color(0xFF16A34A);
    if (s >= 0.5) return const Color(0xFFF59E0B);
    return const Color(0xFF9CA3AF);
  }

  void _apply() {
    final out = <String, String>{};
    for (final f in _fields) {
      final key = f[0];
      if (_checked[key] != true) continue;
      final v = _ctrls[key]!.text.trim();
      if (v.isEmpty) continue;
      out[key] = v;
    }
    if (out.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('没有勾选任何字段')),
      );
      return;
    }
    Navigator.of(context).pop(out);
  }

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    for (final f in _fields) {
      final key = f[0];
      final label = f[1];
      final hit = _hitOf(key);
      final usable = hit.usable;
      items.add(_fieldRow(key, label, hit, usable));
    }
    final checkedCount = _checked.values.where((e) => e).length;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F8),
      appBar: AppBar(
        backgroundColor: _red,
        foregroundColor: Colors.white,
        title: const Text('扫描结果确认'),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(
              children: [
                const Icon(Icons.info_outline, size: 18, color: Color(0xFF6B7280)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '灰色项表示没识别出或不确信，可以手动填写后再勾选。',
                    style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: items,
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        side: BorderSide(color: Colors.grey.shade300),
                        foregroundColor: Colors.grey.shade700,
                      ),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: _apply,
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        backgroundColor: _red,
                        foregroundColor: Colors.white,
                      ),
                      child: Text('应用选中（$checkedCount 项）'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _fieldRow(String key, String label, FieldHit hit, bool usable) {
    final checked = _checked[key] ?? false;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 5, 12, 5),
      decoration: BoxDecoration(
        color: usable ? Colors.white : const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.fromLTRB(6, 8, 12, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Checkbox(
            value: checked,
            activeColor: _red,
            onChanged: (v) => setState(() => _checked[key] = v ?? false),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(label,
                        style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey.shade700,
                            fontWeight: FontWeight.w500)),
                    const SizedBox(width: 8),
                    if (usable)
                      Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: _levelColor(hit.score).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '可信度${hit.levelText}',
                          style: TextStyle(
                              fontSize: 10.5,
                              color: _levelColor(hit.score),
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                    if (!usable)
                      Text('未识别，可手填',
                          style: TextStyle(
                              fontSize: 10.5, color: Colors.grey.shade500)),
                  ],
                ),
                const SizedBox(height: 2),
                TextField(
                  controller: _ctrls[key],
                  style: const TextStyle(fontSize: 15),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: usable ? '' : '点这里手动输入',
                    hintStyle:
                        TextStyle(fontSize: 13, color: Colors.grey.shade400),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 4),
                  ),
                  onChanged: (v) => setState(() {
                    if (v.trim().isNotEmpty && _checked[key] != true) {
                      _checked[key] = true;
                    }
                  }),
                ),
                if (hit.reason.isNotEmpty)
                  Text(
                    hit.reason,
                    style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
