import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../models/product.dart';
import '../services/product_service.dart';
import '../utils/exp_util.dart';
import '../utils/format.dart';

/// 到期日编辑弹窗（丙：年-月-日 三列滚轮）
/// specs 为空 = 单规格（只选一个到期日）；否则一行一个规格，各选一个到期日
class ShelfDialog extends StatefulWidget {
  final Product p;
  final List<String> specs;
  const ShelfDialog({super.key, required this.p, required this.specs});
  @override
  State<ShelfDialog> createState() => _ShelfDialogState();
}

class _ShelfDialogState extends State<ShelfDialog> {
  late Map<String, TextEditingController> _expCtl;
  bool _multi = false;
  late int _firstYear;
  late int _lastYear;

  @override
  void initState() {
    super.initState();
    _multi = widget.specs.isNotEmpty;
    final now = DateTime.now();
    _firstYear = now.year - 20;
    _lastYear = now.year + 30;
    _expCtl = {};
    final keys = _multi ? widget.specs : <String>[''];
    for (final k in keys) {
      final old = widget.p.expOf(k);
      String init = (old != null && old.trim().isNotEmpty) ? old.trim() : '';
      if (init.isEmpty) {
        final e = widget.p.expireOf(k);
        if (e != null) init = Fmt.date(e);
      }
      if (init.isEmpty) init = Fmt.date(now);
      _expCtl[k] = TextEditingController(text: init);
    }
  }

  @override
  void dispose() {
    for (final c in _expCtl.values) { c.dispose(); }
    super.dispose();
  }

  DateTime _dateOf(String k) {
    final dt = DateTime.tryParse(_expCtl[k]!.text.trim());
    final now = DateTime.now();
    return dt == null ? DateTime(now.year, now.month, now.day) : DateTime(dt.year, dt.month, dt.day);
  }

  String? _expireText(String k) {
    final exp = _dateOf(k);
    final left = ExpUtil.daysLeft(exp);
    return '到期日 ${Fmt.date(exp)}${left == null ? '' : '（${ExpUtil.text(left)}）'}';
  }

  Color _expireColor(String k) {
    final left = ExpUtil.daysLeft(_dateOf(k));
    return ExpUtil.colorOf(left) ?? const Color(0xFF64748B);
  }

  void _setDate(String k, DateTime d) {
    setState(() {
      _expCtl[k]!.text = Fmt.date(d);
    });
  }

  int _daysInMonth(int y, int m) => DateTime(y, m + 1, 0).day;

  Future<void> _save() async {
    final p = widget.p;
    final Map<String, dynamic> data = <String, dynamic>{};
    if (_multi) {
      final exp = <String, String>{};
      for (final k in widget.specs) {
        final d = _expCtl[k]!.text.trim();
        if (d.isNotEmpty) exp[k] = d;
      }
      data['spec_expire'] = exp.isEmpty
          ? ''
          : exp.entries.map((e) => '${e.key}:${e.value}').join('|');
      if (exp.isEmpty) {
        data['exp_date'] = null;
      }
    } else {
      final d = _expCtl['']!.text.trim();
      data['exp_date'] = d.isEmpty ? null : d;
      data['spec_expire'] = '';
    }
    await ProductService.update(p.id, data);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final keys = _multi ? widget.specs : <String>[''];
    return AlertDialog(
      title: const Text('到期日', style: TextStyle(fontSize: 17)),
      contentPadding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
      content: SizedBox(
        width: 330,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final k in keys) _rowFor(k),
              const SizedBox(height: 6),
              const Text('上下滑动选择年、月、日。',
                  style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _save,
          child: const Text('保存'),
        ),
      ],
    );
  }

  Widget _rowFor(String k) {
    final d = _dateOf(k);
    final exp = _expireText(k);
    final col = _expireColor(k);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_multi)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(k,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          _wheel(k, d),
          if (exp != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(exp,
                  style: TextStyle(
                      fontSize: 12,
                      color: col,
                      fontWeight: FontWeight.w600)),
            ),
        ],
      ),
    );
  }

  Widget _wheel(String k, DateTime d) {
    final years = List<int>.generate(_lastYear - _firstYear + 1, (i) => _firstYear + i);
    final months = List<int>.generate(12, (i) => i + 1);
    final dim = _daysInMonth(d.year, d.month);
    final days = List<int>.generate(dim, (i) => i + 1);
    return Container(
      height: 150,
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: _col(
              key: ValueKey('y-$k-${years.length}'),
              count: years.length,
              initial: years.indexOf(d.year).clamp(0, years.length - 1),
              label: (i) => years[i].toString(),
              onChanged: (i) {
                final ny = years[i];
                final nm = d.month;
                final nd = d.day > _daysInMonth(ny, nm) ? _daysInMonth(ny, nm) : d.day;
                _setDate(k, DateTime(ny, nm, nd));
              },
            ),
          ),
          const Text('年', style: TextStyle(fontSize: 13, color: Color(0xFF64748B))),
          Expanded(
            flex: 2,
            child: _col(
              key: ValueKey('m-$k'),
              count: 12,
              initial: d.month - 1,
              label: (i) => months[i].toString().padLeft(2, '0'),
              onChanged: (i) {
                final nm = months[i];
                final nd = d.day > _daysInMonth(d.year, nm) ? _daysInMonth(d.year, nm) : d.day;
                _setDate(k, DateTime(d.year, nm, nd));
              },
            ),
          ),
          const Text('月', style: TextStyle(fontSize: 13, color: Color(0xFF64748B))),
          Expanded(
            flex: 2,
            child: _col(
              key: ValueKey('d-$k-${d.year}-${d.month}'),
              count: days.length,
              initial: (d.day - 1).clamp(0, days.length - 1),
              label: (i) => days[i].toString().padLeft(2, '0'),
              onChanged: (i) {
                _setDate(k, DateTime(d.year, d.month, days[i]));
              },
            ),
          ),
          const Text('日', style: TextStyle(fontSize: 13, color: Color(0xFF64748B))),
        ],
      ),
    );
  }

  Widget _col({
    required Key key,
    required int count,
    required int initial,
    required String Function(int) label,
    required void Function(int) onChanged,
  }) {
    return CupertinoPicker(
      key: key,
      itemExtent: 36,
      scrollController: FixedExtentScrollController(initialItem: initial),
      selectionOverlay: const CupertinoPickerDefaultSelectionOverlay(
        background: Color(0x1FE11D2E),
      ),
      onSelectedItemChanged: onChanged,
      children: List<Widget>.generate(
        count,
        (i) => Center(
          child: Text(
            label(i),
            style: const TextStyle(fontSize: 17, color: Color(0xFF0F172A)),
          ),
        ),
      ),
    );
  }
}
